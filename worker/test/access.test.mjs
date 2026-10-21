import test from 'node:test';
import assert from 'node:assert/strict';
import {
  addCalendarMonthsUTC, effectiveAccess, decideCreateBlock,
  decideQuestionRead, canAdminister,
} from '../src/access.mjs';

const now = '2026-10-20T20:00:00.000Z';
const trial = {
  id: 't1', userId: 'student', status: 'active',
  startsAt: '2026-10-20T19:00:00.000Z',
  expiresAt: '2026-10-21T19:00:00.000Z',
};

test('calendar plans clamp once from the original UTC activation', () => {
  assert.equal(addCalendarMonthsUTC('2025-01-31T10:00:00.000Z', 1),
    '2025-02-28T10:00:00.000Z');
  assert.equal(addCalendarMonthsUTC('2024-01-31T10:00:00.000Z', 1),
    '2024-02-29T10:00:00.000Z');
  assert.equal(addCalendarMonthsUTC('2025-01-31T10:00:00.000Z', 3),
    '2025-04-30T10:00:00.000Z');
  assert.equal(addCalendarMonthsUTC('2025-08-31T10:00:00.000Z', 6),
    '2026-02-28T10:00:00.000Z');
});

test('owner uses own verified account without consuming trial or payment plan', () => {
  assert.deepEqual(effectiveAccess({ userId: 'owner', ownerUserId: 'owner',
    ownerActive: true, now }), { kind: 'owner' });
  assert.equal(effectiveAccess({ userId: 'owner', ownerUserId: 'owner',
    ownerActive: false, now }).kind, 'none');
  assert.equal(canAdminister({ userId: 'owner', ownerUserId: 'owner',
    ownerActive: true, aal: 'aal1', sessionVerified: true }), false);
  assert.equal(canAdminister({ userId: 'owner', ownerUserId: 'owner',
    ownerActive: true, aal: 'aal2', sessionVerified: true }), true);
  assert.equal(canAdminister({ userId: 'other', ownerUserId: 'owner',
    ownerActive: true, aal: 'aal2', sessionVerified: true }), false);
});

test('expired/revoked grants deny at exact boundary; another user cannot borrow them', () => {
  assert.equal(effectiveAccess({ userId: 'student', trial, now }).kind, 'trial');
  assert.equal(effectiveAccess({ userId: 'student', trial,
    now: trial.expiresAt }).kind, 'none');
  assert.equal(effectiveAccess({ userId: 'other', trial, now }).kind, 'none');
  assert.equal(effectiveAccess({ userId: 'student', trial: {
    ...trial, status: 'revoked',
  }, now }).kind, 'none');
});

test('trial has two 40-question mode slots with idempotent replay', () => {
  const access = effectiveAccess({ userId: 'student', trial, now });
  const base = { userId: 'student', size: 40, idempotencyKey: 'key-1', access };
  assert.equal(decideCreateBlock({ ...base, mode: 'tutor' }).allowed, true);
  assert.equal(decideCreateBlock({ ...base, mode: 'exam',
    trialModesUsed: ['tutor'] }).allowed, true);
  assert.equal(decideCreateBlock({ ...base, mode: 'tutor',
    trialModesUsed: ['tutor'] }).code, 'TRIAL_MODE_USED');
  assert.equal(decideCreateBlock({ ...base, mode: 'tutor', size: 39 }).code,
    'TRIAL_BLOCK_SIZE');
  assert.deepEqual(decideCreateBlock({ ...base, mode: 'tutor',
    trialModesUsed: ['tutor'], existingRequest: {
      userId: 'student', mode: 'tutor', size: 40, blockId: 'b1',
    } }), { allowed: true, replay: true, blockId: 'b1' });
  assert.equal(decideCreateBlock({ ...base, mode: 'exam', existingRequest: {
    userId: 'student', mode: 'tutor', size: 40, blockId: 'b1',
  } }).code, 'IDEMPOTENCY_CONFLICT');
});

test('question reads are scoped to the user, block and current grant', () => {
  const block = { userId: 'student', size: 40, status: 'active',
    source: 'trial', grantId: 't1' };
  const access = effectiveAccess({ userId: 'student', trial, now });
  assert.equal(decideQuestionRead({ userId: 'student', block,
    position: 0, access }).allowed, true);
  assert.equal(decideQuestionRead({ userId: 'other', block,
    position: 0, access }).code, 'NOT_FOUND');
  assert.equal(decideQuestionRead({ userId: 'student', block,
    position: 40, access }).code, 'NOT_FOUND');
  assert.equal(decideQuestionRead({ userId: 'student', block,
    position: 0, access: { kind: 'none' } }).code, 'ACCESS_REQUIRED');
  assert.equal(decideQuestionRead({ userId: 'student', block,
    position: 0, access: { kind: 'trial', grantId: 't2' } }).code,
  'ACCESS_REQUIRED');
});
