#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
for key in DATABASE_URL SUPABASE_DB_URL SUPABASE_DB_PASSWORD SUPABASE_SERVICE_ROLE_KEY CANONE_PG_DSN CANONE_SUPABASE_URL; do
 [[ -z "${!key:-}" ]] || { echo REFUSE_VERTICAL_REMOTE_ENV; exit 2; }
done
node --test tests/p0_module_entitlements_pilot.test.mjs tests/p0_accounting_engine.test.mjs tests/p0_adaptive_practice.test.mjs tests/p0_content_experiences.test.mjs tests/p0_module_http_pilot.test.mjs tests/i04_i05_expanded_http.test.mjs
python3 - <<'PY'
import csv,json
from pathlib import Path
p=Path('planning/s23/S23_MODULOS_26.csv')
# Parse canonical CSV independent of delimiter, leading metadata or header accents.
import unicodedata,io
def norm(s): return ''.join(c for c in unicodedata.normalize('NFKD',s.casefold()) if c.isalnum() and not unicodedata.combining(c))
raw=p.read_text(encoding='utf-8-sig')
rows=None
for delim in (',',';','\t'):
    parsed=list(csv.reader(io.StringIO(raw),delimiter=delim))
    for i,row in enumerate(parsed):
        keys=[norm(x) for x in row]
        if 'idcanonico' not in keys: continue
        col=keys.index('idcanonico')
        candidate=[x[col].strip() for x in parsed[i+1:] if any(v.strip() for v in x) and len(x)>col]
        if len(candidate)==26:
            rows=candidate
            break
    if rows is not None: break
if rows is None: raise SystemExit('MODULE_SOURCE_HEADER_OR_CARDINALITY')
r=json.loads(Path('planning/s23/V10_MODULE_ENGINE_CONTRACTS_V1.json').read_text())
assert len(rows)==26 and len(r['modules'])==26
assert rows==[x['id'] for x in r['modules']]
assert sum(x['state']=='PILOT_ADAPTER' for x in r['modules'])==26
assert r['production']=='NO_GO'
print('PASS_V10_CANONICAL_MODULE_CONTRACTS 26/26 adapters=26 hold=0')
PY
code=0
python3 source-s22/backend/db/shared-host/s22-contracts/s22_release_gate.py --strict || code=$?
[[ "$code" == 41 ]]
echo PASS_CANONE_V09_V12_OFFLINE_PILOT production=NO_GO managed_supabase=HOLD
