import { effectiveAccess, decideQuestionRead } from './access.mjs';

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const SAFE_HEADERS = {
  'Cache-Control': 'no-store, max-age=0',
  'Pragma': 'no-cache',
  'Referrer-Policy': 'no-referrer',
  'X-Content-Type-Options': 'nosniff',
};

function json(body, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...SAFE_HEADERS, 'Content-Type': 'application/json; charset=utf-8' },
  });
}

function configured(env) {
  if (!env.SUPABASE_URL || !env.SUPABASE_PUBLISHABLE_KEY ||
      !env.SUPABASE_SECRET_KEY || !env.CONTENT) {
    throw new Error('QYNX Worker is not configured');
  }
  const base = new URL(env.SUPABASE_URL);
  if (base.protocol !== 'https:' || base.username || base.password ||
      base.pathname !== '/' || base.search || base.hash) {
    throw new Error('Invalid Supabase URL');
  }
  return base;
}

async function authenticatedUser(request, env, base, fetcher) {
  const authorization = request.headers.get('Authorization') ?? '';
  if (!/^Bearer [A-Za-z0-9_.-]{20,8192}$/.test(authorization)) return null;
  const response = await fetcher(new URL('/auth/v1/user', base), {
    headers: {
      apikey: env.SUPABASE_PUBLISHABLE_KEY,
      Authorization: authorization,
    },
    cache: 'no-store',
  });
  if (response.status === 401 || response.status === 403) return null;
  if (!response.ok) throw new Error('Auth service unavailable');
  const user = await response.json();
  return UUID.test(user?.id ?? '') ? user.id : null;
}

async function rows(base, env, table, fields, filter, fetcher) {
  const url = new URL(`/rest/v1/${table}`, base);
  url.searchParams.set('select', fields);
  for (const [key, value] of Object.entries(filter)) url.searchParams.set(key, value);
  const response = await fetcher(url, {
    headers: { apikey: env.SUPABASE_SECRET_KEY, Accept: 'application/json' },
    cache: 'no-store',
  });
  if (!response.ok) throw new Error('QYNX database unavailable');
  const data = await response.json();
  if (!Array.isArray(data)) throw new Error('Invalid database response');
  return data;
}

async function accessFor(userId, env, base, fetcher) {
  const [paidRows, trialRows, ownerRows] = await Promise.all([
    rows(base, env, 'qynx_paid_access', 'user_id,starts_at,expires_at,status',
      { user_id: `eq.${userId}`, limit: '1' }, fetcher),
    rows(base, env, 'qynx_trial_grants', 'id,user_id,starts_at,expires_at,status',
      { user_id: `eq.${userId}`, limit: '1' }, fetcher),
    env.OWNER_USER_ID === userId
      ? rows(base, env, 'qynx_admins', 'user_id,active',
        { user_id: `eq.${userId}`, limit: '1' }, fetcher)
      : Promise.resolve([]),
  ]);
  const paid = paidRows[0];
  const trial = trialRows[0];
  const access = effectiveAccess({
    userId,
    ownerUserId: env.OWNER_USER_ID,
    ownerActive: ownerRows[0]?.active === true,
    subscription: paid && {
      userId: paid.user_id, startsAt: paid.starts_at,
      expiresAt: paid.expires_at, status: paid.status,
    },
    trial: trial && {
      id: trial.id, userId: trial.user_id, startsAt: trial.starts_at,
      expiresAt: trial.expires_at, status: trial.status,
    },
    now: new Date().toISOString(),
  });
  return access;
}

async function me(userId, env, base, fetcher) {
  const access = await accessFor(userId, env, base, fetcher);
  return json({ userId, access: access.kind, expiresAt: access.expiresAt ?? null });
}

async function catalog(env, base, fetcher) {
  const [subjects, systems] = await Promise.all([
    rows(base, env, 'qynx_catalog_subjects', 'id,name,question_count',
      { order: 'id.asc', limit: '200' }, fetcher),
    rows(base, env, 'qynx_catalog_systems', 'id,name,question_count',
      { order: 'id.asc', limit: '500' }, fetcher),
  ]);
  const clean = (items) => items.map(({ id, name, question_count }) => ({
    id, name, questionCount: question_count,
  }));
  return json({ subjects: clean(subjects), systems: clean(systems) });
}

