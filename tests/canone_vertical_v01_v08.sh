#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
for key in DATABASE_URL SUPABASE_DB_URL SUPABASE_DB_PASSWORD SUPABASE_SERVICE_ROLE_KEY CANONE_PG_DSN CANONE_SUPABASE_URL; do
 [[ -z "${!key:-}" ]] || { echo REFUSE_VERTICAL_REMOTE_ENV; exit 2; }
done
python3 tools/f4_original_question_bank.py
node --test tests/f1_ns01_srs_gateway.test.mjs tests/p0_original_learning_pilot.test.mjs
echo PASS_CANONE_V01_V08_OFFLINE_PILOT production=NO_GO
