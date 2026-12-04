import { test } from 'node:test';
import assert from 'node:assert/strict';
import { handle } from '../src/index.mjs';
import { sessionId } from './fixtures/session.mjs';

const owner = '11111111-1111-4111-8111-111111111111';
const member = '22222222-2222-4222-8222-222222222222';
const confirmation = { confirmation: 'DELETE_INACTIVE_ACCOUNT' };
const deletion = '/v1/admin/users/' + member + '/delete';
const env = {
  OWNER_USER_ID: owner, SUPABASE_URL: 'https://fixture.example',
  SUPABASE_PUBLISHABLE_KEY: 'publishable_fixture',
  SUPABASE_SECRET_KEY: 'server_fixture',
  CONTENT: { get: () => assert.fail('Disabled routes cannot read question objects') },
  QYNX_RATE: { limit: async () => ({ success: true }) },
};

async function send({ user = owner, method = 'POST', path = deletion, aal = 'aal2',
  age = 0, active = true, admin = true, body = confirmation, result = { deleted: true } } = {}) {
  const claims = { sub: user, session_id: sessionId, aal,
    amr: [{ method: 'totp', timestamp: Math.floor(Date.now() / 1000) - age }] };
  const token = 'a.' + Buffer.from(JSON.stringify(claims)).toString('base64url') + '.b';
  const request = new Request('https://qynx.example' + path, {
    method, headers: user ? { Authorization: 'Bearer ' + token } : {},
    body: method === 'POST' ? JSON.stringify(body) : undefined,
  });
  const deletes = [];
  const response = await handle(request, env, async (url, init) => {
    switch (url.pathname) {
      case '/auth/v1/user': return Response.json({ id: user });
      case '/rest/v1/rpc/qynx_session_active': return Response.json(active);
      case '/rest/v1/qynx_admins': return Response.json([{ active: admin }]);
      case '/rest/v1/rpc/qynx_owner_delete_inactive':
        assert.equal(init.headers.apikey, env.SUPABASE_SECRET_KEY);
        deletes.push(JSON.parse(init.body));
        return Response.json(result);
      default: assert.fail('Unexpected upstream request: ' + url.pathname);
    }
  });
  return { status: response.status, body: await response.json(), deletes };
}

test('only the owner with a live MFA session and fresh confirmation can request deletion', async () => {
  for (const [options, expected] of [
    [{ user: null }, 401], [{ user: member }, 403], [{ aal: 'aal1' }, 403],
    [{ active: false }, 401], [{ admin: false }, 403], [{ age: 601 }, 403],
    [{ path: '/v1/admin/users/' + owner + '/delete' }, 409],
    [{ body: {} }, 400], [{ method: 'GET' }, 405],
  ]) {
    const response = await send(options);
    assert.equal(response.status, expected);
    assert.deepEqual(response.deletes, []);
  }
  const response = await send({ body: { ...confirmation, actor: member } });
  assert.deepEqual(response, { status: 200, body: { deleted: true }, deletes: [{
    p_actor: owner, p_owner: owner, p_session: sessionId, p_subject: member,
  }] });
  const rejected = await send({ result: { error: 'ACCOUNT_NOT_INACTIVE' } });
  assert.equal(rejected.status, 409);
  assert.equal(rejected.body.error, 'ACCOUNT_NOT_INACTIVE');
});

test('prefetch returns no content for either an anonymous or a signed-in member', async () => {
  const path = '/v1/blocks/' + member + '/prefetch';
  assert.equal((await send({ path, method: 'GET', user: null })).status, 401);
  const response = await send({ path, method: 'GET', user: member, aal: 'aal1' });
  assert.deepEqual(response, { status: 403, body: { error: 'PREFETCH_DISABLED' }, deletes: [] });
});
