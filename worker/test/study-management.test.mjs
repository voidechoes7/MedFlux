import test from 'node:test';
import assert from 'node:assert/strict';
import { handle,tokenFor } from './fixtures/session.mjs';

const userId = '11111111-1111-4111-8111-111111111111';
const blockId = '22222222-2222-4222-8222-222222222222';
const env = { SUPABASE_URL: 'https://example.supabase.co',
  SUPABASE_PUBLISHABLE_KEY: 'sb_publishable_test',
  SUPABASE_SECRET_KEY: 'sb_secret_test', CONTENT: {},
  QYNX_RATE: { limit: async () => ({ success: true }) } };
function request(path, body, authenticated = true) {
  return new Request('https://api.example.test' + path, {
    method: 'POST', headers: authenticated
      ? { Authorization: 'Bearer '+tokenFor(userId) } : {},
    body: JSON.stringify(body),
  });
}

test('study reset rejects anonymous callers and requires explicit confirmation', async () => {
  let writes = 0;
  const fetcher = async (input) => {
    const url = new URL(input);
    if (url.pathname === '/auth/v1/user') return Response.json({ id: userId });
    writes++;
    return Response.json({ ok: true });
  };
  assert.equal((await handle(request('/v1/progress/reset',
    { confirmation: 'RESET' }, false), env, fetcher)).status, 401);
  assert.equal((await handle(request('/v1/progress/reset',
    { confirmation: 'NO' }), env, fetcher)).status, 400);
  assert.equal(writes, 0);
});

test('reset and session deletion always use JWT identity, ignoring supplied user IDs', async () => {
  const calls = [];
  const fetcher = async (input, options) => {
    const url = new URL(input);
    if (url.pathname === '/auth/v1/user') return Response.json({ id: userId });
    assert.equal(url.pathname, '/rest/v1/rpc/qynx_manage_study');
    calls.push(JSON.parse(options.body));
    return Response.json({ ok: true, sessionsRemoved: 1 });
  };
  const reset = await handle(request('/v1/progress/reset', {
    confirmation: 'RESET', userId: 'attacker-target',
  }), env, fetcher);
  assert.equal(reset.status, 200);
  assert.deepEqual(calls[0], { p_user_id: userId, p_action: 'reset', p_block_id: null });
  assert.equal(reset.headers.get('Cache-Control'), 'no-store, max-age=0');
  assert.equal((await handle(request('/v1/blocks/' + blockId + '/delete',
    { confirmation: 'DELETE' }), env, fetcher)).status, 200);
  assert.deepEqual(calls[1], { p_user_id: userId,
    p_action: 'delete_session', p_block_id: blockId });
});

test('deleting another account session is not found and GET cannot mutate progress', async () => {
  const fetcher = async (input) => new URL(input).pathname === '/auth/v1/user'
    ? Response.json({ id: userId }) : Response.json({ error: 'NOT_FOUND' });
  assert.equal((await handle(request('/v1/blocks/' + blockId + '/delete',
    { confirmation: 'DELETE' }), env, fetcher)).status, 404);
  assert.equal((await handle(new Request('https://api.example.test/v1/progress/reset'),
    env, fetcher)).status, 405);
});

