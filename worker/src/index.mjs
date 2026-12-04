import {ownerPasskeys} from './owner-passkeys.mjs';
import {nativeMedia} from './native-media.mjs';
import {trialInvitation,redeemTrial,recoveryKey,recoverPassword,usernameEntry,usernameProfile,flashcards} from './private-auth.mjs';
import {passwordResetPage} from './password-reset.mjs';
import {generalBackup,computerBackup} from './general-backup.mjs';
import { summarizeProgress } from './progress-summary.mjs';
import { withCaseContext, CaseContextError } from './case-context.mjs';
import { effectiveAccess, decideQuestionRead } from './access.mjs';
import {accountProfile,accountSessions,ownerRecovery,checkpointAfterAnswer} from './account-tools.mjs';

// Enable only after the approved v2 trial migration is applied.
const TRIAL_POLICY_READY = true;

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const SAFE_HEADERS = {
  'Cache-Control': 'no-store, max-age=0',
  'Pragma': 'no-cache',
  'Referrer-Policy': 'no-referrer',
  'X-Content-Type-Options': 'nosniff',
  'Strict-Transport-Security': 'max-age=31536000; includeSubDomains',
};

function json(body, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...SAFE_HEADERS, 'Content-Type': 'application/json; charset=utf-8' },
  });
}

