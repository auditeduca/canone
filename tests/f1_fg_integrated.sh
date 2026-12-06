#!/usr/bin/env bash
# F/G: offline authorization and rights regressions; no production authorization.
set -euo pipefail
for key in DATABASE_URL SUPABASE_DB_URL SUPABASE_DB_PASSWORD SUPABASE_SERVICE_ROLE_KEY CANONE_PG_DSN CANONE_SUPABASE_URL; do
 [[ -z "${!key:-}" ]] || { echo REFUSE_F1_FG_REMOTE_ENV; exit 2; }
done
python3 tools/check_canone_alpha9.py --root . --check
python3 tools/f3_rec07_editorial_rights_gate.py --check
python3 -m unittest discover -s tests -p 'test_f3_rec07_rights_gate.py' -v
CANONE_SYNTHETIC_TEST_ONLY=1 node --test tests/alpha9-gateway.test.mjs tests/f1_ns01_srs_gateway.test.mjs tests/f3_question_delivery_gateway.test.mjs tests/f3_student_read_gateway.test.mjs tests/ns02_local_identity_http.test.mjs
echo PASS_F1_FG_OFFLINE_COMMAND synthetic_only=1 real_rights=HOLD production=NO_GO
