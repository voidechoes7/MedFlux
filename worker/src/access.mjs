/**
 * Server-side QYNX policy. All identities, grants, blocks and MFA assurance
 * supplied to these functions MUST be verified by the Worker against Supabase.
 * Never accept ownerActive, userId, aal or an entitlement from client JSON.
 */

const MODES = new Set(['tutor', 'exam']);

function instant(value) {
  const time = Date.parse(value);
  if (!Number.isFinite(time)) throw new TypeError('Invalid UTC timestamp');
  return time;
}

export function addCalendarMonthsUTC(start, months) {
  if (![1, 3, 6].includes(months)) throw new RangeError('Unsupported plan');
  const date = new Date(instant(start));
  const first = new Date(Date.UTC(
    date.getUTCFullYear(), date.getUTCMonth() + months, 1,
    date.getUTCHours(), date.getUTCMinutes(), date.getUTCSeconds(),
    date.getUTCMilliseconds(),
  ));
  const lastDay = new Date(Date.UTC(
    first.getUTCFullYear(), first.getUTCMonth() + 1, 0,
  )).getUTCDate();
  first.setUTCDate(Math.min(date.getUTCDate(), lastDay));
  return first.toISOString();
}

function live(period, now) {
  return period?.status === 'active' &&
    instant(period.startsAt) <= now && now < instant(period.expiresAt);
}

export function effectiveAccess({
  userId, ownerUserId, ownerActive, subscription, trial, now,
}) {
  if (!userId || !now) return { kind: 'none' };
  const timestamp = instant(now); // server UTC; no client clock
  if (ownerActive === true && userId === ownerUserId) {
    return { kind: 'owner' };
  }
  if (subscription?.userId === userId && live(subscription, timestamp)) {
    return { kind: 'paid', expiresAt: subscription.expiresAt };
  }
  if (trial?.userId === userId && live(trial, timestamp)) {
    return { kind: 'trial', grantId: trial.id, expiresAt: trial.expiresAt };
  }
  return { kind: 'none' };
}

export function decideCreateBlock({
  userId, mode, size, idempotencyKey, existingRequest,
  trialModesUsed = [], access,
}) {
  if (!userId || !MODES.has(mode) || !Number.isInteger(size) ||
      size < 1 || size > 40 || !idempotencyKey) {
    return { allowed: false, code: 'INVALID_REQUEST' };
  }
  if (existingRequest) {
    if (existingRequest.userId !== userId ||
        existingRequest.mode !== mode || existingRequest.size !== size) {
      return { allowed: false, code: 'IDEMPOTENCY_CONFLICT' };
    }
    return { allowed: true, replay: true, blockId: existingRequest.blockId };
  }
  if (access?.kind === 'owner' || access?.kind === 'paid') {
    return { allowed: true, replay: false, source: access.kind };
  }
  if (access?.kind !== 'trial') {
    return { allowed: false, code: 'ACCESS_REQUIRED' };
  }
  if (size !== 40) return { allowed: false, code: 'TRIAL_BLOCK_SIZE' };
  if (trialModesUsed.includes(mode)) {
    return { allowed: false, code: 'TRIAL_MODE_USED' };
  }
  return { allowed: true, replay: false, source: 'trial', grantId: access.grantId };
}

export function decideQuestionRead({ userId, block, position, access }) {
  if (!userId || !block || block.userId !== userId ||
      !Number.isInteger(position) || position < 0 ||
      position >= block.size) {
    return { allowed: false, code: 'NOT_FOUND' };
  }
  if (block.status !== 'active' && block.status !== 'finished') {
    return { allowed: false, code: 'BLOCK_UNAVAILABLE' };
  }
  if (access?.kind === 'owner') return { allowed: true };
  if (block.source === 'trial') {
    return access?.kind === 'trial' && access.grantId === block.grantId
      ? { allowed: true } : { allowed: false, code: 'ACCESS_REQUIRED' };
  }
  return access?.kind === 'paid'
    ? { allowed: true } : { allowed: false, code: 'ACCESS_REQUIRED' };
}

export function canAdminister({ userId, ownerUserId, ownerActive, aal,
  sessionVerified }) {
  return Boolean(userId && userId === ownerUserId && ownerActive === true &&
    aal === 'aal2' && sessionVerified === true);
}