function configured(env) {
  if (!env.SUPABASE_URL || !env.SUPABASE_PUBLISHABLE_KEY ||
      !env.SUPABASE_SECRET_KEY || !env.CONTENT ||
      typeof env.QYNX_RATE?.limit !== 'function') {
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
  if(!UUID.test(user?.id ?? '')) return null;
  // A signed, unexpired JWT can outlive sign-out. Check its exact session too.
  let claims;
  try { claims=JSON.parse(atob(authorization.slice(7).split('.')[1].replace(/-/g,'+').replace(/_/g,'/'))); }
  catch { return null; }
  if(claims.sub!==user.id || !UUID.test(claims.session_id ?? '')) return null;
  const live=await fetcher(new URL('/rest/v1/rpc/qynx_session_active',base),{
    method:'POST',headers:{apikey:env.SUPABASE_SECRET_KEY,'Content-Type':'application/json'},
    body:JSON.stringify({p_user_id:user.id,p_session_id:claims.session_id}),cache:'no-store'});
  if(!live.ok) throw new Error('Session verification unavailable');
  return await live.json()===true ? user.id : null;
}

function verifiedAal(request, userId) {
  try {
    // Only inspect the SAME JWT that /auth/v1/user already accepted.
    const token = request.headers.get('Authorization')?.slice(7) ?? '';
    const encoded = token.split('.')[1];
    const claims = JSON.parse(atob(encoded.replace(/-/g, '+').replace(/_/g, '/')));
    return claims.sub === userId && claims.aal === 'aal2';
  } catch {
    return false;
  }
}

async function ownerAuthorized(request, userId, env, base, fetcher) {
  if (userId !== env.OWNER_USER_ID || !verifiedAal(request, userId)) {
    return false;
  }
  const records = await rows(base, env, 'qynx_admins', 'active',
    { user_id: `eq.${userId}`, limit: '1' }, fetcher);
  return records[0]?.active === true;
}

async function codeHash(code) {
  const bytes = await crypto.subtle.digest('SHA-256',
    new TextEncoder().encode(`qynx-order-v1:${code}`));
  return `\\x${[...new Uint8Array(bytes)]
    .map((part) => part.toString(16).padStart(2, '0')).join('')}`;
}

async function linkCode(userId, env, base, fetcher) {
  const alphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
  const random = crypto.getRandomValues(new Uint8Array(12));
  const code = [...random].map((value) => alphabet[value & 31]).join('');
  const expiresAt = new Date(Date.now() + 14 * 86400_000).toISOString();
  const url = new URL('/rest/v1/qynx_accounts', base);
  url.searchParams.set('on_conflict', 'user_id');
  const response = await fetcher(url, {
    method: 'POST',
    headers: {
      apikey: env.SUPABASE_SECRET_KEY,
      'Content-Type': 'application/json',
      Prefer: 'resolution=merge-duplicates',
    },
    body: JSON.stringify({
      user_id: userId, order_code_hash: await codeHash(code),
      order_code_expires_at: expiresAt,
    }),
    cache: 'no-store',
  });
  if (!response.ok) throw new Error('Link code unavailable');
  return json({ code, expiresAt });
}

async function lookupCode(code, env, base, fetcher) {
  if (!/^[A-HJ-NP-Z2-9]{12}$/.test(code)) return null;
  const records = await rows(base, env, 'qynx_accounts',
    'user_id,created_at,order_code_expires_at',
    { order_code_hash: `eq.${await codeHash(code)}`,
      limit: '1' }, fetcher);
  const record = records[0];
  if (!record || Date.parse(record.order_code_expires_at) <= Date.now()) {
    return null;
  }
  return record;
}

async function changeAccess(request, actorId, env, base, fetcher) {
  let body;
  try {
    const raw = await request.text();
    if (raw.length > 1024) return json({ error: 'INVALID_REQUEST' }, 400);
    body = JSON.parse(raw);
  } catch {
    return json({ error: 'INVALID_REQUEST' }, 400);
  }
  if (!body || !(UUID.test(body.userId ?? '') !== /^[A-HJ-NP-Z2-9]{12}$/.test(body.code ?? '')) ||
      !['set_custom','set_trial','approve_trial','grant','renew','suspend','resume','revoke']
        .includes(body.action) ||
      (['grant','renew'].includes(body.action) &&
        (![1,3,6].includes(body.months) ||
          typeof body.reference !== 'string' ||
          body.reference.length < 3 || body.reference.length > 100))) {
    return json({ error: 'INVALID_REQUEST' }, 400);
  }
  if(body.action==='set_trial' && (!Number.isInteger(body.durationSeconds) || body.durationSeconds<60 || body.durationSeconds>2592000)) return json({error:'INVALID_REQUEST'},400);
  if(body.action==='set_custom') {
    const seconds=body.durationSeconds,months=body.months;
    if((seconds==null)===(months==null) ||
      (seconds!=null && (!Number.isInteger(seconds)||seconds<60||seconds>316224000)) ||
      (months!=null && (!Number.isInteger(months)||months<1||months>120))) return json({error:'INVALID_REQUEST'},400);
  }
  const account = body.userId ? {user_id: body.userId} : await lookupCode(body.code, env, base, fetcher);
  if (!account) return json({ error: 'ACCOUNT_NOT_FOUND' }, 404);
  const timed=body.action==='set_trial',custom=body.action==='set_custom';
  const rpc = new URL('/rest/v1/rpc/'+(custom?'qynx_set_custom_access':timed?'qynx_set_trial_duration':'qynx_change_access'), base);
  const response = await fetcher(rpc, {
    method: 'POST',
    headers: {
      apikey: env.SUPABASE_SECRET_KEY,
      'Content-Type': 'application/json',
    },
    body: JSON.stringify({
      p_actor: actorId, p_owner: env.OWNER_USER_ID,
      p_subject: account.user_id, ...(custom ? {p_seconds:body.durationSeconds??null,p_months:body.months??null} : timed ? {p_seconds:body.durationSeconds} : {p_action: body.action,
      p_months: ['grant','renew'].includes(body.action) ?
        body.months : null,
      p_reference: typeof body.reference === 'string' ?
        body.reference.slice(0, 100) : null}),
    }),
    cache: 'no-store',
  });
  if (!response.ok) throw new Error('Access update unavailable');
  const result = await response.json();
  if (result?.error) return json({ error: result.error }, 409);
  return json(result);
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
  const [paidRows, trialRows, ownerRows, accountRows] = await Promise.all([
    rows(base, env, 'qynx_paid_access', 'user_id,starts_at,expires_at,status',
      { user_id: `eq.${userId}`, limit: '1' }, fetcher),
    rows(base, env, 'qynx_trial_grants', 'id,user_id,starts_at,expires_at,status',
      { user_id: `eq.${userId}`, limit: '1' }, fetcher),
    env.OWNER_USER_ID === userId
      ? rows(base, env, 'qynx_admins', 'user_id,active',
        { user_id: `eq.${userId}`, limit: '1' }, fetcher)
      : Promise.resolve([]),
    rows(base, env, 'qynx_accounts', 'blocked', {user_id: `eq.${userId}`, limit: '1'}, fetcher),
  ]);
  if (accountRows[0]?.blocked && userId !== env.OWNER_USER_ID) return {kind: 'none'};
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
  if(access.kind==='none') {
    const ended=paid??trial;
    if(ended?.status==='active'&&Date.parse(ended.expires_at)<=Date.now()) access.reason=paid?'access_expired':'trial_expired';
  }
  return access;
}

async function me(userId, env, base, fetcher, request) {
  const visit = await fetcher(new URL('/rest/v1/rpc/qynx_register_visit', base), {
    method: 'POST', headers: {apikey: env.SUPABASE_SECRET_KEY, 'Content-Type':'application/json'},
    body: JSON.stringify({p_user_id:userId,p_owner:env.OWNER_USER_ID,
      p_ip:request.headers.get('CF-Connecting-IP'),p_country:request.cf?.country ?? null}), cache:'no-store'});
  if (!visit.ok) throw new Error('Registration unavailable');
  const access = await accessFor(userId, env, base, fetcher);
  return json({ userId, access: access.kind, expiresAt: access.expiresAt ?? null, trialPolicyReady:TRIAL_POLICY_READY,serverTime:new Date().toISOString(),...(access.reason?{accessReason:access.reason}:{}) });
}

async function progress(userId, env, base, fetcher) {
  const response = await fetcher(
    new URL('/rest/v1/rpc/qynx_progress_summary', base), {
      method: 'POST',
      headers: { apikey: env.SUPABASE_SECRET_KEY,
        'Content-Type': 'application/json' },
      body: JSON.stringify({ p_user_id: userId }),
      cache: 'no-store',
    });
  if (!response.ok) throw new Error('Progress unavailable');
  const result = await response.json();
  if (!Number.isInteger(result?.blocks) ||
      !Number.isInteger(result?.answered) ||
      !Array.isArray(result?.subjects)) {
    throw new Error('Invalid progress response');
  }
  // Read-only enrichment uses existing grants; no production schema or ACL change.
  const [subjects,systems]=await Promise.all([
    rows(base,env,'qynx_catalog_subjects','id,name,question_count',{limit:'200'},fetcher),
    rows(base,env,'qynx_catalog_systems','id,name,question_count',{limit:'500'},fetcher),
  ]);
  const entries=[];
  for(let page=0;page<100;page++) {
    const batch=await rows(base,env,'qynx_block_items',
      'question_id,position,qynx_blocks!inner(id,mode,status),qynx_attempts!inner(is_correct),qynx_catalog_questions!inner(subject_id,system_id)',
      {'qynx_blocks.user_id':`eq.${userId}`,'qynx_blocks.deleted_at':'is.null',
        order:'block_id.asc,position.asc',limit:'1000',offset:String(page*1000)},fetcher);
    entries.push(...batch);
    if(batch.length<1000) return json(summarizeProgress(result,entries,subjects,systems));
  }
  throw new Error('Progress metadata exceeds bounded read');
}

async function catalog(userId, env, base, fetcher) {
  const [subjects, systems, intersections] = await Promise.all([
    rows(base, env, 'qynx_catalog_subjects', 'id,name,question_count',
      { order: 'id.asc', question_count: 'gt.0', limit: '200' }, fetcher),
    rows(base, env, 'qynx_catalog_systems', 'id,name,question_count',
      { order: 'id.asc', question_count: 'gt.0', limit: '500' }, fetcher),
    rows(base, env, 'qynx_catalog_subject_system_counts',
      'subject_id,system_id,question_count',
      { order: 'subject_id.asc,system_id.asc', limit: '3000' }, fetcher),
  ]);
  const clean = (items) => items.map(({ id, name, question_count }) => ({
    id, name, questionCount: question_count,
  }));
  const response=await fetcher(new URL('/rest/v1/rpc/qynx_available_catalog',base),{
    method:'POST',headers:{apikey:env.SUPABASE_SECRET_KEY,'Content-Type':'application/json'},
    body:JSON.stringify({p_user_id:userId}),cache:'no-store'});
  if(!response.ok) throw new Error('Question pool unavailable');
  const pool=await response.json();
  const counts=(row)=>['total','answered','reserved','available'].every(k=>Number.isSafeInteger(row?.[k])&&row[k]>=0)
    &&row.total===row.answered+row.reserved+row.available;
  if(pool?.version!==1||!counts(pool)||!Array.isArray(pool.subjectSystemCounts)||pool.subjectSystemCounts.length>3000
    ||!pool.subjectSystemCounts.every(c=>Number.isInteger(c.subjectId)&&Number.isInteger(c.systemId)&&counts(c)))
    throw new Error('Invalid question pool');
  const cleanCounts=({total,answered,reserved,available})=>({total,answered,reserved,available});
  const availability={version:1,...cleanCounts(pool),subjectSystemCounts:pool.subjectSystemCounts.map(c=>({
    subjectId:c.subjectId,systemId:c.systemId,...cleanCounts(c)}))};
  return json({ subjects: clean(subjects), systems: clean(systems),
    availability,
    subjectSystemCounts: intersections.map(({ subject_id, system_id,
      question_count }) => ({ subjectId: subject_id, systemId: system_id,
      questionCount: question_count })) });
}

const COLLECTION_ID = /^[a-z0-9][a-z0-9-]{0,79}$/;

async function personalCatalog(userId, collection, env, base, fetcher) {
  if (userId !== env.OWNER_USER_ID) {
    return collection === null ? json({collections: []}) : json({error: 'ACCESS_REQUIRED'}, 403);
  }
  if (collection !== null && !COLLECTION_ID.test(collection)) {
    return json({error: 'INVALID_REQUEST'}, 400);
  }
  const response = await fetcher(new URL('/rest/v1/rpc/qynx_personal_catalog', base), {
    method: 'POST',
    headers: {apikey: env.SUPABASE_SECRET_KEY, 'Content-Type': 'application/json'},
    body: JSON.stringify({p_user_id: userId, p_owner_user_id: env.OWNER_USER_ID, p_collection: collection}),
    cache: 'no-store',
  });
  if (!response.ok) throw new Error('Personal catalog unavailable');
  const result = await response.json();
  if (!Array.isArray(result?.collections) || result.collections.length > 200) {
    throw new Error('Invalid personal catalog');
  }
  if (collection === null) return json({collections: result.collections});
  if (!result.collections.some(item => item.id === collection)) {
    return json({error: 'COLLECTION_NOT_FOUND'}, 404);
  }
  return json(result);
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
      !/^[A-Za-z0-9_-]{16,100}$/.test(body.idempotencyKey) ||
      ![body.subjectIds, body.systemIds].every((ids, index) =>
        ids == null || (Array.isArray(ids) &&
          ids.length > 0 && ids.length <= (index === 0 ? 20 : 200) &&
          ids.every((id) => Number.isInteger(id) && id >= 0)))) {
    return json({ error: 'INVALID_REQUEST' }, 400);
  }
  const collection = body.collectionId;
  if (collection !== undefined && (typeof collection !== 'string' ||
      !COLLECTION_ID.test(collection) || collection === 'step1-main')) {
    return json({error: 'INVALID_REQUEST'}, 400);
  }
  if (collection && userId !== env.OWNER_USER_ID) {
    return json({error: 'ACCESS_REQUIRED'}, 403);
  }
  // The identity and owner ID come exclusively from verified server state.
  const rpcName = collection ? 'qynx_create_collection_block' : 'qynx_create_filtered_block';
  const rpc = new URL('/rest/v1/rpc/' + rpcName, base);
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
      p_subject_ids: body.subjectIds ?? null,
      p_system_ids: body.systemIds ?? null,
      ...(collection ? {p_collection: collection} : {}),
    }),
    cache: 'no-store',
  });
  if (!response.ok) throw new Error('QYNX transaction unavailable');
  const result = await response.json();
  const status = {
    INVALID_REQUEST: 400, ACCESS_REQUIRED: 403,
    TRIAL_BLOCK_SIZE: 403, TRIAL_MODE_USED: 403,
    IDEMPOTENCY_CONFLICT: 409, CATALOG_NOT_READY: 503,
    NOT_ENOUGH_QUESTIONS: 409, BLOCK_RATE_LIMIT: 429, COLLECTION_NOT_FOUND: 404,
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

async function blockSummary(userId, env, base, fetcher, blockId = null) {
  const filters = { user_id: `eq.${userId}`, deleted_at: 'is.null',
    order: 'created_at.desc', limit: blockId ? '1' : '30' };
  if (blockId) filters.id = `eq.${blockId}`;
  const blocks = await rows(base, env, 'qynx_blocks',
    'id,user_id,mode,access_source,trial_grant_id,question_count,status,created_at,finished_at,current_position,elapsed_seconds,session_state,clock_updated_at,collection_id',
    filters, fetcher);
  if (blockId && !blocks.length) return json({ error: 'NOT_FOUND' }, 404);
  const clean = (block) => ({
    id: block.id, mode: block.mode, source: block.access_source,
    size: block.question_count, status: block.status,
    collectionId: block.collection_id ?? 'step1-main',
    prefetchAllowed: !block.collection_id || block.collection_id === 'step1-main',
    createdAt: block.created_at, finishedAt: block.finished_at,
    currentPosition: block.current_position, elapsedSeconds: block.elapsed_seconds ?? 0,
    sessionState: block.session_state ?? 'paused', clockUpdatedAt: block.clock_updated_at,
  });
  if (!blockId) return json({ blocks: blocks.map(clean) });
  const attempts = await rows(base, env, 'qynx_attempts',
    'position,selected_answer,answered_at',
    { block_id: `eq.${blockId}`, order: 'position.asc', limit: '40' },
    fetcher);
  const output = { ...clean(blocks[0]), attempts: attempts.map((entry) => ({
    position: entry.position, selectedAnswer: entry.selected_answer,
    answeredAt: entry.answered_at,
  })) };
  // Exam metadata and correctness are disclosed only after server completion.
  if (blocks[0].status !== 'finished') return json(output);
  const access = await accessFor(userId, env, base, fetcher);
  const allowed = decideQuestionRead({userId, position:0, access, block:{
    userId:blocks[0].user_id, status:blocks[0].status,
    size:blocks[0].question_count, source:blocks[0].access_source,
    grantId:blocks[0].trial_grant_id}});
  if (!allowed.allowed || (blocks[0].collection_id &&
      blocks[0].collection_id !== 'step1-main' && access.kind !== 'owner')) return json(output);
  const [items, scored, subjects, systems] = await Promise.all([
    rows(base,env,'qynx_block_items','position,question_id',
      {block_id:`eq.${blockId}`,order:'position.asc',limit:'40'},fetcher),
    rows(base,env,'qynx_attempts','position,is_correct',
      {block_id:`eq.${blockId}`,limit:'40'},fetcher),
    rows(base,env,'qynx_catalog_subjects','id,name',{limit:'200'},fetcher),
    rows(base,env,'qynx_catalog_systems','id,name',{limit:'500'},fetcher),
  ]);
  if (items.some(i=>!UUID.test(i.question_id))) throw new Error('Invalid review manifest');
  const records = items.length ? await rows(base,env,'qynx_catalog_questions',
    'id,source_id,subject_id,system_id,r2_object_key,published',
    {id:`in.(${items.map(i=>i.question_id).join(',')})`,limit:'40'},fetcher) : [];
  let next=0;
  const reviewItems=[];
  async function loadReview() {
    while(next<items.length) {
      const item=items[next++], record=records.find(r=>r.id===item.question_id);
      const attempt=attempts.find(a=>a.position===item.position);
      let correct=scored.find(a=>a.position===item.position)?.is_correct ?? null;
      let topic=null;
      if(record?.published && /^private\/v[1-9][0-9]*\/questions\/[0-9a-f-]{36}\.json$/.test(record.r2_object_key)) {
        try {
          const object=await env.CONTENT.get(record.r2_object_key);
          if(object && object.size<=200000) {
            const content=await object.json();
            if(content.id===item.question_id) {
              topic=typeof content.title==='string'?content.title.slice(0,300):null;
              if(attempt && correct===null && Number.isInteger(content.correctAnswerId))
                correct=attempt.selected_answer===content.correctAnswerId;
            }
          }
        } catch { /* Scores and rows remain available during a title-read failure. */ }
      }
      reviewItems.push({position:item.position, sourceId:record?.source_id ?? null,
        subject:subjects.find(s=>s.id===record?.subject_id)?.name ?? null,
        system:systems.find(s=>s.id===record?.system_id)?.name ?? null,
        topic, answered:Boolean(attempt), correct:attempt?correct:null});
    }
  }
  await Promise.all(Array.from({length:4},()=>loadReview()));
  output.items=reviewItems.sort((a,b)=>a.position-b.position);
  return json(output);
}

async function manageStudy(request, userId, env, base, fetcher, blockId = null) {
  let body;
  try {
    const raw = await request.text();
    if (raw.length > 100) throw 0;
    body = JSON.parse(raw);
  } catch { return json({ error: 'INVALID_REQUEST' }, 400); }
  if (body?.confirmation !== (blockId ? 'DELETE' : 'RESET')) {
    return json({ error: 'CONFIRMATION_REQUIRED' }, 400);
  }
  const response = await fetcher(new URL('/rest/v1/rpc/qynx_manage_study', base), {
    method: 'POST', headers: { apikey: env.SUPABASE_SECRET_KEY,
      'Content-Type': 'application/json' },
    body: JSON.stringify({ p_user_id: userId,
      p_action: blockId ? 'delete_session' : 'reset', p_block_id: blockId }),
    cache: 'no-store',
  });
  if (!response.ok) throw new Error('Study management unavailable');
  const result = await response.json();
  if (result?.error) return json({ error: result.error },
    result.error === 'NOT_FOUND' ? 404 : 400);
  return json(result);
}

async function savePosition(request, userId, env, base, fetcher, blockId) {
  let body;
  try {
    if (Number(request.headers.get('content-length') || 0) > 100) throw 0;
    const raw = await request.text();
    if (raw.length > 100) throw 0;
    body = JSON.parse(raw);
  } catch { return json({ error: 'INVALID_REQUEST' }, 400); }
  const position = body?.position;
  if (!UUID.test(blockId) || !Number.isInteger(position) ||
      position < 0 || position > 39) {
    return json({ error: 'INVALID_REQUEST' }, 400);
  }
  const block = (await rows(base, env, 'qynx_blocks',
    'id,user_id,mode,access_source,trial_grant_id,question_count,status,collection_id',
    { id: `eq.${blockId}`, user_id: `eq.${userId}`, deleted_at: 'is.null', limit: '1' }, fetcher))[0];
  if (!block) return json({ error: 'NOT_FOUND' }, 404);
  const access = await accessFor(userId, env, base, fetcher);
  const allowed = decideQuestionRead({ userId, position, access,
    block: { userId: block.user_id, status: block.status,
      source: block.access_source, grantId: block.trial_grant_id,
      size: block.question_count } });
  if (!allowed.allowed) return json({ error: allowed.code },
    allowed.code === 'NOT_FOUND' ? 404 : 403);
  if (body.elapsedSeconds != null) {
    if (!Number.isInteger(body.elapsedSeconds) || body.elapsedSeconds<0 || body.elapsedSeconds>604800 || typeof body.paused!=='boolean')
      return json({error:'INVALID_REQUEST'},400);
    const response = await fetcher(new URL('/rest/v1/rpc/qynx_save_clock',base), {
      method:'POST',headers:{apikey:env.SUPABASE_SECRET_KEY,'Content-Type':'application/json'},
      body:JSON.stringify({p_user_id:userId,p_block_id:blockId,p_position:position,p_elapsed:body.elapsedSeconds,p_paused:body.paused}),cache:'no-store'});
    if(!response.ok) throw new Error('Clock unavailable');
    const result=await response.json();
    return json(result,result.error ? (result.error==='NOT_FOUND'?404:400):200);
  }
  const url = new URL('/rest/v1/qynx_blocks', base);
  url.searchParams.set('id', `eq.${blockId}`);
  url.searchParams.set('user_id', `eq.${userId}`);
  url.searchParams.set('status', 'eq.active');
  url.searchParams.set('deleted_at', 'is.null');
  const response = await fetcher(url, { method: 'PATCH', headers: {
    apikey: env.SUPABASE_SECRET_KEY,
    'Content-Type': 'application/json', Prefer: 'return=minimal',
  }, body: JSON.stringify({ current_position: position }),
  cache: 'no-store' });
  if (!response.ok) throw new Error('Position update unavailable');
  return json({ position });
}

async function finishBlock(userId, env, base, fetcher, blockId) {
  const response = await fetcher(new URL('/rest/v1/rpc/qynx_finish_block', base), {
    method: 'POST',
    headers: { apikey: env.SUPABASE_SECRET_KEY,
      'Content-Type': 'application/json' },
    body: JSON.stringify({
      p_user_id: userId,
      p_owner_user_id: UUID.test(env.OWNER_USER_ID ?? '') ?
        env.OWNER_USER_ID : null,
      p_block_id: blockId,
    }), cache: 'no-store',
  });
  if (!response.ok) throw new Error('Finish transaction unavailable');
  const result = await response.json();
  if (result?.error) return json({ error: result.error },
    result.error === 'NOT_FOUND' ? 404 : 403);
  return json({ id: result.id, finishedAt: result.finishedAt,
    replay: result.replay });
}

async function enrichCase(content,env,base,fetcher,collection = 'step1-main') {
 return withCaseContext(content,async(id)=>{
  const r=(await rows(base,env,'qynx_catalog_questions','id,r2_object_key,published,collection_id',{id:`eq.${id}`,limit:'1'},fetcher))[0];
  if(!r?.published||(r.collection_id ?? 'step1-main') !== collection||!/^private\/v[1-9][0-9]*\/questions\/[0-9a-f-]{36}\.json$/.test(r.r2_object_key)) throw new Error('Case unavailable');
  const o=await env.CONTENT.get(r.r2_object_key);if(!o||o.size>200000)throw new Error('Case unavailable');return o.json();
 });
}

async function resolveQuestion(userId, env, base, fetcher, blockId, index) {
  const position = Number(index);
  if (!UUID.test(blockId) || !/^(0|[1-9][0-9]?)$/.test(index) ||
      position >= 40) return json({ error: 'NOT_FOUND' }, 404);
  const block = (await rows(base, env, 'qynx_blocks',
    'id,user_id,mode,access_source,trial_grant_id,question_count,status,collection_id',
    { id: `eq.${blockId}`, user_id: `eq.${userId}`, deleted_at: 'is.null', limit: '1' },
    fetcher))[0];
  if (!block) return json({ error: 'NOT_FOUND' }, 404);
  const access = await accessFor(userId, env, base, fetcher);
  if (block.collection_id && block.collection_id !== 'step1-main' && access.kind !== 'owner') {
    return json({error: 'ACCESS_REQUIRED'}, 403);
  }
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
    'id,source_id,r2_object_key,published,collection_id',
    { id: `eq.${item.question_id}`, limit: '1' }, fetcher))[0];
  if (!selected?.published || (selected.collection_id ?? 'step1-main') !==
      (block.collection_id ?? 'step1-main') ||
      !/^private\/v[1-9][0-9]*\/questions\/[0-9a-f-]{36}\.json$/.test(
        selected.r2_object_key)) {
    throw new Error('Content record unavailable');
  }
  const object = await env.CONTENT.get(selected.r2_object_key);
  if (!object || object.size > 200_000) throw new Error('Question unavailable');
  let content = await object.json();
  if (content.id !== item.question_id || !Array.isArray(content.choices)) {
    throw new Error('Question mismatch');
  }
  content=await enrichCase(content,env,base,fetcher,block.collection_id);
  return { block, content, position, sourceId: selected.source_id };
}

