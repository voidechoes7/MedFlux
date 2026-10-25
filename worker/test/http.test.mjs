import test from 'node:test';
import assert from 'node:assert/strict';
import { handle,tokenFor } from './fixtures/session.mjs';

const userId = '11111111-1111-4111-8111-111111111111';
const token = tokenFor(userId);
const env = {
  SUPABASE_URL: 'https://example.supabase.co',
  SUPABASE_PUBLISHABLE_KEY: 'sb_publishable_test',
  SUPABASE_SECRET_KEY: 'sb_secret_test',
  CONTENT: {},
  QYNX_RATE: { limit: async () => ({ success: true }) },
};
const request = (path, authorization = `Bearer ${token}`) => new Request(
  `https://api.example.test${path}`,
  { headers: authorization ? { Authorization: authorization } : {} },
);

test('no bearer token: no upstream calls and no content', async () => {
  let calls = 0;
  const response = await handle(request('/v1/catalog', ''), env, () => { calls++; });
  assert.equal(response.status, 401);
  assert.equal(calls, 0);
  assert.equal(response.headers.get('Cache-Control'), 'no-store, max-age=0');
});

test('invalid Auth session never reaches service-role database requests', async () => {
  const calls = [];
  const response = await handle(request('/v1/me'), env, (url, options) => {
    calls.push({ url: String(url), options });
    return Promise.resolve(new Response('{}', { status: 401 }));
  });
  assert.equal(response.status, 401);
  assert.equal(calls.length, 1);
  assert.match(calls[0].url, /\/auth\/v1\/user$/);
  assert.equal(calls[0].options.headers.apikey, env.SUPABASE_PUBLISHABLE_KEY);
});

test('catalog has aggregate fields only and is not cached', async () => {
  const calls = [];
  const response = await handle(request('/v1/catalog'), env, async (input, options) => {
    const url = new URL(input);
    calls.push({ url, options });
    if (url.pathname === '/auth/v1/user') return Response.json({ id: userId });
    if (url.pathname.endsWith('qynx_available_catalog')) {
      assert.deepEqual(JSON.parse(options.body),{p_user_id:userId});
      return Response.json({version:1,total:9,answered:2,reserved:1,available:6,
        subjectSystemCounts:[{subjectId:1,systemId:5,total:9,answered:2,reserved:1,available:6}]});
    }
    if (url.pathname.endsWith('qynx_catalog_subjects')) return Response.json([
      { id: 1, name: 'Cardiology', question_count: 9, r2_object_key: 'never-expose' },
    ]);
    if (url.pathname.endsWith('qynx_catalog_subject_system_counts'))
      return Response.json([{ subject_id: 1, system_id: 5,
        question_count: 9 }]);
    return Response.json([{ id: 5, name: 'Heart', question_count: 9 }]);
  });
  assert.equal(response.status, 200);
  assert.deepEqual(await response.json(), {
    availability:{version:1,total:9,answered:2,reserved:1,available:6,
      subjectSystemCounts:[{subjectId:1,systemId:5,total:9,answered:2,reserved:1,available:6}]},
    subjects: [{ id: 1, name: 'Cardiology', questionCount: 9 }],
    systems: [{ id: 5, name: 'Heart', questionCount: 9 }],
    subjectSystemCounts: [{ subjectId: 1, systemId: 5,
      questionCount: 9 }],
  });
  assert.equal(response.headers.get('Cache-Control'), 'no-store, max-age=0');
  assert.equal(calls.length, 5);
  assert.equal(calls[1].options.headers.apikey, env.SUPABASE_SECRET_KEY);
  assert.equal(calls[1].options.headers.Authorization, undefined);
  assert.ok(calls.slice(1).every(({ url }) => !url.searchParams.get('select')?.includes('r2_object_key')));
});

