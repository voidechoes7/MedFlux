"""Invitation and recovery isolation/concurrency using synthetic local CI identities."""
from pathlib import Path
from concurrent.futures import ThreadPoolExecutor
import os
import psycopg
ROOT=Path(__file__).resolve().parents[1];URL=os.environ['QYNX_TEST_DATABASE_URL']
if not URL.startswith('postgresql://postgres:qynx-ci-only@localhost:'):raise SystemExit('Refusing a non-local test database')
owner='11111111-1111-4111-8111-111111111111';u='44444444-4444-4444-8444-444444444444';other='55555555-5555-4555-8555-555555555555';sess='66666666-6666-4666-8666-666666666666'
lease='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa';lease2='bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb'
with psycopg.connect(URL,autocommit=True) as c:
 c.execute('alter table auth.users add column email text;create table auth.mfa_factors(user_id uuid,status text);')
 c.execute((ROOT/'supabase/migrations/20261026143056_private_trial_invitations_and_recovery_079.sql').read_text())
 c.execute('insert into auth.users(id,email) values(%s,%s),(%s,%s)',(u,'student@example.invalid',other,'other@example.invalid'))
 c.execute('insert into auth.sessions(id,user_id) values(%s,%s)',(sess,u))
 c.execute('set role service_role')
 def call(name,*args):
  return c.execute('select public.'+name+'('+','.join(['%s']*len(args))+')',args).fetchone()[0]
 call('qynx_register_visit',u,owner,None,None)
 assert not c.execute('select exists(select 1 from public.qynx_trial_grants where user_id=%s)',(u,)).fetchone()[0]
 assert call('qynx_trial_invitation',u,owner,'issue',u,'a'*64)['error']=='FORBIDDEN'
 rows=call('qynx_trial_invitation',owner,owner,'list')['requests'];assert any(r['userId']==u for r in rows)
 assert call('qynx_trial_invitation',owner,owner,'issue',u,'a'*64)['ok']
 assert call('qynx_redeem_trial',other,'a'*64)['error']=='INVALID_TRIAL_CODE'
 assert call('qynx_trial_invitation',owner,owner,'issue',u,'b'*64)['ok']
 assert call('qynx_redeem_trial',u,'a'*64)['error']=='INVALID_TRIAL_CODE'
 def redeem(_):
  with psycopg.connect(URL) as conn:
   conn.execute('set role service_role');return conn.execute('select public.qynx_redeem_trial(%s,%s)',(u,'b'*64)).fetchone()[0]
 with ThreadPoolExecutor(max_workers=2) as pool:results=list(pool.map(redeem,range(2)))
 assert sum(r.get('ok') is True for r in results)==1,results
 assert c.execute("select expires_at-starts_at=interval '3 days' from public.qynx_trial_grants where user_id=%s",(u,)).fetchone()[0]
 c.execute("update public.qynx_trial_grants set starts_at=now()-interval '4 days',expires_at=now()-interval '1 day' where user_id=%s",(u,))
 call('qynx_register_visit',u,owner,None,None)
 assert call('qynx_trial_invitation',owner,owner,'issue',u,'c'*64)['error']=='TRIAL_UNAVAILABLE'
 assert call('qynx_recovery_key',owner,owner,'issue','d'*64)['error']=='RECOVERY_UNAVAILABLE'
 assert call('qynx_recovery_key',u,owner,'status')['ready'] is False
 assert call('qynx_recovery_key',u,owner,'issue','d'*64)['ok']
 assert call('qynx_recovery_key',u,owner,'ack','e'*64)['error']=='INVALID_RECOVERY_KEY'
 assert call('qynx_recovery_key',u,owner,'ack','d'*64)['ok']
 assert call('qynx_recovery_key',u,owner,'status')['ready'] is True
 assert call('qynx_session_active',u,sess)
 assert call('qynx_claim_recovery','other@example.invalid','d'*64,owner,lease)['error']=='INVALID_RECOVERY_KEY'
 def claim(l):
  with psycopg.connect(URL) as conn:
   conn.execute('set role service_role');return conn.execute('select public.qynx_claim_recovery(%s,%s,%s,%s)',('student@example.invalid','d'*64,owner,l)).fetchone()[0],l
 with ThreadPoolExecutor(max_workers=2) as pool:results=list(pool.map(claim,[lease,lease2]))
 winners=[l for r,l in results if r.get('userId')==u];assert len(winners)==1,results
 assert not call('qynx_session_active',u,sess)
 assert call('qynx_recovery_key',u,owner,'finish','e'*64,'cccccccc-cccc-4ccc-8ccc-cccccccccccc')['error']=='INVALID_RECOVERY_KEY'
 assert call('qynx_recovery_key',u,owner,'finish','e'*64,winners[0])['ok']
 assert not call('qynx_session_active',u,sess)
 assert call('qynx_claim_recovery','student@example.invalid','d'*64,owner,lease)['error']=='INVALID_RECOVERY_KEY'
 assert call('qynx_recovery_key',u,owner,'ack','e'*64)['ok']
 fresh='77777777-7777-4777-8777-777777777776';c.execute('reset role');c.execute('insert into auth.sessions(id,user_id) values(%s,%s)',(fresh,u));c.execute('set role service_role')
 assert call('qynx_session_active',u,fresh)
 for role in ['anon','authenticated']:
  for table in ['qynx_trial_requests','qynx_recovery_keys']:
   assert not c.execute('select has_table_privilege(%s,%s,%s)',(role,'public.'+table,'select')).fetchone()[0]
  for routine in ['qynx_redeem_trial(uuid,text)','qynx_trial_invitation(uuid,uuid,text,uuid,text)','qynx_recovery_key(uuid,uuid,text,text,uuid)','qynx_claim_recovery(text,text,uuid,uuid)']:
   assert not c.execute('select has_function_privilege(%s,%s,%s)',(role,'public.'+routine,'execute')).fetchone()[0]
 c.execute('reset role');c.execute("insert into auth.mfa_factors values(%s,'verified')",(u,));c.execute('set role service_role')
 assert call('qynx_claim_recovery','student@example.invalid','e'*64,owner,lease)['error']=='INVALID_RECOVERY_KEY'
print('079 SQL: registration without trial, account binding, one-use concurrency, reissue, exact 72h, no restart, owner/MFA recovery isolation, lease concurrency, old-key invalidation, session revocation and ACLs passed')