function mediaIdsIn(markup) {
  const inline = Array.from(markup.matchAll(
    /qynx-media:([0-9a-f-]{36})/gi), (match) => match[1]);
  return new Set(inline);
}

function questionVisibleMediaIds(content) {
  const markup = [content.stemHtml,
    ...(content.choices ?? []).map((choice) => choice.html)].join(' ');
  return new Set([...(content.mediaRoleVersion === 2 ? content.attachedMediaIds ?? [] : []),
    ...mediaIdsIn(markup)]);
}

function questionMediaIds(content) {
  return new Set([...questionVisibleMediaIds(content),
    ...(content.explanationMediaIds ?? []),
    ...mediaIdsIn(content.explanationHtml ?? '')]);
}

async function question(userId, env, base, fetcher, blockId, index) {
  const resolved = await resolveQuestion(userId, env, base, fetcher,
    blockId, index);
  if (resolved instanceof Response) return resolved;
  const { block, content, position, sourceId } = resolved;
  const cleanChoices = content.choices.map(({ id, html }) => ({ id, html }));
  const [marked, notes] = await Promise.all([
    rows(base, env, 'qynx_bookmarks', 'question_id',
      { user_id: `eq.${userId}`, question_id: `eq.${content.id}`,
        limit: '1' }, fetcher),
    rows(base, env, 'qynx_notes', 'body',
      { user_id: `eq.${userId}`, question_id: `eq.${content.id}`,
        limit: '1' }, fetcher),
  ]);
  // An exam only reveals answers after finishing; Tutor reveal also follows
  // a server-recorded answer. This initial read contains no solution.
  return json({
    id: content.id, sourceId, position, mode: block.mode,
    bookmarked: marked.length > 0, note: notes[0]?.body ?? '',
    stemHtml: content.stemHtml,
    choices: cleanChoices, questionType: content.questionType,
    questionFormatType: content.questionFormatType,
    attachedMediaIds: content.mediaRoleVersion === 2 ? content.attachedMediaIds ?? [] : [],
    media: (content.media ?? []).filter(({ id }) =>
      questionVisibleMediaIds(content).has(id)).map(({ id, mime }) => ({ id, mime })),
  });
}

