"""Run allocation regressions and simultaneous creates in CI's disposable DB."""
import json
import os
import subprocess
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
URL = os.environ['QYNX_TEST_DATABASE_URL']
if not URL.startswith('postgresql://postgres:qynx-ci-only@localhost:'):
    raise SystemExit('Refusing a non-local test database')

def query(sql):
    result = subprocess.run(['psql', URL, '-X', '-At', '-v', 'ON_ERROR_STOP=1', '-c', sql],
                            capture_output=True, text=True, check=True)
    return result.stdout.strip()

# The fixtures contain only synthetic identities. Commit them for multi-session testing.
fixture = ROOT/'supabase/tests/question_pool_075.sql'
text = fixture.read_text().replace('rollback;', 'commit;')
subprocess.run(['psql', URL, '-X', '-v', 'ON_ERROR_STOP=1'], input=text, text=True,
               cwd=fixture.parent, check=True)
owner = '11111111-1111-4111-8111-111111111111'
def allocate(index):
    return json.loads(query(f"set role service_role; select public.qynx_create_filtered_block("
        f"'{owner}','exam',6,'concurrent-pool-{index:04d}','{owner}',null,null);").splitlines()[-1])
with ThreadPoolExecutor(max_workers=2) as threads:
    results = list(threads.map(allocate, [1, 2]))
assert all(result.get('id') for result in results), results
assert len({r['id'] for r in results}) == 2
assert query(f"select count(*)=12 and count(distinct i.question_id)=12 "
    f"from public.qynx_block_items i join public.qynx_blocks b on b.id=i.block_id "
    f"where b.user_id='{owner}' and b.deleted_at is null;") == 't'
assert query(f"select public.qynx_available_catalog('{owner}')->>'available';") == '0'
print('Concurrent creates: 12 unique QIDs, no overlap, exhausted pool=0')

subprocess.run(['psql', URL, '-X', '-v', 'ON_ERROR_STOP=1', '-f', str(ROOT/'supabase/tests/profile_recovery_076.sql')], check=True)