test('resume position is persisted only for the authenticated owner of an active block', async () => {
  const blockId = '22222222-2222-4222-8222-222222222222';
  let saved;
  const fetcher = async (input, options) => {
    const url = new URL(input);
    if (url.pathname === '/auth/v1/user') return Response.json({ id: userId });
    if (url.pathname.endsWith('qynx_paid_access')) return Response.json([{
      user_id: userId, starts_at: '2026-01-01T00:00:00Z',
      expires_at: '2099-01-01T00:00:00Z', status: 'active',
    }]);
    if (url.pathname.endsWith('qynx_blocks')) {
      if (options.method === 'PATCH') {
        saved = { filters: url.searchParams, body: JSON.parse(options.body) };
        return new Response(null, { status: 204 });
      }
      return Response.json([{ id: blockId, user_id: userId, mode: 'tutor',
        access_source: 'paid', trial_grant_id: null,
        question_count: 20, status: 'active', current_position: 0 }]);
    }
    return Response.json([]);
  };
  const make = (position) => new Request(
    `https://api.example.test/v1/blocks/${blockId}/position`,
    { method: 'POST', headers: { Authorization: `Bearer ${token}` },
      body: JSON.stringify({ position }) });
  assert.equal((await handle(make(6), env, fetcher)).status, 200);
  assert.deepEqual(saved.body, { current_position: 6 });
  assert.equal(saved.filters.get('user_id'), `eq.${userId}`);
  assert.equal(saved.filters.get('status'), 'eq.active');
  saved = null;
  assert.equal((await handle(make(30), env, fetcher)).status, 404);
  assert.equal(saved, null);
});

test('me derives subscription from trusted user ID, never from request body', async () => {
  const urls = [];
  const response = await handle(request('/v1/me'), env, async (input) => {
    const url = new URL(input);
    urls.push(url);
    if (url.pathname === '/auth/v1/user') return Response.json({ id: userId });
    if (url.pathname.endsWith('qynx_paid_access')) return Response.json([{
      user_id: userId, starts_at: '2026-10-01T00:00:00Z',
      expires_at: '2099-11-01T00:00:00Z', status: 'active',
    }]);
    return Response.json([]);
  });
  assert.equal(response.status, 200);
  const data=await response.json();
  assert.ok(Number.isFinite(Date.parse(data.serverTime)));
  delete data.serverTime;
  assert.deepEqual(data, {
    userId, access: 'paid', expiresAt: '2099-11-01T00:00:00Z', trialPolicyReady:true,
  });
  assert.equal(urls.length, 5);
  assert.ok(urls.slice(2).every((url) => url.searchParams.get('user_id') === `eq.${userId}`));
});

test('progress uses the verified user ID and is not directly exposed', async () => {
  let sent;
  const response = await handle(request('/v1/progress'), env,
    async (input, options) => {
      const path = new URL(input).pathname;
      if (path === '/auth/v1/user') return Response.json({ id: userId });
      if(path!=='/rest/v1/rpc/qynx_progress_summary') return Response.json([]);
      sent = { body: JSON.parse(options.body), headers: options.headers };
      return Response.json({ blocks: 2, finishedBlocks: 1, answered: 7,
        subjects: [{ id: 1, name: 'Anatomy', answered: 7 }] });
    });
  assert.equal(response.status, 200);
  assert.deepEqual(sent.body, { p_user_id: userId });
  assert.equal(sent.headers.apikey, env.SUPABASE_SECRET_KEY);
  assert.equal((await response.json()).answered, 0);
});

test('unknown routes, query strings and anonymous block creation stay closed', async () => {
  let calls = 0;
  const fetcher = () => { calls++; };
  const paths = ['/v1/blocks/any/questions/0', '/v1/catalog?select=*'];
  for (const path of paths) {
    const response = await handle(request(path), env, fetcher);
    assert.equal(response.status, 404);
  }
  const response = await handle(new Request('https://api.example.test/v1/blocks', {
    method: 'POST', headers: { Authorization: `Bearer ${token}` },
  }), env, fetcher);
  assert.equal(response.status, 503);
  assert.equal(calls, 1); // Auth must be verified before parsing a block request.
});