async function review(userId, kind, env, base, fetcher) {
  if ((await accessFor(userId, env, base, fetcher)).kind === 'none') {
    return json({ error: 'ACCESS_REQUIRED' }, 403);
  }
  const response = await fetcher(
    new URL('/rest/v1/rpc/qynx_review_items', base), {
      method: 'POST',
      headers: { apikey: env.SUPABASE_SECRET_KEY,
        'Content-Type': 'application/json' },
      body: JSON.stringify({ p_user_id: userId, p_kind: kind }),
      cache: 'no-store',
    });
  if (!response.ok) throw new Error('Review unavailable');
  const items = await response.json();
  if (!Array.isArray(items) || items.length > 100) {
    throw new Error('Invalid review response');
  }
  const ids=[...new Set(items.map(i=>i.blockId).filter(id=>UUID.test(id)))];
  if(!ids.length) return json({items:[]});
  const blocks=await rows(base,env,'qynx_blocks','id,mode,status,question_count,created_at',
    {id:`in.(${ids.join(',')})`,user_id:`eq.${userId}`,deleted_at:'is.null',limit:'100'},fetcher);
  const questionIds=[...new Set(items.map(i=>i.questionId).filter(id=>UUID.test(id)))];
  const questions=questionIds.length?await rows(base,env,'qynx_catalog_questions','id,source_id',
    {id:`in.(${questionIds.join(',')})`,limit:'100'},fetcher):[];
  return json({items:items.flatMap(item=>{
    const block=blocks.find(b=>b.id===item.blockId);
    if(!block || (kind==='incorrect'&&block.mode==='exam'&&block.status!=='finished')) return [];
    return [{...item,createdAt:block.created_at,blockMode:block.mode,blockStatus:block.status,
      blockSize:block.question_count,sourceId:questions.find(q=>q.id===item.questionId)?.source_id??null,
      correct:block.mode==='exam'&&block.status!=='finished'?null:item.correct}];
  })});
}

