#!/usr/bin/env bash
# Execute phase-specific regression lanes, never deploy or access remote databases.
set -euo pipefail
cd "$(dirname "$0")/.."
for key in DATABASE_URL SUPABASE_DB_URL SUPABASE_DB_PASSWORD SUPABASE_SERVICE_ROLE_KEY CANONE_PG_DSN CANONE_SUPABASE_URL; do
 [[ -z "${!key:-}" ]] || { echo REFUSE_ALL_PHASES_REMOTE_ENV; exit 2; }
done
scope="${1:-offline}"
case "$scope" in offline|pg17|all) ;; *) echo REFUSE_UNKNOWN_SCOPE; exit 2;; esac
if [[ "$scope" != offline ]]; then
 [[ "${GITHUB_ACTIONS:-}" == true && "${CANONE_CI_PG17_ONLY:-}" == yes && "${CANONE_SYNTHETIC_TEST_ONLY:-}" == 1 && "${CANONE_CI_PG17_CONTAINER:-}" =~ ^[0-9a-f]{12,64}$ && "${CANONE_CI_PG17_PORT:-}" =~ ^[0-9]{4,5}$ ]] || { echo REFUSE_NON_EPHEMERAL; exit 2; }
fi
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
failed=0
run(){
 local phase="$1" start=$SECONDS code=0; shift
 "$@" || code=$?
 printf '%s\t%s\t%s\n' "$phase" "$code" "$((SECONDS-start))" >>"$tmp/results"
 if [[ "$code" != 0 ]]; then failed=1; fi
}
f4(){
 set -e
 python3 tools/f4_original_question_bank.py || return 1
 python3 -m unittest discover -s tests -p 'test_f4_original_question_bank.py' -v || return 1
 for task in remaining_objectives_gate norm_revision_gate objective_pilot_gate atomization_gate eqt_modalities official_source_curriculum; do
  if [[ "$task" == official_source_curriculum ]]; then python3 "tools/f4_$task.py" --check || return 1; else python3 "tools/f4_$task.py" || return 1; fi
  python3 -m unittest discover -s tests -p "test_f4_$task.py" -v || return 1
 done
}
f3(){
 node --test tests/ns04_student_frontend.test.mjs || return 1
 node --experimental-strip-types --test tests/f3_react_gateway_contract.test.mjs || return 1
 python3 tools/verify_f3_reconciliation.py || return 1
 python3 -m unittest discover -s tests -p 'test_f3_reconciliation.py' -v
}
f5(){
 python3 tools/check_canone_alpha9.py --root . --check || return 1
 node --test tests/alpha9-gateway.test.mjs
}
f6(){
 python3 tools/f3_rec07_editorial_rights_gate.py --check || return 1
 python3 -m unittest discover -s tests -p 'test_f3_rec07_rights_gate.py' -v
}
f7(){
 python3 - <<'PY'
from pathlib import Path
import json
m=json.loads(Path("inventories/source/CANONE_S22_SOURCE_IMPORT_MANIFEST.json").read_text())
assert m["release_gate"]=="NO_GO"
v=Path("VERSION").read_text().strip()
assert v.startswith("0.") and v in Path("CHANGELOG.md").read_text()
assert Path("docs/VERSIONAMENTO_MAIN.md").exists()
print("PASS_F7_VERSION_AND_NO_GO_POLICY")
PY
}
f8(){
 python3 tools/verify_supabase_stage_pilot.py --root . --check || return 1
 python3 -m unittest discover -s tests -p 'test_supabase_stage_pilot.py' -v || return 1
 local code=0
 python3 source-s22/backend/db/shared-host/s22-contracts/s22_release_gate.py --strict || code=$?
 [[ "$code" == 41 ]] || return 1
 echo PASS_F8_OFFLINE_READINESS_ONLY_REMOTE_HOLD
}
if [[ "$scope" == offline || "$scope" == all ]]; then
 run F1 bash tests/f1_master_integrated.sh offline
 run F2 node --test tests/f1_ns01_srs_gateway.test.mjs
 run F3 f3
 run F4 f4
 run F5 f5
 run F6 f6
 run F7 f7
 run F8 f8
 run V01_V08 bash tests/canone_vertical_v01_v08.sh
 run V09_V12 bash tests/canone_vertical_v09_v12.sh
fi
if [[ "$scope" == pg17 || "$scope" == all ]]; then
 run F1_PG17 bash tests/f1_master_integrated.sh pg17
 run F2_PG17 node --test tests/f2_pg17_transport.test.mjs
 run V03_PG17 bash tests/p0_original_import_pg17.sh
 run I03_PG17 bash tests/i03_original_attempt_pg17.sh
fi
python3 - "$tmp/results" "$scope" <<'PY'
import json,sys,os
from pathlib import Path
rows=[{"phase":p,"exit_code":int(c),"duration_seconds":int(s),"status":"PASS" if c=="0" else "FAIL"} for p,c,s in (line.split("\t") for line in Path(sys.argv[1]).read_text().splitlines())]
print("CANONE_ALL_PHASES_REPORT "+json.dumps({"scope":sys.argv[2],"commit":os.getenv("GITHUB_SHA"),"run_id":os.getenv("GITHUB_RUN_ID"),"checks":rows,"production":"NO_GO","managed_supabase":"HOLD","formal_homologation":"NOT_ASSERTED"},sort_keys=True))
PY
[[ "$failed" == 0 ]] || exit 1
echo "PASS_CANONE_ALL_PHASES scope=$scope production=NO_GO"
