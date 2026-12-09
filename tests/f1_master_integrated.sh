#!/usr/bin/env bash
# Cânone F1 master: explicit independent lanes; no remote DB or deployment.
set -euo pipefail
for key in DATABASE_URL SUPABASE_DB_URL SUPABASE_DB_PASSWORD SUPABASE_SERVICE_ROLE_KEY CANONE_PG_DSN CANONE_SUPABASE_URL; do
 [[ -z "${!key:-}" ]] || { echo REFUSE_F1_MASTER_REMOTE_ENV; exit 2; }
done
scope="${1:-all}"
case "$scope" in offline|pg17|all) ;; *) echo REFUSE_F1_MASTER_UNKNOWN_SCOPE; exit 2;; esac
if [[ "$scope" != offline ]]; then
 [[ "${GITHUB_ACTIONS:-}" == true && "${CANONE_CI_PG17_ONLY:-}" == yes && "${CANONE_SYNTHETIC_TEST_ONLY:-}" == 1 && "${CANONE_CI_PG17_CONTAINER:-}" =~ ^[0-9a-f]{12,64}$ && "${CANONE_CI_PG17_PORT:-}" =~ ^[0-9]{4,5}$ ]] || { echo REFUSE_F1_MASTER_NON_EPHEMERAL; exit 2; }
fi
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
run_stage(){
 local name="$1" script="$2" marker="$3" code=0 started=$SECONDS
 bash "$script" >"$tmp/$name.log" 2>&1 || code=$?
 cat "$tmp/$name.log"
 if [[ "$code" == 0 ]] && [[ "$(grep -Fxc "$marker" "$tmp/$name.log" || true)" != 1 ]]; then code=1;fi
 printf '%s\t%s\t%s\n' "$name" "$code" "$((SECONDS-started))" >>"$tmp/status"
 return "$code"
}
failed=0
if [[ "$scope" == offline || "$scope" == all ]]; then
 run_stage CD tests/f1_cd_integrated.sh "PASS_F1_CD_INTEGRATED_OFFLINE_COMMAND linked=182 formal_gate=HOLD" || failed=1
 run_stage FG tests/f1_fg_integrated.sh "PASS_F1_FG_OFFLINE_COMMAND synthetic_only=1 real_rights=HOLD production=NO_GO" || failed=1
fi
if [[ "$scope" == pg17 || "$scope" == all ]]; then
 run_stage AB tests/pg17_f1_ab_integrated.sh PASS_F1_AB_INTEGRATED_COMMAND || failed=1
fi
python3 - "$tmp/status" "$scope" "$tmp" <<'PY'
import hashlib,json,os,sys
from pathlib import Path
rows=[]
expected={"offline":{"CD","FG"},"pg17":{"AB"},"all":{"CD","FG","AB"}}[sys.argv[2]]
for line in Path(sys.argv[1]).read_text().splitlines():
    name,code,duration=line.split("\t")
    if name not in expected or any(r["lane"]==name for r in rows):
        raise SystemExit("FAIL_F1_MASTER_UNEXPECTED_OR_DUPLICATE_LANE")
    digest=hashlib.sha256((Path(sys.argv[3]) / (name+".log")).read_bytes()).hexdigest()
    rows.append({"log_sha256":digest,"lane":name,"exit_code":int(code),"duration_seconds":int(duration),"status":"PASS" if code=="0" else "FAIL"})
complete={r["lane"] for r in rows}==expected
report={"schema_version":2,"complete":complete,"scope":sys.argv[2],"commit":os.environ.get("GITHUB_SHA"),"run_id":os.environ.get("GITHUB_RUN_ID"),"lanes":rows,"technical_status":"PASS" if complete and all(r["exit_code"]==0 for r in rows) else "FAIL","independent_review":"HOLD","real_content_rights":"HOLD","production":"NO_GO","formal_homologation":"NOT_ASSERTED"}
print("F1_MASTER_REPORT "+json.dumps(report,sort_keys=True))
if report["technical_status"]!="PASS":
    sys.exit(1)
PY
[[ "$failed" == 0 ]] || exit 1
echo "PASS_F1_MASTER_COMMAND scope=$scope formal_gate=HOLD production=NO_GO"