test('block creation uses verified identity and the atomic database RPC', async () => {
  const calls = [];
  const response = await handle(new Request('https://api.example.test/v1/blocks', {
    method: 'POST', headers: { Authorization: `Bearer ${token}` },
    body: JSON.stringify({ mode: 'exam', size: 40,
      subjectIds: [107], systemIds: [1016, 1017],
      idempotencyKey: 'request_0123456789',
      p_user_id: 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',
      p_owner_user_id: 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa' }),
  }), env, async (input, options) => {
    calls.push({ path: new URL(input).pathname, options });
    if (calls.length === 1) return Response.json({ id: userId });
    return Response.json({ id: '33333333-3333-4333-8333-333333333333',
      mode: 'exam', size: 40, source: 'trial', replay: false,
      createdAt: '2026-10-21T00:00:00Z' });
  });
  assert.equal(response.status, 201);
  const sent = JSON.parse(calls[1].options.body);
  assert.equal(calls[1].path, '/rest/v1/rpc/qynx_create_filtered_block');
  assert.equal(sent.p_user_id, userId);
  assert.equal(sent.p_owner_user_id, null);
  assert.deepEqual(sent.p_subject_ids, [107]);
  assert.deepEqual(sent.p_system_ids, [1016, 1017]);
  assert.equal(Object.keys(sent).length, 7);
  assert.equal((await response.json()).source, 'trial');
});

test('question access checks block ownership and current entitlement before R2', async () => {
  let r2Reads = 0;
  const blockId = '22222222-2222-4222-8222-222222222222';
  const questionId = '33333333-3333-4333-8333-333333333333';
  const restrictedEnv = { ...env, CONTENT: { get: async () => {
    r2Reads++;
    return { size: 100, json: async () => ({
      id: questionId, title: 'Sample', stemHtml: 'Visible question',
      choices: [{ id: 1, html: 'A', correctPercentage: 99 }],
      correctAnswerId: 1, explanationHtml: 'Private explanation',
    }) };
  } } };
  const handler = async (input) => {
    const url = new URL(input);
    if (url.pathname === '/auth/v1/user') return Response.json({ id: userId });
    if (url.pathname.endsWith('qynx_blocks')) return Response.json([{
      id: blockId, user_id: userId, mode: 'exam', access_source: 'paid',
      trial_grant_id: null, question_count: 40, status: 'active',
    }]);
    if (url.pathname.endsWith('qynx_paid_access')) return Response.json([]);
    return Response.json([]);
  };
  const denied = await handle(request(`/v1/blocks/${blockId}/items/0`),
    restrictedEnv, handler);
  assert.equal(denied.status, 403);
  assert.equal(r2Reads, 0);

  const allowed = await handle(request(`/v1/blocks/${blockId}/items/0`),
    restrictedEnv, async (input, options) => {
      const url = new URL(input);
      if (url.pathname.endsWith('qynx_paid_access')) return Response.json([{
        user_id: userId, starts_at: '2026-01-01T00:00:00Z',
        expires_at: '2099-01-01T00:00:00Z', status: 'active',
      }]);
      if (url.pathname.endsWith('qynx_block_items')) {
        return Response.json([{ question_id: questionId }]);
      }
      if (url.pathname.endsWith('qynx_catalog_questions')) {
        return Response.json([{ id: questionId, published: true,
          r2_object_key: `private/v1/questions/${questionId}.json` }]);
      }
      return handler(input, options);
    });
  assert.equal(allowed.status, 200);
  const payload = await allowed.json();
  assert.equal(payload.stemHtml, 'Visible question');
  assert.equal(payload.title, undefined); // A topic title can disclose the diagnosis.
  assert.equal(payload.correctAnswerId, undefined);
  assert.equal(payload.explanationHtml, undefined);
  assert.equal(payload.choices[0].correctPercentage, undefined);
  assert.equal(r2Reads, 1);
});

test('explanation-only media stays hidden until tutor answer or exam finish', async () => {
  const blockId = '22222222-2222-4222-8222-222222222222';
  const questionId = '33333333-3333-4333-8333-333333333333';
  const mediaId = '44444444-4444-4444-8444-444444444444';
  let mode = 'exam';
  let status = 'active';
  let attempts = [];
  let mediaReads = 0;
  const content = { id: questionId, stemHtml: 'Question', choices: [],
    explanationHtml: `<img src="qynx-media:${mediaId}">`,
    attachedMediaIds: [],
    media: [{ id: mediaId, mime: 'image/png',
      key: `private/v1/media/${mediaId}.png` }],
  };
  const bucket = { get: async (key) => {
    if (key.endsWith('.json')) return { size: 100, json: async () => content };
    mediaReads++;
    return { size: 4, body: new Uint8Array([1, 2, 3, 4]) };
  } };
  const fetcher = async (input) => {
    const pathname = new URL(input).pathname;
    if (pathname === '/auth/v1/user') return Response.json({ id: userId });
    if (pathname.endsWith('qynx_blocks')) return Response.json([{
      id: blockId, user_id: userId, mode, access_source: 'paid',
      trial_grant_id: null, question_count: 40, status,
    }]);
    if (pathname.endsWith('qynx_paid_access')) return Response.json([{
      user_id: userId, starts_at: '2026-01-01T00:00:00Z',
      expires_at: '2099-01-01T00:00:00Z', status: 'active',
    }]);
    if (pathname.endsWith('qynx_block_items')) {
      return Response.json([{ question_id: questionId }]);
    }
    if (pathname.endsWith('qynx_catalog_questions')) {
      return Response.json([{ id: questionId, published: true,
        r2_object_key: `private/v1/questions/${questionId}.json` }]);
    }
    if (pathname.endsWith('qynx_attempts')) return Response.json(attempts);
    return Response.json([]);
  };
  const bucketEnv = { ...env, CONTENT: bucket };
  const item = await handle(request(`/v1/blocks/${blockId}/items/0`),
    bucketEnv, fetcher);
  assert.deepEqual((await item.json()).media, []);
  const mediaPath = `/v1/blocks/${blockId}/items/0/media/${mediaId}`;
  assert.equal((await handle(request(mediaPath), bucketEnv, fetcher)).status, 403);
  assert.equal(mediaReads, 0);
  mode = 'tutor';
  assert.equal((await handle(request(mediaPath), bucketEnv, fetcher)).status, 403);
  attempts = [{ position: 0 }];
  assert.equal((await handle(request(mediaPath), bucketEnv, fetcher)).status, 200);
  mode = 'exam';
  status = 'finished';
  assert.equal((await handle(request(mediaPath), bucketEnv, fetcher)).status, 200);
  assert.equal(mediaReads, 2);
});

test('admin order lookup rejects owner sessions without verified MFA', async () => {
  let calls = 0;
  const response = await handle(request('/v1/admin/order/ABCDEFGHJKLM'), {
    ...env, OWNER_USER_ID: userId,
  }, async () => {
    calls++;
    return Response.json({ id: userId });
  });
  assert.equal(response.status, 403);
  assert.equal(calls, 1);
});

test('link code is created server-side and stored only as a hash', async () => {
  let persisted;
  const response = await handle(new Request('https://api.example.test/v1/link-code', {
    method: 'POST', headers: { Authorization: `Bearer ${token}` },
  }), env, async (input, options) => {
    if (new URL(input).pathname === '/auth/v1/user') {
      return Response.json({ id: userId });
    }
    persisted = JSON.parse(options.body);
    return new Response(null, { status: 201 });
  });
  assert.equal(response.status, 200);
  const result = await response.json();
  assert.match(result.code, /^[A-HJ-NP-Z2-9]{12}$/);
  assert.equal(persisted.user_id, userId);
  assert.match(persisted.order_code_hash, /^\\x[0-9a-f]{64}$/);
  assert.ok(!JSON.stringify(persisted).includes(result.code));
});

test('tutor feedback follows an atomic recorded answer; exam feedback stays hidden', async () => {
  const blockId = '22222222-2222-4222-8222-222222222222';
  const questionId = '33333333-3333-4333-8333-333333333333';
  let mode = 'tutor';
  let rpcBody;
  const content = { id: questionId, title: 'Sample',
    stemHtml: 'Visible question',
    choices: [{ id: 1, html: 'A' }, { id: 2, html: 'B' }],
    correctAnswerId: 2, explanationHtml: 'Detailed reasoning',
    references: [] };
  const bucket = { get: async () => ({
    size: 100, json: async () => content,
  }) };
  const fetcher = async (input, options) => {
    const url = new URL(input);
    if (url.pathname === '/auth/v1/user') return Response.json({ id: userId });
    if (url.pathname.endsWith('qynx_blocks')) return Response.json([{
      id: blockId, user_id: userId, mode, access_source: 'paid',
      trial_grant_id: null, question_count: 40, status: 'active',
    }]);
    if (url.pathname.endsWith('qynx_paid_access')) return Response.json([{
      user_id: userId, starts_at: '2026-01-01T00:00:00Z',
      expires_at: '2099-01-01T00:00:00Z', status: 'active',
    }]);
    if (url.pathname.endsWith('qynx_block_items')) {
      return Response.json([{ question_id: questionId }]);
    }
    if (url.pathname.endsWith('qynx_catalog_questions')) {
      return Response.json([{ id: questionId, published: true,
        r2_object_key: `private/v1/questions/${questionId}.json` }]);
    }
    if (url.pathname.endsWith('qynx_answer_item_v2')) {
      rpcBody = JSON.parse(options.body);
      return Response.json({ selectedAnswer: 1,
        answeredAt: '2026-10-21T00:00:00Z', replay: false });
    }
    return Response.json([]);
  };
  const make = () => new Request(
    `https://api.example.test/v1/blocks/${blockId}/items/0/answer`,
    { method: 'POST',
      headers: { Authorization: `Bearer ${token}` },
      body: JSON.stringify({ selectedAnswer: 1,
        p_user_id: 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa' }) });
  const tutor = await handle(make(), { ...env, CONTENT: bucket }, fetcher);
  assert.equal(tutor.status, 200);
  assert.equal(rpcBody.p_user_id, userId);
  assert.equal(rpcBody.p_correct_answer, 2);
  assert.equal((await tutor.json()).correctAnswerId, 2);
  mode = 'exam';
  const exam = await handle(make(), { ...env, CONTENT: bucket }, fetcher);
  assert.equal(exam.status, 200);
  assert.equal((await exam.json()).explanationHtml, undefined);
});

test('missing private binding fails closed even with a valid-looking token', async () => {
  let calls = 0;
  const response = await handle(request('/v1/catalog'), {
    ...env, CONTENT: undefined,
  }, () => { calls++; });
  assert.equal(response.status, 503);
  assert.deepEqual(await response.json(), { error: 'SERVICE_UNAVAILABLE' });
  assert.equal(calls, 0);
});

test('user rate limit stops database and R2 reads after Auth verification', async () => {
  let calls = 0;
  const response = await handle(request('/v1/catalog'), {
    ...env, QYNX_RATE: { limit: async ({ key }) => {
      assert.equal(key, userId);
      return { success: false };
    } },
  }, async () => {
    calls++;
    return Response.json({ id: userId });
  });
  assert.equal(response.status, 429);
  assert.equal(calls, 1);
});

test('revoked account cannot list review items or change a bookmark', async () => {
  let reads = 0;
  const deniedEnv = { ...env, CONTENT: { get: async () => {
    reads++;
    return null;
  } } };
  const fetcher = async (input) => {
    const pathname = new URL(input).pathname;
    if (pathname === '/auth/v1/user') return Response.json({ id: userId });
    if (pathname.endsWith('qynx_blocks')) return Response.json([{
      id: '22222222-2222-4222-8222-222222222222',
      user_id: userId, mode: 'tutor', access_source: 'paid',
      trial_grant_id: null, question_count: 40, status: 'active',
    }]);
    return Response.json([]);
  };
  const reviewResponse = await handle(request('/v1/review/marked'),
    deniedEnv, fetcher);
  assert.equal(reviewResponse.status, 403);
  const bookmarkResponse = await handle(new Request(
    'https://api.example.test/v1/blocks/22222222-2222-4222-8222-222222222222/items/0/bookmark',
    { method: 'POST', headers: { Authorization: `Bearer ${token}` },
      body: JSON.stringify({ bookmarked: true }) }),
    deniedEnv, fetcher);
  assert.equal(bookmarkResponse.status, 403);
  assert.equal(reads, 0);
});

test('numeric question lookup is restricted to a verified account', async () => {
  let rpcBody;
  const response = await handle(request('/v1/find/19601'), env,
    async (input, options) => {
      const pathname = new URL(input).pathname;
      if (pathname === '/auth/v1/user') {
        return Response.json({ id: userId });
      }
      if (pathname.endsWith('qynx_paid_access')) {
        return Response.json([{
          user_id: userId, starts_at: '2026-01-01T00:00:00Z',
          expires_at: '2099-01-01T00:00:00Z', status: 'active',
        }]);
      }
      if (pathname.endsWith('qynx_find_question')) {
        rpcBody = JSON.parse(options.body);
        return Response.json({});
      }
      return Response.json([]);
    });
  assert.equal(response.status, 404);
  assert.deepEqual(rpcBody, { p_user_id: userId, p_source_id: 19601 });
  const anonymous = await handle(request('/v1/find/19601', ''),
    env, () => { throw new Error('No anonymous upstream call'); });
  assert.equal(anonymous.status, 401);
});