async function findQuestion(userId, sourceId, env, base, fetcher) {
  if ((await accessFor(userId, env, base, fetcher)).kind === 'none') {
    return json({ error: 'ACCESS_REQUIRED' }, 403);
  }
  const response = await fetcher(
    new URL('/rest/v1/rpc/qynx_find_question', base), {
      method: 'POST',
      headers: { apikey: env.SUPABASE_SECRET_KEY,
        'Content-Type': 'application/json' },
      body: JSON.stringify({
        p_user_id: userId, p_source_id: Number(sourceId),
      }),
      cache: 'no-store',
    });
  if (!response.ok) throw new Error('Question lookup unavailable');
  const result = await response.json();
  if (!UUID.test(result?.blockId ?? '') ||
      !Number.isInteger(result?.position)) {
    return json({ error: 'NOT_FOUND' }, 404);
  }
  return json(result);
}

async function updateStudyFlag(request, userId, env, base, fetcher,
  blockId, index, kind) {
  const resolved = await resolveQuestion(userId, env, base, fetcher,
    blockId, index);
  if (resolved instanceof Response) return resolved;
  let body;
  try {
    const raw = await request.text();
    if (raw.length > 4200) return json({ error: 'INVALID_REQUEST' }, 400);
    body = JSON.parse(raw);
  } catch {
    return json({ error: 'INVALID_REQUEST' }, 400);
  }
  const id = resolved.content.id;
  const table = kind === 'bookmark' ? 'qynx_bookmarks' : 'qynx_notes';
  const url = new URL(`/rest/v1/${table}`, base);
  let method;
  let payload;
  if (kind === 'bookmark') {
    if (typeof body?.bookmarked !== 'boolean') {
      return json({ error: 'INVALID_REQUEST' }, 400);
    }
    method = body.bookmarked ? 'POST' : 'DELETE';
    if (body.bookmarked) payload = { user_id: userId, question_id: id };
  } else {
    if (typeof body?.note !== 'string' || body.note.length > 4000) {
      return json({ error: 'INVALID_REQUEST' }, 400);
    }
    method = body.note.trim() ? 'POST' : 'DELETE';
    if (method === 'POST') {
      payload = { user_id: userId, question_id: id,
        body: body.note.trim(), updated_at: new Date().toISOString() };
    }
  }
  if (method === 'POST') {
    url.searchParams.set('on_conflict', 'user_id,question_id');
  } else {
    url.searchParams.set('user_id', `eq.${userId}`);
    url.searchParams.set('question_id', `eq.${id}`);
  }
  const response = await fetcher(url, {
    method,
    headers: {
      apikey: env.SUPABASE_SECRET_KEY,
      'Content-Type': 'application/json',
      Prefer: method === 'POST'
        ? 'resolution=merge-duplicates,return=minimal' : 'return=minimal',
    },
    ...(payload ? { body: JSON.stringify(payload) } : {}),
    cache: 'no-store',
  });
  if (!response.ok) throw new Error('Study update unavailable');
  return json(kind === 'bookmark'
    ? { bookmarked: body.bookmarked }
    : { note: payload?.body ?? '' });
}

async function answer(request, userId, env, base, fetcher, blockId, index) {
  const resolved = await resolveQuestion(userId, env, base, fetcher,
    blockId, index);
  if (resolved instanceof Response) return resolved;
  let selectedAnswer;
  try {
    const raw = await request.text();
    if (raw.length > 256) return json({ error: 'INVALID_REQUEST' }, 400);
    selectedAnswer = JSON.parse(raw)?.selectedAnswer;
  } catch {
    return json({ error: 'INVALID_REQUEST' }, 400);
  }
  if (!Number.isInteger(selectedAnswer) ||
      !resolved.content.choices.some((choice) => choice.id === selectedAnswer)) {
    return json({ error: 'INVALID_REQUEST' }, 400);
  }
  const rpc = new URL('/rest/v1/rpc/qynx_answer_item_v2', base);
  const response = await fetcher(rpc, {
    method: 'POST',
    headers: {
      apikey: env.SUPABASE_SECRET_KEY,
      'Content-Type': 'application/json',
    },
    body: JSON.stringify({
      p_user_id: userId,
      p_owner_user_id: UUID.test(env.OWNER_USER_ID ?? '') ?
        env.OWNER_USER_ID : null,
      p_block_id: blockId, p_position: resolved.position,
      p_selected_answer: selectedAnswer,
      p_correct_answer: resolved.content.correctAnswerId,
    }),
    cache: 'no-store',
  });
  if (!response.ok) throw new Error('Answer transaction unavailable');
  const result = await response.json();
  if (result?.error) {
    const codes = {
      INVALID_REQUEST: 400, NOT_FOUND: 404,
      BLOCK_UNAVAILABLE: 403, ACCESS_REQUIRED: 403,
      ANSWER_CONFLICT: 409,
    };
    return json({ error: result.error }, codes[result.error] ?? 503);
  }
  const feedback = resolved.block.mode === 'tutor' ? {
    correctAnswerId: resolved.content.correctAnswerId,
    explanationHtml: resolved.content.explanationHtml,
    references: resolved.content.references,
    attachedMediaIds: resolved.content.explanationMediaIds ?? [],
    media: (resolved.content.media ?? []).map(({id,mime})=>({id,mime})),
  } : {};
  return json({
    selectedAnswer, answeredAt: result.answeredAt,
    replay: result.replay, ...feedback,
  });
}

async function solution(userId, env, base, fetcher, blockId, index) {
  const resolved = await resolveQuestion(userId, env, base, fetcher,
    blockId, index);
  if (resolved instanceof Response) return resolved;
  if (resolved.block.mode === 'exam' &&
      resolved.block.status !== 'finished') {
    return json({ error: 'EXAM_IN_PROGRESS' }, 403);
  }
  if (resolved.block.mode === 'tutor') {
    const attempt = await rows(base, env, 'qynx_attempts', 'position',
      { block_id: `eq.${blockId}`,
        position: `eq.${resolved.position}`, limit: '1' }, fetcher);
    if (!attempt.length) return json({ error: 'ANSWER_REQUIRED' }, 403);
  }
  return json({
    correctAnswerId: resolved.content.correctAnswerId,
    explanationHtml: resolved.content.explanationHtml,
    references: resolved.content.references,
    attachedMediaIds: resolved.content.explanationMediaIds ?? [],
    media: (resolved.content.media ?? []).map(({id,mime})=>({id,mime})),
  });
}

