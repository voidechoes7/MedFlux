import test from 'node:test';
import assert from 'node:assert/strict';
import {handle, tokenFor} from './fixtures/session.mjs';

const uid = '11111111-1111-4111-8111-111111111111';
const ownerId = '99999999-9999-4999-8999-999999999999';
const blockId = '22222222-2222-4222-8222-222222222222';

function makeEnv(extra = {}) {
  return {
    SUPABASE_URL: 'https://example.supabase.co',
    SUPABASE_PUBLISHABLE_KEY: 'public',
    SUPABASE_SECRET_KEY: 'private',
    OWNER_USER_ID: ownerId,
    CONTENT: {head: async () => null, get: async () => null},
    QYNX_RATE: {limit: async () => ({success: true})},
    QYNX_ENTRY_RATE: {limit: async () => ({success: true})},
    ...extra,
  };
}

test('createBlock accepts valid pool, topicIds and difficulties and rejects invalid values', async () => {
  const rpcCalls = [];
  const fetcher = async (input, init) => {
    const url = new URL(input);
    if (url.pathname === '/auth/v1/user') return Response.json({id: uid});
    if (url.pathname.endsWith('/rpc/qynx_session_active')) return Response.json(true);
    if (url.pathname.includes('/rpc/qynx_create_collection_block')) {
      rpcCalls.push(JSON.parse(init.body));
      return Response.json({
        id: blockId, mode: 'tutor', size: 10, source: 'paid',
        createdAt: '2026-12-14T00:00:00Z', replay: false,
      });
    }
    return Response.json([]);
  };
  const valid = await handle(new Request('https://worker.invalid/v1/blocks', {
    method: 'POST',
    headers: {Authorization: `Bearer ${tokenFor(uid)}`, 'Content-Type': 'application/json'},
    body: JSON.stringify({
      mode: 'tutor', size: 10, idempotencyKey: 'key_1234567890abcdef',
      pool: 'incorrect', topicIds: [101, 102], difficulties: ['hard', 'unclassified'],
    }),
  }), makeEnv(), fetcher);
  assert.equal(valid.status, 201);
  assert.equal(rpcCalls.length, 1);
  assert.equal(rpcCalls[0].p_pool, 'incorrect');
  assert.deepEqual(rpcCalls[0].p_topic_ids, [101, 102]);
  assert.deepEqual(rpcCalls[0].p_difficulties, ['hard', 'unclassified']);

  const badPool = await handle(new Request('https://worker.invalid/v1/blocks', {
    method: 'POST',
    headers: {Authorization: `Bearer ${tokenFor(uid)}`, 'Content-Type': 'application/json'},
    body: JSON.stringify({
      mode: 'tutor', size: 10, idempotencyKey: 'key_1234567890abcdef',
      pool: 'steal_all',
    }),
  }), makeEnv(), fetcher);
  assert.equal(badPool.status, 400);

  const badDiff = await handle(new Request('https://worker.invalid/v1/blocks', {
    method: 'POST',
    headers: {Authorization: `Bearer ${tokenFor(uid)}`, 'Content-Type': 'application/json'},
    body: JSON.stringify({
      mode: 'tutor', size: 10, idempotencyKey: 'key_1234567890abcdef',
      difficulties: ['impossible'],
    }),
  }), makeEnv(), fetcher);
  assert.equal(badDiff.status, 400);
});

test('savePosition blocks non-owner access to personal collection blocks (MF-12)', async () => {
  const fetcher = async (input) => {
    const p = new URL(input).pathname;
    if (p === '/auth/v1/user') return Response.json({id: uid});
    if (p.endsWith('/rpc/qynx_session_active')) return Response.json(true);
    if (p.endsWith('qynx_blocks')) {
      return Response.json([{
        id: blockId, user_id: uid, mode: 'tutor', access_source: 'paid',
        question_count: 10, status: 'active', collection_id: 'arena-step2ck-00-uworld',
      }]);
    }
    if (p.endsWith('qynx_paid_access')) {
      return Response.json([{user_id: uid, starts_at: '2026-01-01', expires_at: '2099-01-01', status: 'active'}]);
    }
    return Response.json([]);
  };
  const res = await handle(new Request(`https://worker.invalid/v1/blocks/${blockId}/position`, {
    method: 'POST',
    headers: {Authorization: `Bearer ${tokenFor(uid)}`, 'Content-Type': 'application/json'},
    body: JSON.stringify({position: 2}),
  }), makeEnv(), fetcher);
  assert.equal(res.status, 403);
});

test('POST /v1/flashcards rejects blocked accounts (MF-07)', async () => {
  const fetcher = async (input) => {
    const p = new URL(input).pathname;
    if (p === '/auth/v1/user') return Response.json({id: uid});
    if (p.endsWith('/rpc/qynx_session_active')) return Response.json(true);
    if (p.endsWith('qynx_accounts')) return Response.json([{blocked: true}]);
    return Response.json([]);
  };
  const res = await handle(new Request('https://worker.invalid/v1/flashcards', {
    method: 'POST',
    headers: {Authorization: `Bearer ${tokenFor(uid)}`, 'Content-Type': 'application/json'},
    body: JSON.stringify({action: 'create', exam: 'step1', front: 'Q', back: 'A'}),
  }), makeEnv(), fetcher);
  assert.equal(res.status, 403);
});

test('/v1/auth/recover enforces QYNX_ENTRY_RATE (MF-08)', async () => {
  const keys = [];
  const env = makeEnv({
    QYNX_ENTRY_RATE: {
      limit: async ({key}) => { keys.push(key); return {success: false}; },
    },
  });
  const res = await handle(new Request('https://worker.invalid/v1/auth/recover', {
    method: 'POST',
    headers: {'Content-Type': 'application/json'},
    body: JSON.stringify({}),
  }), env, async () => Response.json({}));
  assert.equal(res.status, 429);
  assert.deepEqual(keys, ['recovery:unknown']);
});
