#!/usr/bin/env bash
set -euo pipefail
test "$GITHUB_ACTIONS" = true
test "$CANONE_CI_PG17_ONLY" = yes
[[ "$CANONE_CI_PG17_CONTAINER" =~ ^[0-9a-f]{12,64}$ ]] || { echo REFUSE_INVALID_PG_CONTAINER;exit 2; }
for key in DATABASE_URL SUPABASE_DB_URL SUPABASE_DB_PASSWORD SUPABASE_SERVICE_ROLE_KEY CANONE_PG_DSN CANONE_SUPABASE_URL; do
 [[ -z "$(printenv "$key" || :)" ]] || { echo REFUSE_REMOTE_DB_SECRET;exit 2; }
done
pg(){ docker exec -i "$CANONE_CI_PG17_CONTAINER" psql -X -qAt -U postgres -d canone_alpha7_ci -v ON_ERROR_STOP=1; }
db(){ docker exec "$CANONE_CI_PG17_CONTAINER" psql -X -qAt -U postgres -d canone_alpha7_ci -v ON_ERROR_STOP=1 -c "$1"; }
pg < tests/sql/f1_ns01_due_private_ephemeral.sql
# Verify effective ACLs, not merely explicit REVOKE syntax.
pg <<'SQL'
DO $acl$
DECLARE signature text; p oid; browser text;
BEGIN
 FOREACH signature IN ARRAY ARRAY[
 'canone_ops.exam_start(uuid)',
 'canone_ops.exam_answer(uuid,integer,text)',
 'canone_ops.exam_finish(uuid)',
 'canone_ops.exam_reveal(uuid)',
 'canone_ops.exam_to_srs(uuid,integer)',
 'canone_ops.can_use_feature(uuid,text)',
 'canone_ops.srs_due_private_ci(uuid,integer)'
 ] LOOP
  p := pg_catalog.to_regprocedure(signature);
  IF p IS NULL THEN RAISE EXCEPTION 'MISSING_PRIVATE_FUNCTION %',signature; END IF;
  FOREACH browser IN ARRAY ARRAY['anon','authenticated'] LOOP
   IF pg_catalog.has_function_privilege(browser,p,'EXECUTE') THEN
    RAISE EXCEPTION 'BROWSER_EXECUTE_EXPOSED % %',browser,signature;
   END IF;
  END LOOP;
  IF NOT pg_catalog.has_function_privilege('service_role',p,'EXECUTE') THEN
   RAISE EXCEPTION 'SERVICE_EXECUTE_MISSING %',signature;
  END IF;
  IF EXISTS (SELECT 1 FROM pg_catalog.pg_proc q,
    LATERAL pg_catalog.aclexplode(COALESCE(q.proacl,pg_catalog.acldefault('f',q.proowner))) a
    WHERE q.oid=p AND a.grantee=0 AND a.privilege_type='EXECUTE') THEN
   RAISE EXCEPTION 'PUBLIC_EXECUTE_EXPOSED %',signature;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_catalog.pg_proc q WHERE q.oid=p AND q.prosecdef
    AND 'search_path=pg_catalog'=ANY(q.proconfig)) THEN
   RAISE EXCEPTION 'PRIVATE_FUNCTION_SECURITY_CONTRACT %',signature;
  END IF;
 END LOOP;
END $acl$;
SQL
echo PASS_F1_PRIVATE_FUNCTION_ACL seven_functions=checked browser=denied public=denied service=allowed
# Verify RLS enforcement on every ordinary/partitioned table in Cânone schemas.
pg <<'SQL'
DO $rls$
DECLARE t record; n integer:=0;
BEGIN
 FOR t IN SELECT c.oid,c.relname,nsp.nspname,c.relrowsecurity,c.relforcerowsecurity
 FROM pg_catalog.pg_class c JOIN pg_catalog.pg_namespace nsp ON nsp.oid=c.relnamespace
 WHERE nsp.nspname LIKE 'canone!_%' ESCAPE '!' AND c.relkind IN ('r','p')
 LOOP
  n:=n+1;
  IF NOT t.relrowsecurity OR NOT t.relforcerowsecurity THEN
   RAISE EXCEPTION 'F1_RLS_NOT_FORCED %.%',t.nspname,t.relname;
  END IF;
 END LOOP;
 IF n<89 THEN RAISE EXCEPTION 'F1_RLS_INCOMPLETE_INVENTORY %',n; END IF;
 RAISE NOTICE 'F1_RLS_TABLES_CHECKED %',n;
END $rls$;
SQL
echo PASS_F1_RLS_TABLE_COVERAGE
for role in authenticated anon;do
 if db "SET ROLE $role; SELECT * FROM canone_ops.srs_due_private_ci();" >/tmp/canone-f1-ns01-denial 2>&1;then
  echo "FAIL_BROWSER_SQL_EXECUTE_EXPOSED_$role";exit 1
 fi
 grep -q 'permission denied' /tmp/canone-f1-ns01-denial || { cat /tmp/canone-f1-ns01-denial;exit 1; }
done
rm -f /tmp/canone-f1-ns01-denial
pg < tests/sql/f1_ns01_due_owner_tests_ephemeral.sql
[[ "$(db "SELECT count(*) FROM auth.users WHERE id IN ('66666666-6666-4666-8666-666666666666','77777777-7777-4777-8777-777777777777');")" == 0 ]] ||
 { echo FAIL_TEST_FIXTURE_PERSISTED;exit 1; }
echo PASS_F1_NS01_SRS_DUE_CANDIDATE two_users=isolated browser=denied entitlement=revoked limit=bounded
