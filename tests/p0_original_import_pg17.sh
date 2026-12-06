#!/usr/bin/env bash
set -euo pipefail
test "$GITHUB_ACTIONS" = true
test "$CANONE_CI_PG17_ONLY" = yes
test "$CANONE_SYNTHETIC_TEST_ONLY" = 1
[[ "$CANONE_CI_PG17_CONTAINER" =~ ^[0-9a-f]{12,64}$ ]]
for key in DATABASE_URL SUPABASE_DB_URL SUPABASE_DB_PASSWORD SUPABASE_SERVICE_ROLE_KEY CANONE_PG_DSN CANONE_SUPABASE_URL; do
 [[ -z "${!key:-}" ]] || { echo REFUSE_VERTICAL_REMOTE_ENV; exit 2; }
done
{ cat staging/supabase/runtime/014_corpus_intake_import_rehearsal.candidate.sql.txt; python3 tools/p0_original_import_sql.py; } | docker exec -i "$CANONE_CI_PG17_CONTAINER" psql -X -q -U postgres -d canone_alpha7_ci -v ON_ERROR_STOP=1
[[ "$(docker exec "$CANONE_CI_PG17_CONTAINER" psql -X -qAt -U postgres -d canone_alpha7_ci -v ON_ERROR_STOP=1 -c "SELECT count(*) FROM canone_editorial.source WHERE key='ci-import-p0-original-v1'")" == 0 ]]
echo PASS_V03_PG17_ORIGINAL_IMPORT_20_QUESTIONS_ROLLBACK
