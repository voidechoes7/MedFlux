import { effectiveAccess } from './access.mjs';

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

async function me(userId, env, base, fetcher) {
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

// Development-only read surface. No block creation, answer reveal, object-key
// lookup, or R2 reads are exposed until the atomic server workflow is tested.
export async function handle(request, env, fetcher = fetch) {
  try {
    const url = new URL(request.url);
    if (request.method !== 'GET') return json({ error: 'METHOD_NOT_ALLOWED' }, 405);
    if (url.pathname === '/health') return json({ status: 'ok' });
    if (url.search) return json({ error: 'NOT_FOUND' }, 404);
    if (!['/v1/me', '/v1/catalog'].includes(url.pathname)) {
      return json({ error: 'NOT_FOUND' }, 404);
    }
    const base = configured(env);
    const userId = await authenticatedUser(request, env, base, fetcher);
    if (!userId) return json({ error: 'UNAUTHORIZED' }, 401);
    return url.pathname === '/v1/me'
      ? await me(userId, env, base, fetcher)
      : await catalog(env, base, fetcher);
  } catch {
    // Never reflect an upstream response, token, object key, or secret.
    return json({ error: 'SERVICE_UNAVAILABLE' }, 503);
  }
}

export default { fetch: (request, env) => handle(request, env) };
