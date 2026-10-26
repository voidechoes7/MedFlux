"""Native PostgreSQL + OpenPGP + restoration checks using disposable synthetic data only."""
import importlib.util
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile
import warnings
import pgpy
import psycopg
from psycopg import sql
from pgpy.constants import PubKeyAlgorithm,KeyFlags,HashAlgorithm,SymmetricKeyAlgorithm,CompressionAlgorithm
warnings.filterwarnings('ignore')
ROOT=Path(__file__).resolve().parents[1];URL=os.environ['QYNX_TEST_DATABASE_URL']
if not URL.startswith('postgresql://postgres:qynx-ci-only@localhost:'):raise SystemExit('Refusing a non-local test database')
fixture=ROOT/'supabase/tests/profile_recovery_076.sql'
subprocess.run(['psql',URL,'-X','-v','ON_ERROR_STOP=1'],input=fixture.read_text().replace('rollback;','commit;'),text=True,cwd=fixture.parent,check=True,stdout=subprocess.DEVNULL)
key=pgpy.PGPKey.new(PubKeyAlgorithm.RSAEncryptOrSign,2048)
key.add_uid(pgpy.PGPUID.new('Synthetic recovery test'),usage={KeyFlags.Sign,KeyFlags.Certify},hashes=[HashAlgorithm.SHA256],ciphers=[SymmetricKeyAlgorithm.AES256],compression=[CompressionAlgorithm.ZIP])
subkey=pgpy.PGPKey.new(PubKeyAlgorithm.RSAEncryptOrSign,2048);key.add_subkey(subkey,usage={KeyFlags.EncryptCommunications,KeyFlags.EncryptStorage})
migration=(ROOT/'supabase/schema/local_backups_077.sql').read_text()
migration=re.sub(r'\$recipient\$.*?\$recipient\$',lambda _: '$recipient$'+str(key.pubkey)+'$recipient$',migration,flags=re.S)
migration=re.sub(r"(\$recipient\$,')[A-F0-9]{40}('\);)",lambda m:m[1]+str(key.fingerprint)+m[2],migration)
owner='11111111-1111-4111-8111-111111111111';other='22222222-2222-4222-8222-222222222222'
with psycopg.connect(URL,autocommit=True) as conn:
 conn.execute('create schema extensions;create extension pgcrypto with schema extensions;create table auth.identities(id uuid primary key,user_id uuid);alter table auth.users add column encrypted_password text;')
 conn.execute("update auth.users set encrypted_password='SECRET_TEST_HASH';insert into auth.identities values('11111111-1111-4111-8111-111111111111','11111111-1111-4111-8111-111111111111');")
 conn.execute(migration);conn.execute('set role service_role')
 def control(actor,action,code=None):return conn.execute('select public.qynx_general_backup(%s,%s,%s,%s)',(actor,owner,action,code)).fetchone()[0]
 assert control(other,'status')['error']=='FORBIDDEN'
 assert conn.execute("select has_function_privilege('anon','public.qynx_general_backup(uuid,uuid,text,text)','execute')").fetchone()[0] is False
 assert conn.execute("select has_function_privilege('authenticated','public.qynx_backup_collect(text,text,text)','execute')").fetchone()[0] is False
 assert conn.execute("select has_function_privilege('service_role','public.qynx_build_encrypted_archive(text)','execute')").fetchone()[0] is False
 assert conn.execute("select has_table_privilege('service_role','public.qynx_backup_config','select')").fetchone()[0] is False
 exported=control(owner,'create');assert 'SECRET_TEST_HASH' not in json.dumps(exported)
 clear=json.loads(key.decrypt(pgpy.PGPMessage.from_blob(exported['ciphertext'])).message)
 assert clear['auth']['users'][0]['encrypted_password']=='SECRET_TEST_HASH';assert clear['tables']['qynx_profiles'];assert clear['schema']['functions']
 assert 'sessions' not in clear['auth'];assert 'mfa_factors' not in clear['auth'];assert 'qynx_backup_config' not in clear['tables']
 assert control(owner,'create')['error']=='BACKUP_RATE_LIMITED'
 assert control(owner,'pair','a'*64)['ok']
 def collect(code=None,token=None,new=None):return conn.execute('select public.qynx_backup_collect(%s,%s,%s)',(code,token,new)).fetchone()[0]
 assert collect(code='b'*64,new='c'*64)['error']=='UNAUTHORIZED'
 assert collect(code='a'*64,new='c'*64)['ok']
 assert collect(code='a'*64,new='d'*64)['error']=='UNAUTHORIZED'
 assert collect(token='b'*64)['error']=='UNAUTHORIZED'
 assert collect(token='c'*64)['format']=='qynx-general-encrypted'
 assert collect(token='c'*64)['error']=='BACKUP_RATE_LIMITED'
 assert control(owner,'revoke')['ok'];assert collect(token='c'*64)['error']=='UNAUTHORIZED'
 conn.execute('reset role')
 conn.execute('create database qynx_recovery_test')
 target_url=URL.rsplit('/',1)[0]+'/qynx_recovery_test'
 with psycopg.connect(target_url,autocommit=True) as target:
  target.execute('create schema auth;create table auth.users(id uuid primary key,deleted_at timestamptz,banned_until timestamptz,encrypted_password text);create table auth.identities(id uuid primary key,user_id uuid);')
  for table in clear['schema']['tables']:target.execute(table['createSql'])
  for foreign in [False,True]:
   for table in clear['schema']['tables']:
    for constraint in table['constraints']:
     if (constraint['type']=='f')==foreign:
      target.execute(sql.SQL('alter table public.{} add constraint {} ').format(sql.Identifier(table['name']),sql.Identifier(constraint['name']))+sql.SQL(constraint['definition']))
  spec=importlib.util.spec_from_file_location('restore',ROOT/'backup_helper/restore_data.py');restore=importlib.util.module_from_spec(spec);spec.loader.exec_module(restore)
  result=restore.restore_data(target,clear);assert result['accounts']==3
  assert target.execute('select count(*) from public.qynx_attempts').fetchone()[0]==len(clear['tables']['qynx_attempts'])
  assert target.execute('select encrypted_password from auth.users limit 1').fetchone()[0]=='SECRET_TEST_HASH'
  try:restore.restore_data(target,clear)
  except ValueError:pass
  else:raise AssertionError('Existing accounts must not be overwritten')
 print('Encrypted account + all-QYNX-table round trip, restore to an empty database, preserved UUIDs, no overwrite, owner boundaries, recipient pinning, one-time pairing and revocation passed.')
