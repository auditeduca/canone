#!/usr/bin/env bash
# C/D integrated offline checks. Never contact or deploy a database.
set -euo pipefail
for key in DATABASE_URL SUPABASE_DB_URL SUPABASE_DB_PASSWORD SUPABASE_SERVICE_ROLE_KEY CANONE_PG_DSN CANONE_SUPABASE_URL; do
 [[ -z "${!key:-}" ]] || { echo REFUSE_F1_CD_REMOTE_ENV; exit 2; }
done
python3 tools/reconcile_s22_objects.py --root . --check
python3 -m unittest discover -s tests -p 'test_ns01_object_reconciliation.py' -v
python3 tools/ns01_closure_queue.py
python3 -m unittest discover -s tests -p 'test_ns01_closure_queue.py' -v
python3 -m unittest discover -s tests -p 'test_f1_accelerator.py' -v
python3 tools/f1_review_register.py
python3 tools/f1_successor_reconciliation.py
python3 tools/f1_remaining_contracts.py
python3 tools/f1_a17_review_handoff.py
python3 -m unittest discover -s tests -p 'test_f1_review_register.py' -v
python3 scripts/canone_f1_accelerator.py
report=$(mktemp)
trap 'rm -f "$report"' EXIT
set +e
python3 scripts/canone_f1_accelerator.py --strict >"$report"
code=$?
set -e
python3 - "$report" "$code" <<'PY'
import json,sys
from pathlib import Path
r=json.loads(Path(sys.argv[1]).read_text())
assert not r["errors"],r["errors"]
assert r["deployment"]=="NO_GO"
assert r["checks"]["inventory"]["linked"]==182
assert r["f1_gate"]=="HOLD" and int(sys.argv[2])==1
assert all(v.get("status") not in ("FAIL","HOLD") for v in r["checks"].values())
print("PASS_F1_CD_INTEGRATED_OFFLINE_COMMAND linked=182 formal_gate=HOLD")
PY
