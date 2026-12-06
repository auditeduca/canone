#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
for key in DATABASE_URL SUPABASE_DB_URL SUPABASE_DB_PASSWORD SUPABASE_SERVICE_ROLE_KEY CANONE_PG_DSN CANONE_SUPABASE_URL; do
 [[ -z "${!key:-}" ]] || { echo REFUSE_VERTICAL_REMOTE_ENV; exit 2; }
done
node --test tests/p0_module_entitlements_pilot.test.mjs
python3 - <<'PY'
import csv,json
from pathlib import Path
p=Path('planning/s23/S23_MODULOS_26.csv')
lines=p.read_text(encoding='utf-8-sig').splitlines()
# Source may be a spreadsheet export with a two-line parsed-text wrapper.
lines=[s for s in lines if not s.startswith('<PARSED TEXT') and not s.startswith('TAB NAME:')]
if lines and 'ID canônico' not in lines[0]: raise SystemExit('MODULE_SOURCE_HEADER')
rows=list(csv.DictReader(lines))
r=json.loads(Path('planning/s23/V10_MODULE_ENGINE_CONTRACTS_V1.json').read_text())
assert len(rows)==26 and len(r['modules'])==26
assert [x['ID canônico'] for x in rows]==[x['id'] for x in r['modules']]
assert sum(x['state']=='PILOT_ADAPTER' for x in r['modules'])==7
assert r['production']=='NO_GO'
print('PASS_V10_CANONICAL_MODULE_CONTRACTS 26/26 adapters=7 hold=19')
PY
code=0
python3 source-s22/backend/db/shared-host/s22-contracts/s22_release_gate.py --strict || code=$?
[[ "$code" == 41 ]]
echo PASS_CANONE_V09_V12_OFFLINE_PILOT production=NO_GO managed_supabase=HOLD
