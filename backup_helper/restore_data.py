"""Developer-only restore into a NEW EMPTY compatible project with trusted schema already installed.

Decrypt the OpenPGP archive offline first. This tool never executes SQL stored in
an archive, never connects using app tokens, and never overwrites an existing user.
"""
import argparse
import json
import os
from pathlib import Path
import re

def restore_data(connection,archive):
    from psycopg import sql
    if archive.get('format')!='qynx-general-recovery' or archive.get('version')!=1:raise ValueError('Unsupported recovery archive')
    tables=archive.get('tables');auth=archive.get('auth')
    if not isinstance(tables,dict) or not isinstance(auth,dict):raise ValueError('Invalid recovery archive')
    if any(not re.fullmatch(r'qynx_[a-z0-9_]+',name) or name=='qynx_backup_config' for name in tables):raise ValueError('Unexpected application table')
    with connection.transaction():
        with connection.cursor() as cur:
            if cur.execute('select count(*) from auth.users').fetchone()[0]:raise ValueError('Target Auth must be empty')
            for name in tables:
                if cur.execute(sql.SQL('select exists(select 1 from public.{})').format(sql.Identifier(name))).fetchone()[0]:raise ValueError('Target application tables must be empty')
            # Only a DB administrator can do this, on an isolated reviewed target.
            cur.execute("set local session_replication_role='replica'")
            def insert(schema,name,rows):
                if not isinstance(rows,list):raise ValueError('Invalid rows')
                if not rows:return
                attributes=cur.execute('select attname,attgenerated from pg_attribute where attrelid=%s::regclass and attnum>0 and not attisdropped order by attnum',(schema+'.'+name,)).fetchall()
                available={r[0] for r in attributes};keys=set().union(*(set(row) for row in rows))
                if not keys<=available:raise ValueError('Archive and target schema versions differ')
                columns=[r[0] for r in attributes if r[0] in keys and not r[1]]
                target=sql.Identifier(schema,name)
                statement=sql.SQL('insert into {} ({}) overriding system value select {} from jsonb_populate_recordset(null::{},%s::jsonb) src').format(target,sql.SQL(',').join(map(sql.Identifier,columns)),sql.SQL(',').join(sql.Identifier('src',c) for c in columns),target)
                cur.execute(statement,(json.dumps(rows),))
            users=[]
            for row in auth.get('users',[]):
                item=dict(row)
                for field in ['confirmation_token','recovery_token','email_change_token_new','email_change_token_current','phone_change_token','reauthentication_token']:
                    if field in item:item[field]=''
                users.append(item)
            insert('auth','users',users);insert('auth','identities',auth.get('identities',[]))
            for name,rows in tables.items():insert('public',name,rows)
            for name in tables:
                columns=cur.execute('select attname from pg_attribute where attrelid=%s::regclass and attnum>0 and not attisdropped',('public.'+name,)).fetchall()
                for (column,) in columns:
                    sequence=cur.execute('select pg_get_serial_sequence(%s,%s)',('public.'+name,column)).fetchone()[0]
                    if sequence:
                        value=cur.execute(sql.SQL('select max({}) from public.{}').format(sql.Identifier(column),sql.Identifier(name))).fetchone()[0]
                        if value is not None:cur.execute('select setval(%s,%s,true)',(sequence,value))
            cur.execute("set local session_replication_role='origin'")
            for name,rows in tables.items():
                count=cur.execute(sql.SQL('select count(*) from public.{}').format(sql.Identifier(name))).fetchone()[0]
                if count!=len(rows):raise ValueError('Restored counts differ; the transaction was rolled back')
    return {'tables':len(tables),'accounts':len(users),'signInAgain':True,'reenrollOwnerMfa':True}

def main():
    import psycopg
    parser=argparse.ArgumentParser(description=__doc__);parser.add_argument('decrypted_json',type=Path);parser.add_argument('--new-empty-project',action='store_true',required=True);args=parser.parse_args()
    url=os.environ.get('QYNX_RESTORE_DATABASE_URL')
    if not url:raise SystemExit('Set QYNX_RESTORE_DATABASE_URL to the isolated NEW project, never production.')
    data=json.loads(args.decrypted_json.read_text())
    with psycopg.connect(url,autocommit=True) as conn:print(json.dumps(restore_data(conn,data)))

if __name__=='__main__':main()
