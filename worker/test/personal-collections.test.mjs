import test from 'node:test';
import assert from 'node:assert/strict';
import { handle, tokenFor } from './fixtures/session.mjs';

const owner = '11111111-1111-4111-8111-111111111111';
const guest = '22222222-2222-4222-8222-222222222222';
const blockId = '33333333-3333-4333-8333-333333333333';
const questionId = '44444444-4444-4444-8444-444444444444';
const collection = 'arena-step2ck-form';
const env = {
  SUPABASE_URL: 'https://example.supabase.co', SUPABASE_PUBLISHABLE_KEY: 'public',
  SUPABASE_SECRET_KEY: 'secret', OWNER_USER_ID: owner,
  QYNX_RATE: { limit: async () => ({ success: true }) },
  CONTENT: { get: async () => ({size: 200, json: async () => ({
    id: questionId, choices: [{id: 1, html: 'A'}], correctAnswerId: 1,
    explanationHtml: 'private answer', stemHtml: '<p>Synthetic</p>',
  })}) },
};

function request(path, user, body) {
  return new Request('https://api.example.test' + path, {
    method: body ? 'POST' : 'GET',
    headers: {Authorization: 'Bearer ' + tokenFor(user)},
    body: body ? JSON.stringify(body) : undefined,
  });
}

function upstream(user, rpc = () => assert.fail('unexpected RPC')) {
  return async (input, options) => {
    const path = new URL(input).pathname;
    if (path === '/auth/v1/user') return Response.json({id: user});
    if (path.includes('/rpc/')) return rpc(path, JSON.parse(options.body));
    if (path.endsWith('qynx_admins')) return Response.json([{active: true}]);
    if (path.endsWith('qynx_blocks')) return Response.json([{
      id: blockId, user_id: user, mode: 'exam', status: 'active',
      collection_id: collection, access_source: 'owner', question_count: 1,
    }]);
    if (path.endsWith('qynx_block_items')) return Response.json([{question_id: questionId}]);
    if (path.endsWith('qynx_catalog_questions')) return Response.json([{
      id: questionId, source_id: 551000, collection_id: collection, published: true,
      r2_object_key: `private/v20/questions/${questionId}.json`,
    }]);
    return Response.json([]);
  };
}

test('guests cannot list, load or allocate a personal bank', async () => {
  const response = await handle(request('/v1/collections', guest), env, upstream(guest));
  assert.deepEqual(await response.json(), {collections: []});
  const body = {collectionId: collection, mode: 'exam', size: 1, idempotencyKey: 'synthetic-block-123'};
  for (const input of [request('/v1/collections?id=' + collection, guest),
    request('/v1/blocks', guest, body)]) {
    assert.equal((await handle(input, env, upstream(guest))).status, 403);
  }
});

test('owner reads a single personal item and the batch route stays disabled', async () => {
  const url = '/v1/blocks/' + blockId;
  const batch = await handle(request(url + '/prefetch', owner), env, upstream(owner));
  assert.equal(batch.status, 403);
  assert.deepEqual(await batch.json(), {error: 'PREFETCH_DISABLED'});
  const single = await handle(request(url + '/items/0', owner), env, upstream(owner));
  assert.equal(single.status, 200);
  const json = await single.json();
  assert.equal(json.id, questionId);
  assert.equal(json.explanationHtml, undefined);
  assert.equal(json.correctAnswerId, undefined);
});
