#!/usr/bin/env bash
set -euo pipefail
[[ "${GITHUB_ACTIONS:-}" == true && "${CANONE_CI_PG17_ONLY:-}" == yes && "${CANONE_SYNTHETIC_TEST_ONLY:-}" == 1 && "${CANONE_CI_PG17_CONTAINER:-}" =~ ^[0-9a-f]{12,64}$ && "${CANONE_CI_PG17_PORT:-}" =~ ^[0-9]{4,5}$ ]] || exit 2
for key in DATABASE_URL SUPABASE_DB_URL SUPABASE_DB_PASSWORD SUPABASE_SERVICE_ROLE_KEY CANONE_PG_DSN CANONE_SUPABASE_URL; do
 [[ -z "${!key:-}" ]] || exit 2
done
# Dedicated disposable database cloned from tested baseline; never alter baseline domain data.
db=canone_i03_ci
pg(){ docker exec -i "$CANONE_CI_PG17_CONTAINER" psql -X -q -U postgres -d "$1" -v ON_ERROR_STOP=1; }
printf 'CREATE DATABASE canone_i03_ci TEMPLATE canone_alpha7_ci;\n' | pg postgres
cleanup(){ printf 'DROP DATABASE IF EXISTS canone_i03_ci WITH (FORCE);\nDROP ROLE IF EXISTS canone_intake_owner_ci;\n' | pg postgres; }
trap cleanup EXIT
# Existing importer guard is unchanged in source; narrowly adapt the database allowlist in the disposable stream.
{ sed "s/'canone_b_concurrency_ci')/'canone_b_concurrency_ci','canone_i03_ci')/" staging/supabase/runtime/014_corpus_intake_import_rehearsal.candidate.sql.txt; python3 tools/p0_original_import_sql.py --commit-ephemeral; } | pg "$db"
node --test tests/i03_original_attempt_pg17.test.mjs
echo PASS_I03_ORIGINAL_ATTEMPT_PG17_PERSISTENCE