async function media(userId, env, base, fetcher, blockId, index, mediaId,
  rangeHeader, nativePlayback = false) {
  if (!UUID.test(mediaId)) return json({ error: 'NOT_FOUND' }, 404);
  const resolved = await resolveQuestion(userId, env, base, fetcher,
    blockId, index);
  if (resolved instanceof Response) return resolved;
  const record = (resolved.content.media ?? []).find(
    (entry) => entry.id === mediaId);
  if (!record || !/^private\/v[1-9][0-9]*\/media\/[0-9a-f-]{36}\.(jpg|png|gif|webp|mp4|mp3)$/.test(
    record.key ?? '')) return json({ error: 'NOT_FOUND' }, 404);
  if (!questionMediaIds(resolved.content).has(mediaId)) {
    return json({ error: 'NOT_FOUND' }, 404);
  }
  if (!questionVisibleMediaIds(resolved.content).has(mediaId)) {
    if (resolved.block.mode === 'exam' &&
        resolved.block.status !== 'finished') {
      return json({ error: 'EXAM_IN_PROGRESS' }, 403);
    }
    if (resolved.block.mode === 'tutor') {
      const attempts = await rows(base, env, 'qynx_attempts', 'position',
        { block_id: `eq.${blockId}`,
          position: `eq.${resolved.position}`, limit: '1' }, fetcher);
      if (!attempts.length) return json({ error: 'ANSWER_REQUIRED' }, 403);
    }
  }
  const types = {
    jpg: 'image/jpeg', png: 'image/png', gif: 'image/gif', webp: 'image/webp',
    mp4: 'video/mp4', mp3: 'audio/mpeg',
  };
  const ext = record.key.split('.').pop();
  if (record.mime !== types[ext]) throw new Error('Invalid media type');
  if (nativePlayback && (ext === 'mp4' || ext === 'mp3')) {
    return nativeMedia(env.CONTENT, record, rangeHeader, SAFE_HEADERS);
  }
  // A small byte range lets Android buffer video without storing the file.
  // Disallow unrestricted range requests and never return a public R2 URL.
  if (ext === 'mp4' && !rangeHeader) {
    return json({ error: 'RANGE_REQUIRED' }, 416);
  }
  let range;
  if (rangeHeader) {
    const match = /^bytes=([0-9]+)-([0-9]*)$/.exec(rangeHeader);
    if (!match) return json({ error: 'INVALID_RANGE' }, 416);
    const start = Number(match[1]);
    const end = match[2] ? Number(match[2]) : start + 1_048_575;
    if (!Number.isSafeInteger(start) || !Number.isSafeInteger(end) ||
        end < start || end - start >= 1_048_576) {
      return json({ error: 'INVALID_RANGE' }, 416);
    }
    range = { offset: start, length: end - start + 1 };
  }
  const object = await env.CONTENT.get(record.key, range ? { range } : {});
  if (!object || object.size > 80_000_000 ||
      (!range && object.size > 5_000_000)) {
    throw new Error('Media unavailable');
  }
  const headers = {
    ...SAFE_HEADERS,
    'Content-Type': record.mime,
    'Content-Disposition': 'inline',
    'Accept-Ranges': 'bytes',
  };
  if (range) {
    const realStart = object.range?.offset;
    const realLength = object.range?.length;
    if (realStart !== range.offset || !realLength) {
      return json({ error: 'INVALID_RANGE' }, 416);
    }
    headers['Content-Range'] =
      `bytes ${realStart}-${realStart + realLength - 1}/${object.size}`;
  }
  return new Response(object.body, {
    status: range ? 206 : 200, headers,
  });
}


async function ownerUsers(url,actor,env,base,fetcher) {
  const search=url.searchParams.get('search') ?? '';
  const offset=Number(url.searchParams.get('offset') ?? 0);
  if(search.length>100 || !Number.isInteger(offset) || offset<0 || offset>100000)
    return json({error:'INVALID_REQUEST'},400);
  const response=await fetcher(new URL('/rest/v1/rpc/qynx_owner_users',base),{
    method:'POST',headers:{apikey:env.SUPABASE_SECRET_KEY,'Content-Type':'application/json'},
    body:JSON.stringify({p_actor:actor,p_owner:env.OWNER_USER_ID,p_search:search,p_offset:offset}),cache:'no-store'});
  if(!response.ok) throw new Error('Directory unavailable');
  const data=await response.json();
  if(!Array.isArray(data?.users)||data.users.length>50||!Number.isInteger(data.total)) throw new Error('Invalid directory response');
  // Never forward an Auth record, password hash, token or unlisted metadata.
  const keys=['userId','email','createdAt','confirmed','lastSignIn','lastSeen','onlineRecently',
    'firstIp','lastIp','firstCountry','lastCountry','sessionCount','access','expiresAt','planMonths'];
  const users=data.users.map(user=>Object.fromEntries(keys.filter(k=>Object.hasOwn(user,k)).map(k=>[k,user[k]])));
  return json({users,total:data.total,trialPolicyReady:TRIAL_POLICY_READY,serverTime:new Date().toISOString()});
}

async function prefetchBlock(userId,env,base,fetcher,blockId) {
  const [blocks,access]=await Promise.all([
    rows(base,env,'qynx_blocks','id,user_id,mode,access_source,trial_grant_id,question_count,status,collection_id',
      {id:`eq.${blockId}`,user_id:`eq.${userId}`,deleted_at:'is.null',limit:'1'},fetcher),
    accessFor(userId,env,base,fetcher)]);
  const block=blocks[0];
  if (block?.collection_id && block.collection_id !== 'step1-main') {
    return json({error:'PREFETCH_DISABLED'},403);
  }
  const decision=decideQuestionRead({userId,position:0,access,block:block && {
    userId:block.user_id,status:block.status,source:block.access_source,
    grantId:block.trial_grant_id,size:block.question_count}});
  if(!decision.allowed) return json({error:decision.code},decision.code==='NOT_FOUND'?404:403);
  const items=await rows(base,env,'qynx_block_items','position,question_id',
    {block_id:`eq.${blockId}`,order:'position.asc',limit:'40'},fetcher);
  const ids=items.map(i=>i.question_id);
  if(!ids.length || ids.some(id=>!UUID.test(id))) throw new Error('Invalid manifest');
  const filter=`in.(${ids.join(',')})`;
  const [records,notes,marks]=await Promise.all([
    rows(base,env,'qynx_catalog_questions','id,source_id,r2_object_key,published,collection_id',{id:filter,limit:'40'},fetcher),
    rows(base,env,'qynx_notes','question_id,body',{user_id:`eq.${userId}`,question_id:filter,limit:'40'},fetcher),
    rows(base,env,'qynx_bookmarks','question_id',{user_id:`eq.${userId}`,question_id:filter,limit:'40'},fetcher)]);
  const questions=[]; const unavailablePositions=[]; let next=0;
  async function load() {
    while(next<items.length) {
      const item=items[next++]; const record=records.find(q=>q.id===item.question_id);
      if(!record?.published || (record.collection_id && record.collection_id !== 'step1-main') || !/^private\/v[1-9][0-9]*\/questions\/[0-9a-f-]{36}\.json$/.test(record.r2_object_key)) continue;
      const object=await env.CONTENT.get(record.r2_object_key);
      if(!object || object.size>200000) continue;
      let q=await object.json();
      if(q.id!==item.question_id || !Array.isArray(q.choices)) continue;
      try { q=await enrichCase(q,env,base,fetcher); }
      catch { unavailablePositions.push(item.position); continue; }
      questions.push({id:q.id,sourceId:record.source_id,position:item.position,mode:block.mode,
        bookmarked:marks.some(m=>m.question_id===q.id),note:notes.find(n=>n.question_id===q.id)?.body ?? '',
        stemHtml:q.stemHtml,choices:q.choices.map(({id,html})=>({id,html})),
        questionType:q.questionType,questionFormatType:q.questionFormatType,attachedMediaIds:q.mediaRoleVersion===2?q.attachedMediaIds??[]:[],
        media:(q.media??[]).filter(({id})=>questionVisibleMediaIds(q).has(id)).map(({id,mime})=>({id,mime}))});
    }
  }
  await Promise.all(Array.from({length:4},()=>load()));
  return json({questions:questions.sort((a,b)=>a.position-b.position),unavailablePositions:unavailablePositions.sort((a,b)=>a-b),leaseSeconds:60,expiresAt:access.expiresAt??null});
}

