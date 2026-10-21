import test from 'node:test';
import assert from 'node:assert/strict';
import { handle } from '../src/index.mjs';

const userId = '11111111-1111-4111-8111-111111111111';
const token = `aaa.${'b'.repeat(25)}.ccc`;
const env = {
  SUPABASE_URL: 'https://example.supabase.co',
  SUPABASE_PUBLISHABLE_KEY: 'sb_publishable_test',
  SUPABASE_SECRET_KEY: 'sb_secret_test',
  CONTENT: {},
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
    if (url.pathname.endsWith('qynx_catalog_subjects')) return Response.json([
      { id: 1, name: 'Cardiology', question_count: 9, r2_object_key: 'never-expose' },
    ]);
    return Response.json([{ id: 5, name: 'Heart', question_count: 9 }]);
  });
  assert.equal(response.status, 200);
  assert.deepEqual(await response.json(), {
    subjects: [{ id: 1, name: 'Cardiology', questionCount: 9 }],
    systems: [{ id: 5, name: 'Heart', questionCount: 9 }],
  });
  assert.equal(response.headers.get('Cache-Control'), 'no-store, max-age=0');
  assert.equal(calls.length, 3);
  assert.equal(calls[1].options.headers.apikey, env.SUPABASE_SECRET_KEY);
  assert.equal(calls[1].options.headers.Authorization, undefined);
  assert.ok(calls.slice(1).every(({ url }) => !url.searchParams.get('select').includes('r2_object_key')));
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
  assert.deepEqual(await response.json(), {
    userId, access: 'paid', expiresAt: '2099-11-01T00:00:00Z',
  });
  assert.equal(urls.length, 3);
  assert.ok(urls.slice(1).every((url) => url.searchParams.get('user_id') === `eq.${userId}`));
});

test('question and mutation routes are closed while the backend is incomplete', async () => {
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
  assert.equal(response.status, 405);
  assert.equal(calls, 0);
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