async function createBlock(request, userId, env, base, fetcher) {
  if (Number(request.headers.get('content-length') || 0) > 1024) {
    return json({ error: 'INVALID_REQUEST' }, 400);
  }
  let body;
  try {
    const raw = await request.text();
    if (raw.length > 1024) return json({ error: 'INVALID_REQUEST' }, 400);
    body = JSON.parse(raw);
  } catch {
    return json({ error: 'INVALID_REQUEST' }, 400);
  }
  if (!body || Array.isArray(body) || typeof body !== 'object' ||
      !['tutor', 'exam'].includes(body.mode) ||
      !Number.isInteger(body.size) || body.size < 1 || body.size > 40 ||
      typeof body.idempotencyKey !== 'string' ||
      !/^[A-Za-z0-9_-]{16,100}$/.test(body.idempotencyKey)) {
    return json({ error: 'INVALID_REQUEST' }, 400);
  }
  // The identity and owner ID come exclusively from verified server state.
  const rpc = new URL('/rest/v1/rpc/qynx_create_block', base);
  const response = await fetcher(rpc, {
    method: 'POST',
    headers: {
      apikey: env.SUPABASE_SECRET_KEY,
      'Content-Type': 'application/json',
    },
    body: JSON.stringify({
      p_user_id: userId, p_mode: body.mode, p_size: body.size,
      p_idempotency_key: body.idempotencyKey,
      p_owner_user_id: UUID.test(env.OWNER_USER_ID ?? '') ?
        env.OWNER_USER_ID : null,
    }),
    cache: 'no-store',
  });
  if (!response.ok) throw new Error('QYNX transaction unavailable');
  const result = await response.json();
  const status = {
    INVALID_REQUEST: 400, ACCESS_REQUIRED: 403,
    TRIAL_BLOCK_SIZE: 403, TRIAL_MODE_USED: 403,
    IDEMPOTENCY_CONFLICT: 409, CATALOG_NOT_READY: 503,
  };
  if (result?.error) {
    return json({ error: result.error },
      status[result.error] ?? 503);
  }
  if (!UUID.test(result?.id ?? '')) throw new Error('Invalid block response');
  return json({
    id: result.id, mode: result.mode, size: result.size,
    source: result.source, createdAt: result.createdAt,
    replay: result.replay,
  }, result.replay ? 200 : 201);
}

async function question(request, userId, env, base, fetcher, blockId, index) {
  const position = Number(index);
  if (!UUID.test(blockId) || !/^(0|[1-9][0-9]?)$/.test(index) ||
      position >= 40) return json({ error: 'NOT_FOUND' }, 404);
  const block = (await rows(base, env, 'qynx_blocks',
    'id,user_id,mode,access_source,trial_grant_id,question_count,status',
    { id: `eq.${blockId}`, user_id: `eq.${userId}`, limit: '1' },
    fetcher))[0];
  if (!block) return json({ error: 'NOT_FOUND' }, 404);
  const access = await accessFor(userId, env, base, fetcher);
  const decision = decideQuestionRead({
    userId,
    block: { userId: block.user_id, status: block.status,
      source: block.access_source, grantId: block.trial_grant_id,
      size: block.question_count },
    position, access,
  });
  if (!decision.allowed) return json({ error: decision.code },
    decision.code === 'NOT_FOUND' ? 404 : 403);
  const item = (await rows(base, env, 'qynx_block_items',
    'question_id',
    { block_id: `eq.${blockId}`, position: `eq.${position}`,
      limit: '1' }, fetcher))[0];
  if (!item) return json({ error: 'NOT_FOUND' }, 404);
  const selected = (await rows(base, env, 'qynx_catalog_questions',
    'id,r2_object_key,published',
    { id: `eq.${item.question_id}`, limit: '1' }, fetcher))[0];
  if (!selected?.published ||
      !/^private\/v[1-9][0-9]*\/questions\/[0-9a-f-]{36}\.json$/.test(
        selected.r2_object_key)) {
    throw new Error('Content record unavailable');
  }
  const object = await env.CONTENT.get(selected.r2_object_key);
  if (!object || object.size > 200_000) throw new Error('Question unavailable');
  const content = await object.json();
  if (content.id !== item.question_id || !Array.isArray(content.choices)) {
    throw new Error('Question mismatch');
  }
  const cleanChoices = content.choices.map(({ id, html }) => ({ id, html }));
  // An exam only reveals answers after finishing; Tutor reveal also follows
  // a server-recorded answer. This initial read contains no solution.
  return json({
    id: content.id, position, mode: block.mode,
    title: content.title, stemHtml: content.stemHtml,
    choices: cleanChoices, questionType: content.questionType,
    questionFormatType: content.questionFormatType,
    attachedMediaIds: content.attachedMediaIds,
  });
}

export async function handle(request, env, fetcher = fetch) {
  try {
    const url = new URL(request.url);
    if (request.method === 'GET' && url.pathname === '/health') {
      return json({ status: 'ok' });
    }
    if (url.search) return json({ error: 'NOT_FOUND' }, 404);
    const item = /^\/v1\/blocks\/([0-9a-f-]{36})\/items\/([0-9]{1,2})$/i
      .exec(url.pathname);
    const known = ['/v1/me', '/v1/catalog', '/v1/blocks'].includes(url.pathname);
    if (!known && !item) {
      return json({ error: 'NOT_FOUND' }, 404);
    }
    if (request.method !== 'GET' &&
        !(request.method === 'POST' && url.pathname === '/v1/blocks')) {
      return json({ error: 'METHOD_NOT_ALLOWED' }, 405);
    }
    const base = configured(env);
    const userId = await authenticatedUser(request, env, base, fetcher);
    if (!userId) return json({ error: 'UNAUTHORIZED' }, 401);
    if (request.method === 'POST') {
      return createBlock(request, userId, env, base, fetcher);
    }
    if (item) return question(request, userId, env, base, fetcher,
      item[1], item[2]);
    if (url.pathname === '/v1/me') return me(userId, env, base, fetcher);
    if (url.pathname === '/v1/catalog') return catalog(env, base, fetcher);
    return json({ error: 'METHOD_NOT_ALLOWED' }, 405);
  } catch {
    // Never reflect an upstream response, token, object key, or secret.
    return json({ error: 'SERVICE_UNAVAILABLE' }, 503);
  }
}

export default { fetch: (request, env) => handle(request, env) };