async function handleCore(request, env, fetcher = fetch) {
  try {
    const url = new URL(request.url);
    if(url.pathname==='/auth/reset'&&!url.search){if(request.method!=='GET')return json({error:'METHOD_NOT_ALLOWED'},405);return passwordResetPage(env);}
    if (request.method === 'GET' && url.pathname === '/health') {
      return json({ status: 'ok', apiVersion: 17 });
    }
    if (request.method === 'GET' && url.pathname === '/auth/confirmed') {
      return new Response('<!doctype html><html lang="en"><meta charset="utf-8">' +
        '<meta name="viewport" content="width=device-width,initial-scale=1">' +
        '<title>QYNX account</title><body style="font:18px system-ui;' +
        'max-width:34rem;margin:12vh auto;padding:1.5rem;color:#172442">' +
        '<h1>Return to QYNX QBank</h1>' +
        '<p>Your confirmation link was processed. Open the QYNX app ' +
        'and sign in with your email and password.</p></body></html>', {
        headers: { ...SAFE_HEADERS, 'Content-Type': 'text/html; charset=utf-8',
          'Content-Security-Policy': "default-src 'none'; style-src 'unsafe-inline'; base-uri 'none'; frame-ancestors 'none'" },
      });
    }
    if (url.search) {
      const permitted = url.pathname === '/v1/admin/users' ? ['search', 'offset'] :
        url.pathname === '/v1/collections' ? ['id'] : [];
      const keys = [...url.searchParams.keys()];
      if (keys.some(key => !permitted.includes(key)) || new Set(keys).size !== keys.length) {
        return json({error: 'NOT_FOUND'}, 404);
      }
    }
    if (['/v1/auth/username/login','/v1/auth/username/register'].includes(url.pathname)) {
      if(request.method!=='POST')return json({error:'METHOD_NOT_ALLOWED'},405);
      const creating=url.pathname.endsWith('/register');
      const limited=await env.QYNX_ENTRY_RATE.limit({
        key:(creating?'register:':'login:')+(request.headers.get('CF-Connecting-IP')??'unknown'),
      });
      if(!limited.success)return json({error:'RATE_LIMITED'},429);
      const result=await usernameEntry(request,creating,env,configured(env),fetcher);
      return json(result,result.error?(result.error==='RATE_LIMITED'?429:400):200);
    }
    const item = /^\/v1\/blocks\/([0-9a-f-]{36})\/items\/([0-9]{1,2})$/i
      .exec(url.pathname);
    const answerItem = /^\/v1\/blocks\/([0-9a-f-]{36})\/items\/([0-9]{1,2})\/answer$/i
      .exec(url.pathname);
    const solutionItem = /^\/v1\/blocks\/([0-9a-f-]{36})\/items\/([0-9]{1,2})\/solution$/i
      .exec(url.pathname);
    const prefetchRoute = /^\/v1\/blocks\/([0-9a-f-]{36})\/prefetch$/i.exec(url.pathname);
    const blockRoute = /^\/v1\/blocks\/([0-9a-f-]{36})$/i
      .exec(url.pathname);
    const finishRoute = /^\/v1\/blocks\/([0-9a-f-]{36})\/finish$/i
      .exec(url.pathname);
    const positionRoute = /^\/v1\/blocks\/([0-9a-f-]{36})\/position$/i
      .exec(url.pathname);
    const deleteRoute = /^\/v1\/blocks\/([0-9a-f-]{36})\/delete$/i.exec(url.pathname);
    const mediaItem = /^\/v1\/blocks\/([0-9a-f-]{36})\/items\/([0-9]{1,2})\/media\/([0-9a-f-]{36})$/i
      .exec(url.pathname);
    const flagItem = /^\/v1\/blocks\/([0-9a-f-]{36})\/items\/([0-9]{1,2})\/(bookmark|note)$/
      .exec(url.pathname);
    const reviewRoute = /^\/v1\/review\/(marked|incorrect|unused|notes)$/
      .exec(url.pathname);
    const findRoute = /^\/v1\/find\/([1-9][0-9]{0,5})$/
      .exec(url.pathname);
    const adminLookup = /^\/v1\/admin\/order\/([A-HJ-NP-Z2-9]{12})$/
      .exec(url.pathname);
    const recoveryRoute=/^\/v1\/admin\/users\/([0-9a-f-]{36})\/recovery$/i.exec(url.pathname);
    const passkeyRoute = /^\/v1\/admin\/passkeys\/(status|remove|register\/(?:options|verify)|authenticate\/(?:options|verify))$/.exec(url.pathname);
    const known = ['/v1/me', '/v1/catalog', '/v1/collections', '/v1/progress', '/v1/blocks',
      '/v1/progress/reset', '/v1/link-code', '/v1/admin/users', '/v1/admin/access','/v1/profile','/v1/sessions','/v1/admin/backups','/v1/backups/pair','/v1/backups/collect','/v1/admin/trials','/v1/trial/redeem','/v1/recovery-key','/v1/auth/recover','/v1/username','/v1/flashcards'].includes(url.pathname);
    if (!passkeyRoute && !known && !item && !mediaItem && !adminLookup && !answerItem &&
        !solutionItem && !blockRoute && !finishRoute && !positionRoute && !deleteRoute && !flagItem &&
        !reviewRoute && !findRoute && !prefetchRoute && !recoveryRoute) {
      return json({ error: 'NOT_FOUND' }, 404);
    }
    if (request.method !== 'GET' &&
        !(request.method === 'POST' && (passkeyRoute || answerItem || finishRoute || positionRoute || deleteRoute || flagItem || recoveryRoute ||
          ['/v1/blocks', '/v1/link-code',
            '/v1/progress/reset', '/v1/admin/access','/v1/profile','/v1/sessions','/v1/admin/backups','/v1/backups/pair','/v1/backups/collect','/v1/admin/trials','/v1/trial/redeem','/v1/recovery-key','/v1/auth/recover','/v1/username','/v1/flashcards'].includes(url.pathname)))) {
      return json({ error: 'METHOD_NOT_ALLOWED' }, 405);
    }
    if (request.method === 'GET' && ['/v1/link-code',
      '/v1/progress/reset', '/v1/admin/access','/v1/trial/redeem','/v1/auth/recover'].includes(url.pathname)) {
      return json({ error: 'METHOD_NOT_ALLOWED' }, 405);
    }
    if (request.method === 'GET' && (answerItem || finishRoute || positionRoute || deleteRoute || flagItem || recoveryRoute)) {
      return json({ error: 'METHOD_NOT_ALLOWED' }, 405);
    }
    if (request.method === 'POST' &&
        (prefetchRoute || url.pathname === '/v1/admin/users' || blockRoute || solutionItem || item || mediaItem || reviewRoute ||
          findRoute)) {
      return json({ error: 'METHOD_NOT_ALLOWED' }, 405);
    }
    const base = configured(env);
    if(['/v1/backups/pair','/v1/backups/collect'].includes(url.pathname)) {
      if(request.method!=='POST')return json({error:'METHOD_NOT_ALLOWED'},405);
      const limited=await env.QYNX_RATE.limit({key:'backup-helper:'+request.headers.get('CF-Connecting-IP')});
      if(!limited.success)return json({error:'RATE_LIMITED'},429);
      const result=await computerBackup(request,url.pathname,env,base,fetcher);
      return json(result,result.error?(result.error==='UNAUTHORIZED'?401:result.error==='BACKUP_RATE_LIMITED'?429:400):200);
    }
    if(url.pathname==='/v1/auth/recover') {
      const limited=await env.QYNX_RATE.limit({key:'recovery:'+request.headers.get('CF-Connecting-IP')});
      if(!limited.success)return json({error:'RATE_LIMITED'},429);
      const result=await recoverPassword(request,env,base,fetcher);
      return json(result,result.error?400:200);
    }
    const userId = await authenticatedUser(request, env, base, fetcher);
    if (!userId) return json({ error: 'UNAUTHORIZED' }, 401);
    const limit = await env.QYNX_RATE.limit({ key: userId });
    if (!limit.success) return json({ error: 'RATE_LIMITED' }, 429);
    if(url.pathname==='/v1/username'||url.pathname==='/v1/flashcards'){
      const handler=url.pathname.endsWith('/username')?usernameProfile:flashcards;
      const result=await handler(request,userId,env,base,fetcher);
      return json(result,result.error?400:200);
    }
    if(passkeyRoute) {
      if(!await ownerAuthorized(request,userId,env,base,fetcher))return json({error:'FORBIDDEN'},403);
      const response=await ownerPasskeys(request,passkeyRoute[1],userId,env,base,fetcher);
      return json(response.body,response.status);
    }
    if(url.pathname==='/v1/recovery-key') {
      const result=await recoveryKey(request,userId,env,base,fetcher);return json(result,result.error?400:200);
    }
    if(url.pathname==='/v1/trial/redeem') {
      const result=await redeemTrial(request,userId,env,base,fetcher);return json(result,result.error?400:200);
    }
    if(url.pathname==='/v1/profile') return json(await accountProfile(request,userId,env,base,fetcher));
    if(url.pathname==='/v1/sessions') {
      const result=await accountSessions(request,userId,env,base,fetcher);
      return json(result,result.error?(result.error==='NOT_FOUND'?404:400):200);
    }
    if (deleteRoute || url.pathname === '/v1/progress/reset') {
      return await manageStudy(request, userId, env, base, fetcher, deleteRoute?.[1]);
    }
    if (adminLookup || recoveryRoute || url.pathname==='/v1/admin/trials' || url.pathname === '/v1/admin/backups' || url.pathname === '/v1/admin/access' || url.pathname === '/v1/admin/users') {
      if (!await ownerAuthorized(request, userId, env, base, fetcher)) {
        return json({ error: 'FORBIDDEN' }, 403);
      }
      if(url.pathname==='/v1/admin/trials') {
        const result=await trialInvitation(request,userId,env,base,fetcher);return json(result,result.error?400:200);
      }
      if(url.pathname==='/v1/admin/backups') {
        const result=await generalBackup(request,userId,env,base,fetcher);
        return json(result,result.error?(result.error==='MFA_REVERIFY_REQUIRED'?403:result.error==='BACKUP_RATE_LIMITED'?429:400):200);
      }
      if (url.pathname === '/v1/admin/users') return await ownerUsers(url,userId,env,base,fetcher);
      if(recoveryRoute) {
        if(!UUID.test(recoveryRoute[1])) return json({error:'INVALID_REQUEST'},400);
        const result=await ownerRecovery(request,userId,recoveryRoute[1],env,base,fetcher);
        return json(result,result.error?(result.error==='FORBIDDEN'?403:400):200);
      }
      if (adminLookup) {
        const account = await lookupCode(adminLookup[1], env, base, fetcher);
        return account
          ? json({ userId: account.user_id, createdAt: account.created_at,
            codeExpiresAt: account.order_code_expires_at })
          : json({ error: 'ACCOUNT_NOT_FOUND' }, 404);
      }
      return await changeAccess(request, userId, env, base, fetcher);
    }
    if (request.method === 'POST' && url.pathname === '/v1/link-code') {
      return await linkCode(userId, env, base, fetcher);
    }
    if (answerItem) {
      const result=await answer(request, userId, env, base, fetcher,answerItem[1], answerItem[2]);
      if(result.ok) await checkpointAfterAnswer(userId,'answer',env,base,fetcher);
      return result;
    }
    if (flagItem) {
      return await updateStudyFlag(request, userId, env, base, fetcher,
        flagItem[1], flagItem[2], flagItem[3]);
    }
    if (reviewRoute) {
      return await review(userId, reviewRoute[1], env, base, fetcher);
    }
    if (findRoute) {
      return await findQuestion(userId, findRoute[1], env, base, fetcher);
    }
    if (finishRoute) {
      const result=await finishBlock(userId, env, base, fetcher, finishRoute[1]);
      if(result.ok) await checkpointAfterAnswer(userId,'finish',env,base,fetcher);
      return result;
    }
    if (positionRoute) {
      return await savePosition(request, userId, env, base, fetcher,
        positionRoute[1]);
    }
    if (prefetchRoute) return await prefetchBlock(userId,env,base,fetcher,prefetchRoute[1]);
    if (url.pathname === '/v1/collections') {
      if (request.method !== 'GET') return json({error: 'METHOD_NOT_ALLOWED'}, 405);
      return await personalCatalog(userId, url.searchParams.get('id'), env, base, fetcher);
    }
    if (request.method === 'POST') {
      return await createBlock(request, userId, env, base, fetcher);
    }
    if (url.pathname === '/v1/blocks') {
      return await blockSummary(userId, env, base, fetcher);
    }
    if (blockRoute) {
      return await blockSummary(userId, env, base, fetcher, blockRoute[1]);
    }
    if (solutionItem) {
      return await solution(userId, env, base, fetcher,
        solutionItem[1], solutionItem[2]);
    }
    if (mediaItem) {
      // A media range is request metadata; it is never accepted from JSON.
      return await media(userId, env, base, fetcher,
        mediaItem[1], mediaItem[2], mediaItem[3],
        request.headers.get('Range'), request.headers.has('Origin') || request.headers.get('X-Qynx-Native-Media') === '1');
    }
    if (item) return await question(userId, env, base, fetcher,
      item[1], item[2]);
    if (url.pathname === '/v1/me') return await me(userId, env, base, fetcher, request);
    if (url.pathname === '/v1/catalog') return await catalog(userId, env, base, fetcher);
    if (url.pathname === '/v1/progress') return await progress(userId, env, base, fetcher);
    return json({ error: 'METHOD_NOT_ALLOWED' }, 405);
  } catch (error) {
    if(['INVALID_REQUEST','INVALID_BACKUP','INVALID_PASSPHRASE','BACKUP_TOO_LARGE'].includes(error.message)) return json({error:error.message},400);
    if(error instanceof CaseContextError) return json({error:'CASE_CONTEXT_UNAVAILABLE'},422);
    // Never reflect an upstream response, token, object key, or secret.
    return json({ error: 'SERVICE_UNAVAILABLE' }, 503);
  }
}

// Explicit web origin; native clients carry no Origin header.
const QYNX_WEB_ORIGINS = new Set(['https://qynx-iphone-preview.isa007.chatgpt.site', 'https://qynx-pwa-web.voidrunner-812.workers.dev']);
export async function handle(request, env, fetcher = fetch) {
  const origin = request.headers.get('Origin');
  if (origin && !QYNX_WEB_ORIGINS.has(origin)) return json({error:'ORIGIN_NOT_ALLOWED'},403);
  if (request.method === 'OPTIONS') {
    if (!origin) return json({error:'ORIGIN_REQUIRED'},403);
    const requested = request.headers.get('Access-Control-Request-Method');
    if (!['GET','POST'].includes(requested)) return json({error:'METHOD_NOT_ALLOWED'},405);
    const allowed = new Set(['authorization','content-type','x-qynx-platform','range','accept']);
    if ((request.headers.get('Access-Control-Request-Headers')??'').split(',').some(h=>h.trim()&&!allowed.has(h.trim().toLowerCase()))) return json({error:'HEADER_NOT_ALLOWED'},403);
    return new Response(null,{status:204,headers:{'Access-Control-Allow-Origin':origin,'Access-Control-Allow-Methods':'GET, POST, OPTIONS','Access-Control-Allow-Headers':'Authorization, Content-Type, X-Qynx-Platform, Range, Accept','Access-Control-Max-Age':'600','Vary':'Origin','Cache-Control':'no-store'}});
  }
  const response = await handleCore(request,env,fetcher);
  if (!origin) return response;
  const headers = new Headers(response.headers);
  headers.set('Access-Control-Allow-Origin',origin);
  headers.set('Access-Control-Expose-Headers','Content-Range, Accept-Ranges');
  headers.set('Vary','Origin');
  headers.set('Cache-Control','no-store');
  return new Response(response.body,{status:response.status,headers});
}

export default { fetch: (request, env) => handle(request, env) };



