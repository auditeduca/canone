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
# Audit the sixteen staged views and browser ACLs on private relations.
pg <<'SQL'
DO $views$
DECLARE v record; n integer:=0; browser text; target text; p oid; privilege text;
BEGIN
 FOR v IN SELECT c.oid,c.relname,s.nspname,c.reloptions
 FROM pg_catalog.pg_class c JOIN pg_catalog.pg_namespace s ON s.oid=c.relnamespace
 WHERE s.nspname IN ('canone_public','canone_subscriber','canone_admin') AND c.relkind='v'
 LOOP
  n:=n+1;
  IF NOT COALESCE('security_invoker=true'=ANY(v.reloptions),false) THEN
   RAISE EXCEPTION 'F1_VIEW_NOT_INVOKER %.%',v.nspname,v.relname;
  END IF;
  IF v.nspname='canone_admin' OR v.relname IN ('v_exam_questions','v_item_options') THEN
   FOREACH browser IN ARRAY ARRAY['anon','authenticated'] LOOP
    IF pg_catalog.has_any_column_privilege(browser,v.oid,'SELECT') THEN
     RAISE EXCEPTION 'F1_PRIVATE_VIEW_EXPOSED % %.%',browser,v.nspname,v.relname;
    END IF;
   END LOOP;
  END IF;
 END LOOP;
 IF n<16 THEN RAISE EXCEPTION 'F1_VIEW_INVENTORY_INCOMPLETE %',n; END IF;
 FOREACH target IN ARRAY ARRAY[
 'canone_learning.answer_key','canone_learning.answer_key_entry',
 'canone_learning.exam_attempt','canone_learning.exam_attempt_answer',
 'canone_learning.exam_review_receipt','canone_identity.private_profile',
 'canone_identity.user_role','canone_audit.audit_log'
 ] LOOP
  p:=pg_catalog.to_regclass(target);
  IF p IS NULL THEN RAISE EXCEPTION 'F1_PRIVATE_TABLE_MISSING %',target; END IF;
  FOREACH browser IN ARRAY ARRAY['anon','authenticated'] LOOP
   FOREACH privilege IN ARRAY ARRAY['SELECT','INSERT','UPDATE','REFERENCES'] LOOP
    IF pg_catalog.has_any_column_privilege(browser,p,privilege) THEN
     RAISE EXCEPTION 'F1_PRIVATE_COLUMN_ACL % % %',browser,target,privilege;
    END IF;
   END LOOP;
   FOREACH privilege IN ARRAY ARRAY['DELETE','TRUNCATE','TRIGGER'] LOOP
    IF pg_catalog.has_table_privilege(browser,p,privilege) THEN
     RAISE EXCEPTION 'F1_PRIVATE_TABLE_ACL % % %',browser,target,privilege;
    END IF;
   END LOOP;
  END LOOP;
 END LOOP;
 RAISE NOTICE 'F1_VIEWS_CHECKED % PRIVATE_TABLES_CHECKED 8',n;
END $views$;
SQL
echo PASS_F1_VIEW_AND_PRIVATE_TABLE_ACL
# F1 candidate replacement for subscriber.v_my_due: service-only invoker view.
# The legacy view exposed the old due_items contract; this deliberately uses
# the bounded, entitlement-gated successor. No browser grants or migration.
pg <<'SQL'
BEGIN;
CREATE VIEW canone_subscriber.v_my_due_ci WITH (security_invoker=true) AS
 SELECT * FROM canone_ops.srs_due_private_ci(NULL::uuid,50);
REVOKE ALL ON canone_subscriber.v_my_due_ci FROM PUBLIC,anon,authenticated;
GRANT USAGE ON SCHEMA canone_subscriber TO service_role;
GRANT SELECT ON canone_subscriber.v_my_due_ci TO service_role;
DO $acl$
BEGIN
 IF pg_catalog.has_any_column_privilege('anon','canone_subscriber.v_my_due_ci','SELECT')
 OR pg_catalog.has_any_column_privilege('authenticated','canone_subscriber.v_my_due_ci','SELECT')
 OR NOT pg_catalog.has_table_privilege('service_role','canone_subscriber.v_my_due_ci','SELECT') THEN
  RAISE EXCEPTION 'F1_DUE_VIEW_ACL';
 END IF;
END $acl$;
SET LOCAL ROLE service_role;
SELECT pg_catalog.set_config('request.jwt.claim.sub','',true);
DO $negative$
BEGIN
 BEGIN
  PERFORM * FROM canone_subscriber.v_my_due_ci;
  RAISE EXCEPTION 'F1_DUE_VIEW_MISSING_IDENTITY_ALLOWED';
 EXCEPTION WHEN SQLSTATE '42501' THEN NULL;
 END;
END $negative$;
RESET ROLE;
ROLLBACK;
SQL
echo PASS_F1_DUE_VIEW_CANDIDATE_NEGATIVE
# F1 admin overview: minimal CI-only projection, no client or service grant.
# Managed Auth email/status/last-login and administrative API remain F8/F5 holds.
pg <<'SQL'
BEGIN;
CREATE VIEW canone_admin.v_user_overview_ci WITH (security_invoker=true) AS
SELECT a.id, p.display_name, p.onboarded_at,
 (SELECT count(*) FROM canone_commerce.subscription s
  WHERE s.user_id=a.id AND s.status='ativa') AS active_subscriptions,
 (SELECT count(*) FROM canone_learning.review_event e WHERE e.user_id=a.id) AS review_events,
 (SELECT max(e.reviewed_at) FROM canone_learning.review_event e WHERE e.user_id=a.id) AS last_activity,
 (SELECT count(*) FROM canone_learning.favorite f WHERE f.user_id=a.id) AS favorites
FROM auth.users a LEFT JOIN canone_identity.user_profile p ON p.user_id=a.id;
REVOKE ALL ON canone_admin.v_user_overview_ci FROM PUBLIC,anon,authenticated,service_role;
DO $admin$
DECLARE r text; n bigint;
BEGIN
 FOREACH r IN ARRAY ARRAY['anon','authenticated','service_role'] LOOP
  IF pg_catalog.has_any_column_privilege(r,'canone_admin.v_user_overview_ci','SELECT') THEN
   RAISE EXCEPTION 'F1_ADMIN_OVERVIEW_EXPOSED %',r;
  END IF;
 END LOOP;
 SELECT count(*) INTO n FROM canone_admin.v_user_overview_ci;
 IF n<>(SELECT count(*) FROM auth.users) OR n=0 THEN
  RAISE EXCEPTION 'F1_ADMIN_OVERVIEW_CARDINALITY %',n;
 END IF;
 IF EXISTS (SELECT 1 FROM canone_admin.v_user_overview_ci
  WHERE active_subscriptions<0 OR review_events<0 OR favorites<0) THEN
  RAISE EXCEPTION 'F1_ADMIN_OVERVIEW_INVALID_AGGREGATE';
 END IF;
END $admin$;
ROLLBACK;
SQL
echo PASS_F1_ADMIN_OVERVIEW_MINIMAL_CANDIDATE
# F1 batch: structural replacements for legacy option uniqueness and support expiry.
# All DDL and synthetic rows are rolled back; no production migration.
pg <<'SQL'
BEGIN;
SET LOCAL search_path=pg_catalog;
-- A partial unique index is concurrency-safe, unlike legacy count-before-write.
CREATE UNIQUE INDEX f1_ci_single_correct_option
 ON canone_learning.item_option(item_id) WHERE is_correct;
INSERT INTO canone_learning.item_option(item_id,ordinal,body,is_correct,ordinal_pos)
VALUES ('00000000-0000-4000-8000-000000000013','A','Synthetic A',true,1),
 ('00000000-0000-4000-8000-000000000013','B','Synthetic B',false,2);
DO $option$
BEGIN
 BEGIN
  INSERT INTO canone_learning.item_option(item_id,ordinal,body,is_correct,ordinal_pos)
  VALUES ('00000000-0000-4000-8000-000000000013','C','Synthetic C',true,3);
  RAISE EXCEPTION 'F1_SECOND_CORRECT_INSERT_ALLOWED';
 EXCEPTION WHEN unique_violation THEN NULL;
 END;
 BEGIN
  UPDATE canone_learning.item_option SET is_correct=true
   WHERE item_id='00000000-0000-4000-8000-000000000013' AND ordinal='B';
  RAISE EXCEPTION 'F1_SECOND_CORRECT_UPDATE_ALLOWED';
 EXCEPTION WHEN unique_violation THEN NULL;
 END;
END $option$;
-- Expiry is a query-time condition; cleanup is explicit and idempotent.
CREATE FUNCTION canone_admin.purge_expired_grants_ci() RETURNS integer
LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog AS $purge$
DECLARE n integer;
BEGIN
 UPDATE canone_admin.support_access_grant
 SET revoked_at=now(),revoke_reason='expired'
 WHERE revoked_at IS NULL AND expires_at<=now();
 GET DIAGNOSTICS n=ROW_COUNT;
 RETURN n;
END $purge$;
REVOKE ALL ON FUNCTION canone_admin.purge_expired_grants_ci() FROM PUBLIC,anon,authenticated,service_role;
INSERT INTO auth.users(id) VALUES ('88888888-8888-4888-8888-888888888888'),('99999999-9999-4999-8999-999999999999');
INSERT INTO canone_admin.support_access_grant(staff_user_id,subject_user_id,reason,granted_at,expires_at)
VALUES ('88888888-8888-4888-8888-888888888888','99999999-9999-4999-8999-999999999999','Synthetic test expiry',now()-interval '2 hours',now()-interval '1 hour'),
 ('88888888-8888-4888-8888-888888888888','99999999-9999-4999-8999-999999999999','Synthetic active grant',now(),now()+interval '1 hour');
DO $expiry$
BEGIN
 IF canone_admin.purge_expired_grants_ci()<>1 THEN RAISE EXCEPTION 'F1_EXPIRY_COUNT'; END IF;
 IF canone_admin.purge_expired_grants_ci()<>0 THEN RAISE EXCEPTION 'F1_EXPIRY_NOT_IDEMPOTENT'; END IF;
 IF NOT EXISTS (SELECT 1 FROM canone_admin.support_access_grant WHERE staff_user_id='88888888-8888-4888-8888-888888888888' AND revoked_at IS NULL AND expires_at>now()) THEN RAISE EXCEPTION 'F1_ACTIVE_GRANT_LOST'; END IF;
 IF EXISTS (SELECT 1 FROM canone_admin.support_access_grant WHERE staff_user_id='88888888-8888-4888-8888-888888888888' AND revoked_at IS NULL AND expires_at<=now()) THEN RAISE EXCEPTION 'F1_EXPIRED_GRANT_NOT_REVOKED'; END IF;
END $expiry$;
ROLLBACK;
SQL
echo PASS_F1_BATCH_OPTION_UNIQUENESS_AND_SUPPORT_EXPIRY
# F1-D: editorial publication / state transition candidates, rolled back.
pg <<'SQL'
BEGIN;
SET LOCAL search_path=pg_catalog;
CREATE FUNCTION canone_editorial.enforce_state_transition_ci() RETURNS trigger
LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog AS $transition$
DECLARE family_key text; requirement text;
BEGIN
 IF NEW.state IS NOT DISTINCT FROM OLD.state THEN RETURN NEW; END IF;
 SELECT family INTO STRICT family_key FROM canone_editorial.content_type WHERE id=NEW.content_type_id;
 SELECT requires INTO requirement FROM canone_editorial.state_transition
 WHERE family=family_key AND from_state=OLD.state AND to_state=NEW.state;
 IF NOT FOUND THEN RAISE EXCEPTION 'F1_TRANSITION_NOT_ALLOWED' USING ERRCODE='23514'; END IF;
 IF requirement='verificacao_vigente' AND NOT EXISTS (
 SELECT 1 FROM canone_editorial.verification WHERE content_item_id=NEW.id
 AND state='verificada' AND (valid_until IS NULL OR valid_until>now())
 ) THEN RAISE EXCEPTION 'F1_TRANSITION_REQUIRES_VERIFICATION' USING ERRCODE='23514'; END IF;
 INSERT INTO canone_editorial.content_revision(content_item_id,version_id,from_state,to_state,actor_id)
 VALUES(NEW.id,NEW.current_version_id,OLD.state,NEW.state,auth.uid());
 RETURN NEW;
END $transition$;
CREATE FUNCTION canone_editorial.enforce_verification_on_publish_ci() RETURNS trigger
LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog AS $publish$
DECLARE required boolean;
BEGIN
 IF NEW.state<>'publicado' THEN RETURN NEW; END IF;
 IF TG_OP='UPDATE' THEN
  IF OLD.state='publicado' AND NEW.content_type_id=OLD.content_type_id THEN RETURN NEW; END IF;
 END IF;
 SELECT requires_verification INTO STRICT required FROM canone_editorial.content_type WHERE id=NEW.content_type_id;
 IF required AND NOT EXISTS (SELECT 1 FROM canone_editorial.verification
 WHERE content_item_id=NEW.id AND state='verificada' AND (valid_until IS NULL OR valid_until>now()))
 THEN RAISE EXCEPTION 'F1_PUBLICATION_REQUIRES_VERIFICATION' USING ERRCODE='23514'; END IF;
 NEW.published_at:=now();
 RETURN NEW;
END $publish$;
REVOKE ALL ON FUNCTION canone_editorial.enforce_state_transition_ci(),canone_editorial.enforce_verification_on_publish_ci() FROM PUBLIC,anon,authenticated,service_role;
CREATE TRIGGER f1_ci_transition BEFORE UPDATE OF state ON canone_editorial.content_item
 FOR EACH ROW EXECUTE FUNCTION canone_editorial.enforce_state_transition_ci();
CREATE TRIGGER f1_ci_verification BEFORE INSERT OR UPDATE OF state,content_type_id ON canone_editorial.content_item
 FOR EACH ROW EXECUTE FUNCTION canone_editorial.enforce_verification_on_publish_ci();
INSERT INTO canone_editorial.state_definition(family,key,label)
 VALUES('editorial','f1_ci_draft','Synthetic draft'),('editorial','publicado','Synthetic published')
 ON CONFLICT(family,key) DO NOTHING;
INSERT INTO canone_editorial.state_transition(family,from_state,to_state,requires)
 VALUES('editorial','f1_ci_draft','publicado','verificacao_vigente');
INSERT INTO canone_editorial.content_type(id,key,label,family,requires_verification)
 VALUES('d1111111-1111-4111-8111-111111111111','f1-ci-editorial','Synthetic editorial','editorial',true);
INSERT INTO canone_editorial.content_type_version(id,content_type_id,version)
 VALUES('d2222222-2222-4222-8222-222222222222','d1111111-1111-4111-8111-111111111111',1);
INSERT INTO canone_editorial.content_item(id,content_type_id,content_type_version_id,key,state,title)
 VALUES('d3333333-3333-4333-8333-333333333333','d1111111-1111-4111-8111-111111111111','d2222222-2222-4222-8222-222222222222','f1-ci-draft','f1_ci_draft','Synthetic draft');
DO $test$
BEGIN
 BEGIN
 UPDATE canone_editorial.content_item SET state='publicado' WHERE id='d3333333-3333-4333-8333-333333333333';
 RAISE EXCEPTION 'F1_UNVERIFIED_PUBLISH_ALLOWED';
 EXCEPTION WHEN check_violation THEN NULL; END;
 BEGIN
 UPDATE canone_editorial.content_item SET state='unknown' WHERE id='d3333333-3333-4333-8333-333333333333';
 RAISE EXCEPTION 'F1_UNKNOWN_TRANSITION_ALLOWED';
 EXCEPTION WHEN check_violation THEN NULL; END;
END $test$;
INSERT INTO canone_editorial.verification(content_item_id,state,method,source_quote,valid_until)
 VALUES('d3333333-3333-4333-8333-333333333333','verificada','manual','Synthetic evidence',now()-interval '1 day');
DO $expired$
BEGIN
 BEGIN
 UPDATE canone_editorial.content_item SET state='publicado' WHERE id='d3333333-3333-4333-8333-333333333333';
 RAISE EXCEPTION 'F1_EXPIRED_VERIFICATION_ALLOWED';
 EXCEPTION WHEN check_violation THEN NULL; END;
END $expired$;
UPDATE canone_editorial.verification SET valid_until=now()+interval '1 day' WHERE content_item_id='d3333333-3333-4333-8333-333333333333';
UPDATE canone_editorial.content_item SET state='publicado' WHERE id='d3333333-3333-4333-8333-333333333333';
DO $positive$
BEGIN
 IF NOT EXISTS (SELECT 1 FROM canone_editorial.content_item WHERE id='d3333333-3333-4333-8333-333333333333' AND state='publicado' AND published_at IS NOT NULL) THEN RAISE EXCEPTION 'F1_VALID_PUBLICATION_FAILED'; END IF;
 IF (SELECT count(*) FROM canone_editorial.content_revision WHERE content_item_id='d3333333-3333-4333-8333-333333333333' AND to_state='publicado')<>1 THEN RAISE EXCEPTION 'F1_TRANSITION_AUDIT_MISSING'; END IF;
END $positive$;
ROLLBACK;
SQL
echo PASS_F1_BATCH_EDITORIAL_TRANSITION_PUBLICATION
# F1-E1: role resolution candidates. Only trusted server context may supply
# auth.uid(); synthetic auth in this disposable cluster is NOT managed Auth.
pg <<'SQL'
BEGIN;
SET LOCAL search_path=pg_catalog;
CREATE FUNCTION canone_ops.current_area_ci() RETURNS text
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $area$
 SELECT COALESCE((
  SELECT r.scope FROM canone_identity.user_role g
  JOIN canone_identity.role r ON r.key=g.role_key
  WHERE g.user_id=auth.uid() AND g.revoked_at IS NULL
    AND g.granted_at<=now() AND (g.valid_until IS NULL OR g.valid_until>now())
    AND r.scope IN ('staff','admin') AND NOT r.requires_subscription
  ORDER BY CASE r.scope WHEN 'admin' THEN 0 ELSE 1 END,r.key LIMIT 1
 ),'public')
$area$;
CREATE FUNCTION canone_ops.is_staff_ci() RETURNS boolean
LANGUAGE sql STABLE SECURITY INVOKER SET search_path=pg_catalog AS $staff$
 SELECT canone_ops.current_area_ci() IN ('staff','admin')
$staff$;
CREATE FUNCTION canone_ops.current_request_id_ci() RETURNS text
LANGUAGE sql STABLE SECURITY INVOKER SET search_path=pg_catalog AS $req$
 SELECT CASE WHEN current_setting('app.request_id',true) ~ '^[A-Za-z0-9_-]{1,128}$'
 THEN current_setting('app.request_id',true) ELSE NULL END
$req$;
REVOKE ALL ON FUNCTION canone_ops.current_area_ci(),canone_ops.is_staff_ci(),canone_ops.current_request_id_ci() FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION canone_ops.current_area_ci(),canone_ops.is_staff_ci(),canone_ops.current_request_id_ci() TO service_role;
INSERT INTO auth.users(id) VALUES ('e1111111-1111-4111-8111-111111111111'),('e2222222-2222-4222-8222-222222222222');
INSERT INTO canone_identity.role(key,label,scope) VALUES ('f1-ci-staff','Synthetic staff','staff'),('f1-ci-admin','Synthetic admin','admin');
INSERT INTO canone_identity.user_role(user_id,role_key,granted_at,valid_until,revoked_at) VALUES
 ('e1111111-1111-4111-8111-111111111111','f1-ci-staff',now()-interval '1 hour',now()+interval '1 hour',NULL),
 ('e1111111-1111-4111-8111-111111111111','f1-ci-admin',now()-interval '2 hours',now()-interval '1 hour',NULL),
 ('e2222222-2222-4222-8222-222222222222','f1-ci-admin',now()+interval '1 hour',NULL,NULL),
 ('e2222222-2222-4222-8222-222222222222','f1-ci-staff',now()-interval '2 hours',NULL,now()-interval '1 hour');
DO $acl$ BEGIN
 IF has_function_privilege('authenticated','canone_ops.current_area_ci()','EXECUTE')
 OR has_function_privilege('anon','canone_ops.is_staff_ci()','EXECUTE') THEN
 RAISE EXCEPTION 'F1_ROLE_FUNCTION_EXPOSED'; END IF;
END $acl$;
SET LOCAL ROLE service_role;
SELECT set_config('request.jwt.claim.sub','e1111111-1111-4111-8111-111111111111',true);
DO $positive$ BEGIN
 IF canone_ops.current_area_ci()<>'staff' OR NOT canone_ops.is_staff_ci() THEN RAISE EXCEPTION 'F1_STAFF_RESOLUTION'; END IF;
END $positive$;
SELECT set_config('request.jwt.claim.sub','e2222222-2222-4222-8222-222222222222',true);
SELECT set_config('app.current_area','admin',true);
SELECT set_config('app.request_id','synthetic-123',true);
DO $negative$ BEGIN
 IF canone_ops.is_staff_ci() OR canone_ops.current_area_ci()<>'public' THEN RAISE EXCEPTION 'F1_FORGED_OR_INVALID_ROLE'; END IF;
 IF canone_ops.current_request_id_ci() IS DISTINCT FROM 'synthetic-123' THEN RAISE EXCEPTION 'F1_REQUEST_ID'; END IF;
END $negative$;
SELECT set_config('request.jwt.claim.sub','',true);
SELECT set_config('app.request_id','invalid request id',true);
DO $anonymous$ BEGIN
 IF canone_ops.is_staff_ci() OR canone_ops.current_request_id_ci() IS NOT NULL THEN RAISE EXCEPTION 'F1_ANONYMOUS_OR_INVALID_REQUEST'; END IF;
END $anonymous$;
RESET ROLE;
ROLLBACK;
SQL
echo PASS_F1_BATCH_ROLE_RESOLUTION
# F1-E2a: grade derivation and subject mastery; private disposable candidates.
pg <<'SQL'
BEGIN;
SET LOCAL search_path=pg_catalog;
CREATE FUNCTION canone_learning.derive_grade_ci(p_basis canone_learning.review_basis,p_correct boolean,p_declared canone_learning.review_grade)
RETURNS canone_learning.review_grade LANGUAGE plpgsql IMMUTABLE SECURITY INVOKER SET search_path=pg_catalog AS $grade$
BEGIN
 IF p_basis='autodeclarado' AND p_correct IS NULL AND p_declared IS NOT NULL THEN RETURN p_declared; END IF;
 IF p_basis='sistema' AND p_correct IS NOT NULL THEN
 RETURN CASE WHEN p_correct THEN 'facil'::canone_learning.review_grade ELSE 'errei'::canone_learning.review_grade END;
 END IF;
 RAISE EXCEPTION 'F1_INVALID_GRADE_BASIS' USING ERRCODE='23514';
END $grade$;
CREATE FUNCTION canone_learning.refresh_mastery_ci(p_user uuid,p_subject uuid) RETURNS void
LANGUAGE sql VOLATILE SECURITY INVOKER SET search_path=pg_catalog AS $mastery$
 INSERT INTO canone_learning.mastery(user_id,subject_id,items_seen,items_mastered,items_fragile,items_unseen,correct_answers,total_answers,confidence)
 SELECT p_user,p_subject,count(*) FILTER(WHERE state<>'nova'),
 count(*) FILTER(WHERE state='revisao' AND stability>=21),count(*) FILTER(WHERE fragile),
 count(*) FILTER(WHERE state='nova'),coalesce(sum(right_n),0),coalesce(sum(total_n),0),
 round(0.6*count(*) FILTER(WHERE state='revisao' AND stability>=21)::numeric/greatest(1,count(*) FILTER(WHERE state<>'nova'))
 +0.4*coalesce(sum(right_n),0)::numeric/greatest(1,coalesce(sum(total_n),0)),3)
 FROM (
 SELECT coalesce(s.state,'nova') state,coalesce(s.stability_days,0) stability,coalesce(s.is_fragile,false) fragile,
 (SELECT count(*) FROM canone_learning.review_event e WHERE e.item_id=i.item_id AND e.user_id=p_user AND e.basis='sistema' AND e.correct) right_n,
 (SELECT count(*) FROM canone_learning.review_event e WHERE e.item_id=i.item_id AND e.user_id=p_user AND e.basis='sistema') total_n
 FROM canone_learning.item_subject i LEFT JOIN canone_learning.user_item_state s ON s.item_id=i.item_id AND s.user_id=p_user
 WHERE i.subject_id=p_subject
 ) x
 ON CONFLICT(user_id,subject_id) DO UPDATE SET items_seen=excluded.items_seen,items_mastered=excluded.items_mastered,
 items_fragile=excluded.items_fragile,items_unseen=excluded.items_unseen,correct_answers=excluded.correct_answers,total_answers=excluded.total_answers,confidence=excluded.confidence,updated_at=now()
$mastery$;
REVOKE ALL ON FUNCTION canone_learning.derive_grade_ci(canone_learning.review_basis,boolean,canone_learning.review_grade),canone_learning.refresh_mastery_ci(uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;
DO $grade_tests$
BEGIN
 IF canone_learning.derive_grade_ci('sistema',true,'errei')<>'facil' OR canone_learning.derive_grade_ci('sistema',false,'facil')<>'errei'
 OR canone_learning.derive_grade_ci('autodeclarado',NULL,'esforco')<>'esforco'
 OR canone_learning.derive_grade_ci('autodeclarado',NULL,'naosei')<>'naosei' THEN RAISE EXCEPTION 'F1_GRADE_MISMATCH'; END IF;
 BEGIN PERFORM canone_learning.derive_grade_ci('sistema',NULL,NULL); RAISE EXCEPTION 'F1_NULL_SYSTEM_CORRECT'; EXCEPTION WHEN check_violation THEN NULL; END;
 BEGIN PERFORM canone_learning.derive_grade_ci('autodeclarado',true,'facil'); RAISE EXCEPTION 'F1_MIXED_BASIS_ALLOWED'; EXCEPTION WHEN check_violation THEN NULL; END;
END $grade_tests$;
INSERT INTO auth.users(id) VALUES ('f1111111-1111-4111-8111-111111111111'),('f2222222-2222-4222-8222-222222222222');
INSERT INTO canone_taxonomy.knowledge_area(key,label) VALUES ('f1-e2-ci','Synthetic area');
INSERT INTO canone_taxonomy.subject(id,key,label,area_key) VALUES ('f3333333-3333-4333-8333-333333333333','f1-e2-ci','Synthetic subject','f1-e2-ci');
INSERT INTO canone_learning.item_subject(item_id,subject_id) VALUES
 ('00000000-0000-4000-8000-000000000011','f3333333-3333-4333-8333-333333333333'),
 ('00000000-0000-4000-8000-000000000012','f3333333-3333-4333-8333-333333333333');
INSERT INTO canone_learning.user_item_state(user_id,item_id,state,stability_days) VALUES ('f1111111-1111-4111-8111-111111111111','00000000-0000-4000-8000-000000000011','revisao',25);
INSERT INTO canone_learning.review_event(user_id,item_id,grade,basis,correct) VALUES
 ('f1111111-1111-4111-8111-111111111111','00000000-0000-4000-8000-000000000011','facil','sistema',true),
 ('f1111111-1111-4111-8111-111111111111','00000000-0000-4000-8000-000000000011','errei','sistema',false),
 ('f1111111-1111-4111-8111-111111111111','00000000-0000-4000-8000-000000000011','esforco','autodeclarado',NULL),
 ('f2222222-2222-4222-8222-222222222222','00000000-0000-4000-8000-000000000011','facil','sistema',true);
SELECT canone_learning.refresh_mastery_ci('f1111111-1111-4111-8111-111111111111','f3333333-3333-4333-8333-333333333333');
SELECT canone_learning.refresh_mastery_ci('f1111111-1111-4111-8111-111111111111','f3333333-3333-4333-8333-333333333333');
DO $mastery_tests$
BEGIN
 IF NOT EXISTS (SELECT 1 FROM canone_learning.mastery WHERE user_id='f1111111-1111-4111-8111-111111111111' AND subject_id='f3333333-3333-4333-8333-333333333333' AND items_seen=1 AND items_mastered=1 AND items_unseen=1 AND total_answers=2 AND correct_answers=1 AND confidence=0.800 AND accuracy=50) THEN RAISE EXCEPTION 'F1_MASTERY_AGGREGATION'; END IF;
END $mastery_tests$;
ROLLBACK;
SQL
echo PASS_F1_BATCH_GRADE_AND_MASTERY
# F1-E2b: deterministic single-item replay from immutable srs-v1 history.
# No remote DB, no runtime grants, no migration. All fixtures and DDL rolled back.
pg <<'SQL'
BEGIN;
SET LOCAL search_path=pg_catalog;
CREATE FUNCTION canone_learning.rebuild_item_state_ci(p_user uuid,p_item uuid) RETURNS integer
LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog AS $rebuild$
DECLARE e record; g canone_learning.review_grade; st text:='nova';
 stability numeric(8,3):=0; difficulty_v numeric(5,2):=5;
 interval_v integer; due_v timestamptz; repetitions_v integer:=0;
 lapses_v integer:=0; fragile_v integer:=0; n integer:=0;
 reviewed_v timestamptz; grade_v canone_learning.review_grade;
BEGIN
 IF p_user IS NULL OR p_item IS NULL THEN RAISE EXCEPTION 'F1_REBUILD_IDENTITY_REQUIRED' USING ERRCODE='22023'; END IF;
 -- Serialize rebuilds of this pair; writer coordination remains a separate gate.
 PERFORM pg_advisory_xact_lock(hashtextextended(p_user::text||':'||p_item::text,0));
 FOR e IN SELECT * FROM canone_learning.review_event
 WHERE user_id=p_user AND item_id=p_item ORDER BY reviewed_at,id LOOP
  IF e.algorithm_version IS DISTINCT FROM 'srs-v1' THEN
   RAISE EXCEPTION 'F1_UNSUPPORTED_REPLAY_VERSION' USING ERRCODE='22023';
  END IF;
  g:=CASE WHEN e.basis='sistema' THEN CASE WHEN e.correct THEN 'facil'::canone_learning.review_grade ELSE 'errei'::canone_learning.review_grade END ELSE e.grade END;
  n:=n+1; reviewed_v:=e.reviewed_at; grade_v:=g;
  IF g='naosei' THEN st:='nova'; due_v:=NULL; fragile_v:=0; CONTINUE; END IF;
  IF g='facil' THEN
   stability:=least(stability*2.4+1.5,365); difficulty_v:=greatest(1,difficulty_v-0.35);
   interval_v:=greatest(1,round(stability)::integer); fragile_v:=0;
  ELSIF g='esforco' THEN
   stability:=least(stability*1.05+0.4,14); difficulty_v:=least(10,greatest(1,difficulty_v+0.20));
   interval_v:=1; fragile_v:=fragile_v+1;
  ELSE
   stability:=greatest(0.4,stability*0.35); difficulty_v:=least(10,difficulty_v+0.85);
   interval_v:=0; lapses_v:=lapses_v+1; fragile_v:=0;
  END IF;
  st:=CASE WHEN g='errei' THEN 'reaprendendo' WHEN st='nova' THEN 'aprendendo' ELSE 'revisao' END;
  due_v:=reviewed_v+make_interval(days=>interval_v); repetitions_v:=repetitions_v+1;
 END LOOP;
 IF n=0 THEN RETURN 0; END IF;
 INSERT INTO canone_learning.user_item_state(user_id,item_id,state,stability_days,difficulty,due_at,last_review_at,last_grade,last_interval_days,repetitions,lapses,fragile_streak,algorithm_version)
 VALUES(p_user,p_item,st,stability,difficulty_v,due_v,reviewed_v,grade_v,interval_v,repetitions_v,lapses_v,fragile_v,'srs-v1')
 ON CONFLICT(user_id,item_id) DO UPDATE SET state=excluded.state,stability_days=excluded.stability_days,difficulty=excluded.difficulty,due_at=excluded.due_at,last_review_at=excluded.last_review_at,last_grade=excluded.last_grade,last_interval_days=excluded.last_interval_days,repetitions=excluded.repetitions,lapses=excluded.lapses,fragile_streak=excluded.fragile_streak,algorithm_version=excluded.algorithm_version;
 RETURN n;
END $rebuild$;
REVOKE ALL ON FUNCTION canone_learning.rebuild_item_state_ci(uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;
INSERT INTO auth.users(id) VALUES ('b1111111-1111-4111-8111-111111111111'),('b2222222-2222-4222-8222-222222222222');
INSERT INTO canone_learning.review_event(user_id,item_id,grade,basis,correct,reviewed_at,algorithm_version) VALUES
 ('b1111111-1111-4111-8111-111111111111','00000000-0000-4000-8000-000000000011','facil','sistema',true,'2026-01-01 12:00:00+00','srs-v1'),
 ('b1111111-1111-4111-8111-111111111111','00000000-0000-4000-8000-000000000011','errei','sistema',false,'2026-01-03 12:00:00+00','srs-v1'),
 ('b2222222-2222-4222-8222-222222222222','00000000-0000-4000-8000-000000000011','facil','sistema',true,'2026-01-04 12:00:00+00','srs-v1');
DO $replay$
DECLARE before_state jsonb; after_state jsonb;
BEGIN
 IF canone_learning.rebuild_item_state_ci('b1111111-1111-4111-8111-111111111111','00000000-0000-4000-8000-000000000011')<>2 THEN RAISE EXCEPTION 'F1_REPLAY_COUNT'; END IF;
 SELECT to_jsonb(s)-'updated_at'-'created_at' INTO before_state FROM canone_learning.user_item_state s WHERE user_id='b1111111-1111-4111-8111-111111111111' AND item_id='00000000-0000-4000-8000-000000000011';
 IF NOT EXISTS(SELECT 1 FROM canone_learning.user_item_state WHERE user_id='b1111111-1111-4111-8111-111111111111' AND repetitions=2 AND lapses=1 AND due_at='2026-01-03 12:00:00+00'::timestamptz AND state='reaprendendo') THEN RAISE EXCEPTION 'F1_REPLAY_TIMESTAMP_OR_COUNTER'; END IF;
 PERFORM canone_learning.rebuild_item_state_ci('b1111111-1111-4111-8111-111111111111','00000000-0000-4000-8000-000000000011');
 SELECT to_jsonb(s)-'updated_at'-'created_at' INTO after_state FROM canone_learning.user_item_state s WHERE user_id='b1111111-1111-4111-8111-111111111111' AND item_id='00000000-0000-4000-8000-000000000011';
 IF before_state IS DISTINCT FROM after_state THEN RAISE EXCEPTION 'F1_REPLAY_NOT_IDEMPOTENT'; END IF;
 IF EXISTS(SELECT 1 FROM canone_learning.user_item_state WHERE user_id='b2222222-2222-4222-8222-222222222222') THEN RAISE EXCEPTION 'F1_REPLAY_CROSS_USER'; END IF;
 IF (SELECT count(*) FROM canone_learning.review_event WHERE user_id='b1111111-1111-4111-8111-111111111111')<>2 THEN RAISE EXCEPTION 'F1_REPLAY_LOG_MUTATED'; END IF;
 INSERT INTO canone_learning.review_event(user_id,item_id,grade,basis,correct,algorithm_version) VALUES ('b1111111-1111-4111-8111-111111111111','00000000-0000-4000-8000-000000000011','facil','sistema',true,'unsupported-ci');
 BEGIN
 PERFORM canone_learning.rebuild_item_state_ci('b1111111-1111-4111-8111-111111111111','00000000-0000-4000-8000-000000000011');
 RAISE EXCEPTION 'F1_UNKNOWN_VERSION_ACCEPTED';
 EXCEPTION WHEN SQLSTATE '22023' THEN NULL; END;
 SELECT to_jsonb(s)-'updated_at'-'created_at' INTO after_state FROM canone_learning.user_item_state s WHERE user_id='b1111111-1111-4111-8111-111111111111' AND item_id='00000000-0000-4000-8000-000000000011';
 IF before_state IS DISTINCT FROM after_state THEN RAISE EXCEPTION 'F1_REPLAY_FAILURE_CHANGED_STATE'; END IF;
END $replay$;
ROLLBACK;
SQL
echo PASS_F1_BATCH_DETERMINISTIC_ITEM_REPLAY
# F1-E3: norm-version invalidation candidate. Synthetic data, rollback only.
pg <<'SQL'
BEGIN;
SET LOCAL search_path=pg_catalog;
CREATE FUNCTION canone_norms.expire_verifications_on_new_version_ci() RETURNS trigger
LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog AS $norm$
BEGIN
 -- Coordinate updates for a single norm. Cross-norm concurrency remains a gate.
 PERFORM pg_advisory_xact_lock(hashtextextended(NEW.norm_id::text,0));
 WITH affected AS (
 SELECT DISTINCT c.content_item_id
 FROM canone_editorial.content_norm_citation c
 JOIN canone_norms.norm_version old_v ON old_v.id=c.norm_version_id AND old_v.norm_id=c.norm_id
 WHERE c.norm_id=NEW.norm_id AND old_v.effective_from<NEW.effective_from
 ), changed AS (
 UPDATE canone_editorial.verification v SET state='necessita_atualizacao',updated_at=now()
 FROM affected a WHERE v.content_item_id=a.content_item_id
 AND v.state IN ('verificada','nao_verificada','em_revisao')
 RETURNING v.content_item_id
 )
 INSERT INTO canone_admin.moderation_queue(content_item_id,queue,priority,reason,detail)
 SELECT DISTINCT c.content_item_id,'expirada',80,'Synthetic normative version update',
 jsonb_build_object('norm_id',NEW.norm_id,'new_version_id',NEW.id)
 FROM changed c WHERE NOT EXISTS(SELECT 1 FROM canone_admin.moderation_queue q
 WHERE q.content_item_id=c.content_item_id AND q.queue='expirada' AND q.resolved_at IS NULL);
 RETURN NEW;
END $norm$;
REVOKE ALL ON FUNCTION canone_norms.expire_verifications_on_new_version_ci() FROM PUBLIC,anon,authenticated,service_role;
CREATE TRIGGER f1_ci_norm_update AFTER INSERT ON canone_norms.norm_version
 FOR EACH ROW EXECUTE FUNCTION canone_norms.expire_verifications_on_new_version_ci();
INSERT INTO canone_norms.issuer(id,key,name,kind) VALUES ('c1111111-1111-4111-8111-111111111111','f1-ci-issuer','Synthetic issuer','conselho');
INSERT INTO canone_norms.norm(id,issuer_id,code,title) VALUES
 ('c2222222-2222-4222-8222-222222222222','c1111111-1111-4111-8111-111111111111','F1-CI-A','Synthetic norm A'),
 ('c3333333-3333-4333-8333-333333333333','c1111111-1111-4111-8111-111111111111','F1-CI-B','Synthetic norm B');
INSERT INTO canone_norms.norm_version(id,norm_id,label,effective_from,effective_to) VALUES
 ('c4444444-4444-4444-8444-444444444444','c2222222-2222-4222-8222-222222222222','Synthetic A1','2020-01-01','2022-01-01'),
 ('c5555555-5555-4555-8555-555555555555','c3333333-3333-4333-8333-333333333333','Synthetic B1','2020-01-01',NULL);
INSERT INTO canone_editorial.content_norm_citation(content_item_id,norm_id,norm_version_id)
SELECT i.content_item_id,'c2222222-2222-4222-8222-222222222222','c4444444-4444-4444-8444-444444444444' FROM canone_learning.item i WHERE i.id='00000000-0000-4000-8000-000000000011';
INSERT INTO canone_editorial.content_norm_citation(content_item_id,norm_id,norm_version_id)
SELECT i.content_item_id,'c3333333-3333-4333-8333-333333333333','c5555555-5555-4555-8555-555555555555' FROM canone_learning.item i WHERE i.id='00000000-0000-4000-8000-000000000012';
INSERT INTO canone_editorial.verification(id,content_item_id,state,method,source_quote)
SELECT 'c6666666-6666-4666-8666-666666666666',content_item_id,'verificada','manual','Synthetic evidence' FROM canone_learning.item WHERE id='00000000-0000-4000-8000-000000000011';
INSERT INTO canone_editorial.verification(id,content_item_id,state,method,source_quote)
SELECT 'c7777777-7777-4777-8777-777777777777',content_item_id,'verificada','manual','Synthetic evidence' FROM canone_learning.item WHERE id='00000000-0000-4000-8000-000000000012';
INSERT INTO canone_norms.norm_version(id,norm_id,label,effective_from,effective_to) VALUES
 ('c8888888-8888-4888-8888-888888888888','c2222222-2222-4222-8222-222222222222','Synthetic A2','2022-01-01','2024-01-01'),
 ('c9999999-9999-4999-8999-999999999999','c2222222-2222-4222-8222-222222222222','Synthetic A3','2024-01-01',NULL);
DO $norm_tests$
BEGIN
 IF (SELECT state FROM canone_editorial.verification WHERE id='c6666666-6666-4666-8666-666666666666') IS DISTINCT FROM 'necessita_atualizacao' THEN RAISE EXCEPTION 'F1_NORM_NOT_INVALIDATED'; END IF;
 IF (SELECT state FROM canone_editorial.verification WHERE id='c7777777-7777-4777-8777-777777777777') IS DISTINCT FROM 'verificada' THEN RAISE EXCEPTION 'F1_UNRELATED_NORM_INVALIDATED'; END IF;
 IF (SELECT count(*) FROM canone_admin.moderation_queue q JOIN canone_learning.item i ON i.content_item_id=q.content_item_id WHERE i.id='00000000-0000-4000-8000-000000000011' AND q.queue='expirada' AND q.resolved_at IS NULL)<>1 THEN RAISE EXCEPTION 'F1_MODERATION_QUEUE_DUPLICATE_OR_MISSING'; END IF;
END $norm_tests$;
ROLLBACK;
SQL
echo PASS_F1_BATCH_NORM_VERSION_INVALIDATION
# F1-E4: audited support access, CI only. No runtime grants outside transaction.
pg <<'SQL'
BEGIN;
SET LOCAL search_path=pg_catalog;
CREATE FUNCTION canone_admin.read_user_progress_as_ci(p_staff uuid,p_subject uuid,p_grant uuid)
RETURNS TABLE(subject_key text,subject_label text,items_seen int,items_mastered int,items_fragile int,items_unseen int,accuracy numeric,confidence numeric)
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $support$
DECLARE g canone_admin.support_access_grant%ROWTYPE; n integer;
BEGIN
 IF auth.uid() IS NULL OR auth.uid() IS DISTINCT FROM p_staff OR p_subject IS NULL THEN
 RAISE EXCEPTION 'F1_SUPPORT_IDENTITY' USING ERRCODE='42501'; END IF;
 IF NOT EXISTS(SELECT 1 FROM canone_identity.user_role u JOIN canone_identity.role r ON r.key=u.role_key
 WHERE u.user_id=p_staff AND r.scope IN ('staff','admin') AND NOT r.requires_subscription
 AND u.granted_at<=now() AND u.revoked_at IS NULL AND (u.valid_until IS NULL OR u.valid_until>now())) THEN
 RAISE EXCEPTION 'F1_SUPPORT_ROLE' USING ERRCODE='42501'; END IF;
 SELECT * INTO g FROM canone_admin.support_access_grant WHERE id=p_grant FOR SHARE;
 IF NOT FOUND OR g.staff_user_id IS DISTINCT FROM p_staff OR g.subject_user_id IS DISTINCT FROM p_subject
 OR g.granted_at>now() OR g.revoked_at IS NOT NULL OR g.expires_at<=now() OR g.scope NOT IN ('progresso','completo') THEN
 RAISE EXCEPTION 'F1_SUPPORT_GRANT' USING ERRCODE='42501'; END IF;
 RETURN QUERY SELECT s.key,s.label,m.items_seen,m.items_mastered,m.items_fragile,m.items_unseen,m.accuracy,m.confidence
 FROM canone_learning.mastery m JOIN canone_taxonomy.subject s ON s.id=m.subject_id WHERE m.user_id=p_subject;
 GET DIAGNOSTICS n=ROW_COUNT;
 INSERT INTO canone_admin.support_access_log(grant_id,staff_user_id,subject_user_id,resource,action,row_count)
 VALUES(p_grant,p_staff,p_subject,'learning.mastery','leitura',n);
END $support$;
REVOKE ALL ON FUNCTION canone_admin.read_user_progress_as_ci(uuid,uuid,uuid) FROM PUBLIC,anon,authenticated;
GRANT USAGE ON SCHEMA canone_admin TO service_role;
GRANT EXECUTE ON FUNCTION canone_admin.read_user_progress_as_ci(uuid,uuid,uuid) TO service_role;
INSERT INTO auth.users(id) VALUES ('a1111111-1111-4111-8111-111111111111'),('a2222222-2222-4222-8222-222222222222'),('a3333333-3333-4333-8333-333333333333');
INSERT INTO canone_identity.role(key,label,scope) VALUES ('f1-ci-support','Synthetic support','staff');
INSERT INTO canone_identity.user_role(user_id,role_key) VALUES ('a1111111-1111-4111-8111-111111111111','f1-ci-support');
INSERT INTO canone_taxonomy.knowledge_area(key,label) VALUES('f1-support-ci','Synthetic area');
INSERT INTO canone_taxonomy.subject(id,key,label,area_key) VALUES('a4444444-4444-4444-8444-444444444444','f1-support-ci','Synthetic subject','f1-support-ci');
INSERT INTO canone_learning.mastery(user_id,subject_id,items_seen) VALUES
 ('a2222222-2222-4222-8222-222222222222','a4444444-4444-4444-8444-444444444444',3),
 ('a3333333-3333-4333-8333-333333333333','a4444444-4444-4444-8444-444444444444',9);
INSERT INTO canone_admin.support_access_grant(id,staff_user_id,subject_user_id,reason,granted_at,expires_at,scope) VALUES
 ('a5555555-5555-4555-8555-555555555555','a1111111-1111-4111-8111-111111111111','a2222222-2222-4222-8222-222222222222','Synthetic support reason',now(),now()+interval '1 hour','progresso'),
 ('a6666666-6666-4666-8666-666666666666','a1111111-1111-4111-8111-111111111111','a2222222-2222-4222-8222-222222222222','Synthetic expired reason',now()-interval '2 hours',now()-interval '1 hour','progresso'),
 ('a7777777-7777-4777-8777-777777777777','a1111111-1111-4111-8111-111111111111','a2222222-2222-4222-8222-222222222222','Synthetic narrow reason',now(),now()+interval '1 hour','conta');
SET LOCAL ROLE service_role;
SELECT set_config('request.jwt.claim.sub','a1111111-1111-4111-8111-111111111111',true);
DO $support_test$
BEGIN
 IF (SELECT count(*) FROM canone_admin.read_user_progress_as_ci('a1111111-1111-4111-8111-111111111111','a2222222-2222-4222-8222-222222222222','a5555555-5555-4555-8555-555555555555') WHERE items_seen=3)<>1 THEN RAISE EXCEPTION 'F1_SUPPORT_POSITIVE'; END IF;
 BEGIN PERFORM * FROM canone_admin.read_user_progress_as_ci('a1111111-1111-4111-8111-111111111111','a3333333-3333-4333-8333-333333333333','a5555555-5555-4555-8555-555555555555'); RAISE EXCEPTION 'F1_SUPPORT_CROSS_USER'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 BEGIN PERFORM * FROM canone_admin.read_user_progress_as_ci('a1111111-1111-4111-8111-111111111111','a2222222-2222-4222-8222-222222222222','a6666666-6666-4666-8666-666666666666'); RAISE EXCEPTION 'F1_SUPPORT_EXPIRED'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 BEGIN PERFORM * FROM canone_admin.read_user_progress_as_ci('a1111111-1111-4111-8111-111111111111','a2222222-2222-4222-8222-222222222222','a7777777-7777-4777-8777-777777777777'); RAISE EXCEPTION 'F1_SUPPORT_WRONG_SCOPE'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $support_test$;
SELECT set_config('request.jwt.claim.sub','a3333333-3333-4333-8333-333333333333',true);
DO $forged$
BEGIN
 BEGIN PERFORM * FROM canone_admin.read_user_progress_as_ci('a1111111-1111-4111-8111-111111111111','a2222222-2222-4222-8222-222222222222','a5555555-5555-4555-8555-555555555555'); RAISE EXCEPTION 'F1_SUPPORT_FORGED_ID'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $forged$;
RESET ROLE;
DO $audit$
BEGIN
 IF (SELECT count(*) FROM canone_admin.support_access_log WHERE grant_id='a5555555-5555-4555-8555-555555555555' AND row_count=1)<>1 THEN RAISE EXCEPTION 'F1_SUPPORT_AUDIT_MISSING'; END IF;
 IF has_function_privilege('anon','canone_admin.read_user_progress_as_ci(uuid,uuid,uuid)','EXECUTE') OR has_function_privilege('authenticated','canone_admin.read_user_progress_as_ci(uuid,uuid,uuid)','EXECUTE') THEN RAISE EXCEPTION 'F1_SUPPORT_ACL'; END IF;
END $audit$;
ROLLBACK;
SQL
echo PASS_F1_BATCH_AUDITED_SUPPORT_ACCESS
# F1-F1: exercise existing identity policies under actual authenticated role.
pg <<'SQL'
BEGIN;
INSERT INTO auth.users(id) VALUES ('f4111111-1111-4111-8111-111111111111'),('f4222222-2222-4222-8222-222222222222');
INSERT INTO canone_identity.user_profile(user_id,display_name) VALUES
 ('f4111111-1111-4111-8111-111111111111','Synthetic owner'),
 ('f4222222-2222-4222-8222-222222222222','Synthetic other');
INSERT INTO canone_identity.private_profile(user_id) VALUES ('f4111111-1111-4111-8111-111111111111');
DO $acl$
DECLARE t text; r text;
BEGIN
 FOREACH t IN ARRAY ARRAY['private_profile','role','user_role','consent','consent_purpose'] LOOP
 FOREACH r IN ARRAY ARRAY['anon','authenticated'] LOOP
 IF has_any_column_privilege(r,'canone_identity.'||t,'SELECT,INSERT,UPDATE,REFERENCES')
 OR has_table_privilege(r,'canone_identity.'||t,'DELETE,TRUNCATE,TRIGGER') THEN RAISE EXCEPTION 'F1_IDENTITY_PRIVATE_ACL % %',r,t; END IF;
 END LOOP;
 END LOOP;
END $acl$;
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub','f4111111-1111-4111-8111-111111111111',true);
DO $owner$
DECLARE n integer;
BEGIN
 IF (SELECT count(user_id) FROM canone_identity.user_profile)<>1 THEN RAISE EXCEPTION 'F1_PROFILE_CROSS_READ'; END IF;
 UPDATE canone_identity.user_profile SET display_name='Synthetic changed' WHERE user_id='f4111111-1111-4111-8111-111111111111';
 GET DIAGNOSTICS n=ROW_COUNT;
 IF n<>1 THEN RAISE EXCEPTION 'F1_PROFILE_OWNER_UPDATE'; END IF;
 UPDATE canone_identity.user_profile SET display_name='Forbidden' WHERE user_id='f4222222-2222-4222-8222-222222222222';
 GET DIAGNOSTICS n=ROW_COUNT;
 IF n<>0 THEN RAISE EXCEPTION 'F1_PROFILE_CROSS_UPDATE'; END IF;
 BEGIN
 UPDATE canone_identity.user_profile SET onboarded_at=now() WHERE user_id='f4111111-1111-4111-8111-111111111111';
 RAISE EXCEPTION 'F1_PROFILE_PROTECTED_COLUMN';
 EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 BEGIN
 PERFORM user_id FROM canone_identity.private_profile;
 RAISE EXCEPTION 'F1_PRIVATE_PROFILE_READ';
 EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $owner$;
SELECT set_config('request.jwt.claim.sub','',true);
DO $empty$
BEGIN
 IF (SELECT count(user_id) FROM canone_identity.user_profile)<>0 THEN RAISE EXCEPTION 'F1_EMPTY_IDENTITY_PROFILE'; END IF;
END $empty$;
RESET ROLE;
DO $persist$
BEGIN
 IF (SELECT display_name FROM canone_identity.user_profile WHERE user_id='f4222222-2222-4222-8222-222222222222') IS DISTINCT FROM 'Synthetic other' THEN RAISE EXCEPTION 'F1_OTHER_PROFILE_MUTATED'; END IF;
END $persist$;
ROLLBACK;
SQL
echo PASS_F1_BATCH_IDENTITY_RLS
# F1-F2: deny direct editorial/normative access until rights and publication gates.
pg <<'SQL'
BEGIN;
DO $editorial_acl$
DECLARE t record; r text; n integer:=0;
BEGIN
 FOR t IN SELECT c.oid,s.nspname,c.relname FROM pg_class c
 JOIN pg_namespace s ON s.oid=c.relnamespace
 WHERE s.nspname IN ('canone_editorial','canone_norms') AND c.relkind IN ('r','p')
 LOOP
 n:=n+1;
 FOREACH r IN ARRAY ARRAY['anon','authenticated'] LOOP
 IF has_any_column_privilege(r,t.oid,'SELECT,INSERT,UPDATE,REFERENCES')
 OR has_table_privilege(r,t.oid,'DELETE,TRUNCATE,TRIGGER') THEN
 RAISE EXCEPTION 'F1_EDITORIAL_DIRECT_ACL % %.%',r,t.nspname,t.relname; END IF;
 END LOOP;
 END LOOP;
 IF n=0 THEN RAISE EXCEPTION 'F1_EDITORIAL_INVENTORY_EMPTY'; END IF;
 RAISE NOTICE 'F1_EDITORIAL_NORM_TABLES_CHECKED %',n;
 FOR t IN SELECT c.oid,s.nspname,c.relname FROM pg_class c
 JOIN pg_namespace s ON s.oid=c.relnamespace
 WHERE s.nspname='canone_public' AND c.relkind='v'
 LOOP
 FOREACH r IN ARRAY ARRAY['anon','authenticated'] LOOP
 IF has_any_column_privilege(r,t.oid,'SELECT') THEN
 RAISE EXCEPTION 'F1_PUBLIC_VIEW_PREMATURE_GRANT % %',r,t.relname; END IF;
 END LOOP;
 END LOOP;
END $editorial_acl$;
SET LOCAL ROLE authenticated;
DO $denied$
BEGIN
 BEGIN PERFORM payload FROM canone_editorial.content_item_version; RAISE EXCEPTION 'F1_RAW_PAYLOAD_READ'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 BEGIN PERFORM source_quote FROM canone_editorial.verification; RAISE EXCEPTION 'F1_RAW_EVIDENCE_READ'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 BEGIN PERFORM body FROM canone_norms.norm_item; RAISE EXCEPTION 'F1_RAW_NORM_READ'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $denied$;
RESET ROLE;
SET LOCAL ROLE anon;
DO $anon$
BEGIN
 BEGIN PERFORM title FROM canone_public.v_public_content; RAISE EXCEPTION 'F1_PREMATURE_PUBLIC_CONTENT'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $anon$;
RESET ROLE;
ROLLBACK;
SQL
echo PASS_F1_BATCH_EDITORIAL_NORM_RLS_DENY_DEFAULT
# Consolidated F1-F3/F4/F5/G/H: test effective boundaries and rollback.
# Closure is evidence-only: do not mark legacy objects closed without review.
pg <<'SQL'
BEGIN;
INSERT INTO auth.users(id) VALUES ('fa111111-1111-4111-8111-111111111111'),('fa222222-2222-4222-8222-222222222222');
INSERT INTO canone_learning.note(id,user_id,body) VALUES
 ('fa333333-3333-4333-8333-333333333333','fa111111-1111-4111-8111-111111111111','Synthetic owner'),
 ('fa444444-4444-4444-8444-444444444444','fa222222-2222-4222-8222-222222222222','Synthetic other');
INSERT INTO canone_commerce.plan(id,key,name,billing_period) VALUES ('fa555555-5555-4555-8555-555555555555','f1-final-ci','Synthetic plan','mensal');
INSERT INTO canone_commerce.subscription(user_id,plan_id,status) VALUES
 ('fa111111-1111-4111-8111-111111111111','fa555555-5555-4555-8555-555555555555','ativa'),
 ('fa222222-2222-4222-8222-222222222222','fa555555-5555-4555-8555-555555555555','ativa');
INSERT INTO canone_commerce.payment(user_id,provider,provider_ref,amount_cents,status) VALUES
 ('fa111111-1111-4111-8111-111111111111','interno','f1-final-a',100,'pago'),
 ('fa222222-2222-4222-8222-222222222222','interno','f1-final-b',200,'pago');
INSERT INTO canone_commerce.entitlement(user_id,feature_key,source) VALUES
 ('fa111111-1111-4111-8111-111111111111','cfc.exam','admin'),
 ('fa222222-2222-4222-8222-222222222222','cfc.exam','admin');
-- Narrow the experimental financial projection: raw provider payload is not a browser contract.
REVOKE SELECT ON canone_commerce.payment FROM authenticated;
GRANT SELECT(id,user_id,amount_cents,currency,status,paid_at,created_at) ON canone_commerce.payment TO authenticated;
DO $boundaries$
DECLARE t record; r text; n integer:=0;
BEGIN
 FOR t IN SELECT c.oid,s.nspname,c.relname FROM pg_class c JOIN pg_namespace s ON s.oid=c.relnamespace
 WHERE s.nspname IN ('canone_admin','canone_ops','canone_audit','canone_bridge') AND c.relkind IN ('r','p')
 LOOP
 n:=n+1;
 FOREACH r IN ARRAY ARRAY['anon','authenticated'] LOOP
 IF has_any_column_privilege(r,t.oid,'SELECT,INSERT,UPDATE,REFERENCES') OR has_table_privilege(r,t.oid,'DELETE,TRUNCATE,TRIGGER') THEN RAISE EXCEPTION 'F1_ADMIN_OPS_ACL % %.%',r,t.nspname,t.relname; END IF;
 END LOOP;
 END LOOP;
 IF n=0 THEN RAISE EXCEPTION 'F1_ADMIN_INVENTORY_EMPTY'; END IF;
 FOR t IN SELECT c.oid,c.relname FROM pg_class c JOIN pg_namespace s ON s.oid=c.relnamespace
 WHERE s.nspname='canone_learning' AND c.relname IN ('item_option','answer_key','answer_key_entry','exam_attempt','exam_attempt_answer','exam_review_receipt')
 LOOP
 FOREACH r IN ARRAY ARRAY['anon','authenticated'] LOOP
 IF has_any_column_privilege(r,t.oid,'SELECT,INSERT,UPDATE,REFERENCES') OR has_table_privilege(r,t.oid,'DELETE,TRUNCATE,TRIGGER') THEN RAISE EXCEPTION 'F1_EXAM_DIRECT_ACL % %',r,t.relname; END IF;
 END LOOP;
 END LOOP;
 FOR t IN SELECT c.oid,c.relname FROM pg_class c JOIN pg_namespace s ON s.oid=c.relnamespace
 WHERE s.nspname='canone_commerce' AND c.relkind IN ('r','p')
 LOOP
 IF has_any_column_privilege('authenticated',t.oid,'INSERT,UPDATE,REFERENCES') OR has_table_privilege('authenticated',t.oid,'DELETE,TRUNCATE,TRIGGER') THEN RAISE EXCEPTION 'F1_FINANCIAL_CLIENT_WRITE %',t.relname; END IF;
 IF has_any_column_privilege('anon',t.oid,'SELECT,INSERT,UPDATE,REFERENCES') OR has_table_privilege('anon',t.oid,'DELETE,TRUNCATE,TRIGGER') THEN RAISE EXCEPTION 'F1_FINANCIAL_ANON %',t.relname; END IF;
 END LOOP;
 RAISE NOTICE 'F1_ADMIN_OPS_TABLES_CHECKED %',n;
END $boundaries$;
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub','fa111111-1111-4111-8111-111111111111',true);
DO $owner$
DECLARE n integer;
BEGIN
 IF (SELECT count(*) FROM canone_learning.note WHERE id IN ('fa333333-3333-4333-8333-333333333333','fa444444-4444-4444-8444-444444444444'))<>1 THEN RAISE EXCEPTION 'F1_NOTE_OWNER_SCOPE'; END IF;
 UPDATE canone_learning.note SET body='Forbidden' WHERE id='fa444444-4444-4444-8444-444444444444';
 GET DIAGNOSTICS n=ROW_COUNT;
 IF n<>0 THEN RAISE EXCEPTION 'F1_NOTE_CROSS_UPDATE'; END IF;
 BEGIN INSERT INTO canone_learning.note(user_id,body) VALUES ('fa222222-2222-4222-8222-222222222222','Forbidden'); RAISE EXCEPTION 'F1_NOTE_CROSS_INSERT'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 IF (SELECT count(*) FROM canone_commerce.subscription WHERE user_id IN ('fa111111-1111-4111-8111-111111111111','fa222222-2222-4222-8222-222222222222'))<>1 THEN RAISE EXCEPTION 'F1_SUBSCRIPTION_SCOPE'; END IF;
 IF (SELECT sum(amount_cents) FROM canone_commerce.payment WHERE user_id IN ('fa111111-1111-4111-8111-111111111111','fa222222-2222-4222-8222-222222222222')) IS DISTINCT FROM 100::bigint THEN RAISE EXCEPTION 'F1_PAYMENT_SCOPE'; END IF;
 IF (SELECT count(*) FROM canone_commerce.entitlement WHERE user_id IN ('fa111111-1111-4111-8111-111111111111','fa222222-2222-4222-8222-222222222222'))<>1 THEN RAISE EXCEPTION 'F1_ENTITLEMENT_SCOPE'; END IF;
 BEGIN PERFORM raw_payload FROM canone_commerce.payment; RAISE EXCEPTION 'F1_RAW_PAYMENT_EXPOSED'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 BEGIN UPDATE canone_commerce.entitlement SET revoked_at=NULL; RAISE EXCEPTION 'F1_ENTITLEMENT_CLIENT_WRITE'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 BEGIN PERFORM is_correct FROM canone_learning.item_option; RAISE EXCEPTION 'F1_ANSWER_EXPOSED'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 BEGIN PERFORM value FROM canone_ops.setting; RAISE EXCEPTION 'F1_SETTING_EXPOSED'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $owner$;
RESET ROLE;
SAVEPOINT f1_recovery;
UPDATE canone_learning.note SET body='Temporary recovery mutation' WHERE id='fa333333-3333-4333-8333-333333333333';
ROLLBACK TO SAVEPOINT f1_recovery;
DO $recovery$
BEGIN
 IF (SELECT body FROM canone_learning.note WHERE id='fa333333-3333-4333-8333-333333333333') IS DISTINCT FROM 'Synthetic owner' THEN RAISE EXCEPTION 'F1_SAVEPOINT_RECOVERY_FAILED'; END IF;
 IF (SELECT count(*) FROM canone_audit.verify_chain())<>0 THEN RAISE EXCEPTION 'F1_AUDIT_CHAIN_INVALID'; END IF;
END $recovery$;
ROLLBACK;
DO $cleanup$
BEGIN
 IF EXISTS(SELECT 1 FROM auth.users WHERE id IN ('fa111111-1111-4111-8111-111111111111','fa222222-2222-4222-8222-222222222222')) THEN RAISE EXCEPTION 'F1_FINAL_FIXTURE_PERSISTED'; END IF;
END $cleanup$;
SQL
echo PASS_F1_COMBINED_F3_F4_F5_G_SECURITY_RECOVERY
# F1: candidate answer-key integrity contracts. Disposable DDL/fixtures only.
pg <<'SQL'
BEGIN;
SET LOCAL search_path=pg_catalog;
CREATE FUNCTION canone_learning.check_answer_key_entry_ci() RETURNS trigger
LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog AS $entry$
DECLARE form_id uuid; expected integer; item_v uuid;
BEGIN
 SELECT k.exam_form_id,t.question_count INTO form_id,expected FROM canone_learning.answer_key k
 JOIN canone_learning.exam_form f ON f.id=k.exam_form_id JOIN canone_taxonomy.exam_track t ON t.id=f.exam_track_id
 WHERE k.id=NEW.answer_key_id;
 IF NOT FOUND THEN RAISE EXCEPTION 'F1_KEY_NOT_FOUND' USING ERRCODE='23503'; END IF;
 SELECT item_id INTO item_v FROM canone_learning.exam_form_item WHERE exam_form_id=form_id AND ordinal=NEW.ordinal;
 IF NEW.ordinal<1 OR NEW.ordinal>expected OR item_v IS NULL THEN RAISE EXCEPTION 'F1_KEY_POSITION' USING ERRCODE='23514'; END IF;
 IF NOT NEW.is_annulled AND NOT EXISTS(SELECT 1 FROM canone_learning.item_option WHERE item_id=item_v AND ordinal=NEW.correct_option) THEN RAISE EXCEPTION 'F1_KEY_OPTION' USING ERRCODE='23514'; END IF;
 RETURN NEW;
END $entry$;
CREATE FUNCTION canone_learning.check_answer_key_lineage_ci() RETURNS trigger
LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog AS $lineage$
BEGIN
 IF NEW.supersedes_id IS NOT NULL AND (NEW.status<>'definitivo' OR NEW.supersedes_id=NEW.id OR NOT EXISTS(
 SELECT 1 FROM canone_learning.answer_key k WHERE k.id=NEW.supersedes_id AND k.exam_form_id=NEW.exam_form_id AND k.status='preliminar')) THEN
 RAISE EXCEPTION 'F1_KEY_LINEAGE' USING ERRCODE='23514'; END IF;
 RETURN NEW;
END $lineage$;
CREATE FUNCTION canone_learning.assert_answer_key_complete_ci(p_key uuid) RETURNS void
LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog AS $complete$
DECLARE k record; n integer; lo integer; hi integer;
BEGIN
 SELECT a.status,a.exam_form_id,t.question_count INTO k FROM canone_learning.answer_key a JOIN canone_learning.exam_form f ON f.id=a.exam_form_id JOIN canone_taxonomy.exam_track t ON t.id=f.exam_track_id WHERE a.id=p_key;
 IF NOT FOUND OR k.status<>'definitivo' THEN RETURN; END IF;
 SELECT count(*),min(ordinal),max(ordinal) INTO n,lo,hi FROM canone_learning.exam_form_item WHERE exam_form_id=k.exam_form_id;
 IF n<>k.question_count OR lo IS DISTINCT FROM 1 OR hi IS DISTINCT FROM k.question_count THEN RAISE EXCEPTION 'F1_FORM_INCOMPLETE' USING ERRCODE='23514'; END IF;
 SELECT count(*),min(ordinal),max(ordinal) INTO n,lo,hi FROM canone_learning.answer_key_entry WHERE answer_key_id=p_key;
 IF n<>k.question_count OR lo IS DISTINCT FROM 1 OR hi IS DISTINCT FROM k.question_count THEN RAISE EXCEPTION 'F1_KEY_INCOMPLETE' USING ERRCODE='23514'; END IF;
END $complete$;
-- Deferred validation, preserving the existing immediate seal guards.
CREATE FUNCTION canone_learning.trg_assert_answer_key_complete_ci() RETURNS trigger
LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog AS $key_complete$
BEGIN
 PERFORM canone_learning.assert_answer_key_complete_ci(NEW.id);
 RETURN NULL;
END $key_complete$;
CREATE FUNCTION canone_learning.trg_assert_answer_key_entry_complete_ci() RETURNS trigger
LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog AS $entry_complete$
BEGIN
 IF TG_OP<>'INSERT' THEN PERFORM canone_learning.assert_answer_key_complete_ci(OLD.answer_key_id); END IF;
 IF TG_OP<>'DELETE' THEN PERFORM canone_learning.assert_answer_key_complete_ci(NEW.answer_key_id); END IF;
 RETURN NULL;
END $entry_complete$;
REVOKE ALL ON FUNCTION canone_learning.trg_assert_answer_key_complete_ci(),canone_learning.trg_assert_answer_key_entry_complete_ci() FROM PUBLIC,anon,authenticated,service_role;
CREATE CONSTRAINT TRIGGER f1_ci_key_complete_deferred AFTER INSERT OR UPDATE ON canone_learning.answer_key
 DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION canone_learning.trg_assert_answer_key_complete_ci();
CREATE CONSTRAINT TRIGGER f1_ci_entry_complete_deferred AFTER INSERT OR UPDATE OR DELETE ON canone_learning.answer_key_entry
 DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION canone_learning.trg_assert_answer_key_entry_complete_ci();
CREATE FUNCTION canone_learning.check_exam_track_numbers_ci() RETURNS trigger
LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog AS $track$
DECLARE e record;
BEGIN
 IF NEW.track_code<>'suficiencia' THEN RETURN NEW; END IF;
 SELECT question_count,passing_score INTO e FROM canone_taxonomy.exam_edition WHERE id=NEW.exam_edition_id;
 IF (e.question_count IS NOT NULL AND NEW.question_count<>e.question_count) OR
 (e.passing_score IS NOT NULL AND NEW.passing_score IS NOT NULL AND NEW.passing_score<>e.passing_score) THEN RAISE EXCEPTION 'F1_TRACK_NUMBERS' USING ERRCODE='23514'; END IF;
 RETURN NEW;
END $track$;
CREATE TRIGGER f1_ci_entry_check BEFORE INSERT OR UPDATE ON canone_learning.answer_key_entry FOR EACH ROW EXECUTE FUNCTION canone_learning.check_answer_key_entry_ci();
CREATE TRIGGER f1_ci_key_lineage BEFORE INSERT OR UPDATE ON canone_learning.answer_key FOR EACH ROW EXECUTE FUNCTION canone_learning.check_answer_key_lineage_ci();
CREATE TRIGGER f1_ci_track_numbers BEFORE INSERT OR UPDATE ON canone_taxonomy.exam_track FOR EACH ROW EXECUTE FUNCTION canone_learning.check_exam_track_numbers_ci();
REVOKE ALL ON FUNCTION canone_learning.check_answer_key_entry_ci(),canone_learning.check_answer_key_lineage_ci(),canone_learning.assert_answer_key_complete_ci(uuid),canone_learning.check_exam_track_numbers_ci() FROM PUBLIC,anon,authenticated,service_role;
INSERT INTO canone_taxonomy.exam_edition(id,code,label,edition_number,year,application_date,question_count,passing_score,status)
 VALUES('fb111111-1111-4111-8111-111111111111','f1-key-ci','Synthetic edition',1,2026,'2026-01-01',2,1,'realizada');
DO $track_test$ BEGIN
 BEGIN INSERT INTO canone_taxonomy.exam_track(exam_edition_id,track_code,label,question_count,passing_score) VALUES('fb111111-1111-4111-8111-111111111111','suficiencia','Synthetic invalid',3,1); RAISE EXCEPTION 'F1_TRACK_BAD_COUNT_ACCEPTED'; EXCEPTION WHEN check_violation THEN NULL; END;
END $track_test$;
INSERT INTO canone_taxonomy.exam_track(id,exam_edition_id,track_code,label,question_count,passing_score)
 VALUES('fb222222-2222-4222-8222-222222222222','fb111111-1111-4111-8111-111111111111','suficiencia','Synthetic track',2,1);
INSERT INTO canone_editorial.source(id,key,kind,title) VALUES('fb333333-3333-4333-8333-333333333333','f1-key-ci','interno','Synthetic evidence');
INSERT INTO canone_learning.exam_form(id,exam_track_id,form_code,form_label) VALUES
 ('fb444444-4444-4444-8444-444444444444','fb222222-2222-4222-8222-222222222222','T01','Synthetic A'),
 ('fb555555-5555-4555-8555-555555555555','fb222222-2222-4222-8222-222222222222','T02','Synthetic B');
INSERT INTO canone_learning.exam_form_item(exam_form_id,ordinal,item_id) VALUES
 ('fb444444-4444-4444-8444-444444444444',1,'00000000-0000-4000-8000-000000000011'),
 ('fb444444-4444-4444-8444-444444444444',2,'00000000-0000-4000-8000-000000000012');
INSERT INTO canone_learning.answer_key(id,exam_form_id,status,source_id) VALUES
 ('fb666666-6666-4666-8666-666666666666','fb444444-4444-4444-8444-444444444444','preliminar','fb333333-3333-4333-8333-333333333333');
DO $negative$
BEGIN
 BEGIN INSERT INTO canone_learning.answer_key(exam_form_id,status,source_id,supersedes_id) VALUES('fb555555-5555-4555-8555-555555555555','preliminar','fb333333-3333-4333-8333-333333333333','fb666666-6666-4666-8666-666666666666'); RAISE EXCEPTION 'F1_CROSS_FORM_LINEAGE_ACCEPTED'; EXCEPTION WHEN check_violation THEN IF SQLERRM<>'F1_KEY_LINEAGE' THEN RAISE; END IF; END;
 BEGIN INSERT INTO canone_learning.answer_key_entry(answer_key_id,ordinal,is_annulled) VALUES('fb666666-6666-4666-8666-666666666666',3,true); RAISE EXCEPTION 'F1_INVALID_POSITION_ACCEPTED'; EXCEPTION WHEN check_violation THEN NULL; END;
END $negative$;
INSERT INTO canone_learning.answer_key_entry(answer_key_id,ordinal,is_annulled) VALUES('fb666666-6666-4666-8666-666666666666',1,true);
-- Preserve existing seal contract: an incomplete preliminary cannot become definitive.
-- Cross-form lineage negative uses a preliminary UPDATE, not prohibited direct definitive INSERT.
DO $incomplete$ BEGIN
 BEGIN UPDATE canone_learning.answer_key SET status='definitivo' WHERE id='fb666666-6666-4666-8666-666666666666'; RAISE EXCEPTION 'F1_INCOMPLETE_KEY_SEALED'; EXCEPTION WHEN check_violation THEN NULL; END;
END $incomplete$;
INSERT INTO canone_learning.answer_key_entry(answer_key_id,ordinal,is_annulled) VALUES('fb666666-6666-4666-8666-666666666666',2,true);
UPDATE canone_learning.answer_key SET status='definitivo' WHERE id='fb666666-6666-4666-8666-666666666666';
SELECT canone_learning.assert_answer_key_complete_ci('fb666666-6666-4666-8666-666666666666');
-- Force deferred checks before rollback, equivalent to the constraint check at commit.
SET CONSTRAINTS ALL IMMEDIATE;
DO $deferred_catalog$
BEGIN
 IF (SELECT count(*) FROM pg_trigger WHERE tgname IN ('f1_ci_key_complete_deferred','f1_ci_entry_complete_deferred') AND tgdeferrable AND tginitdeferred)<>2 THEN RAISE EXCEPTION 'F1_DEFERRED_TRIGGER_CONTRACT'; END IF;
END $deferred_catalog$;
-- Independent probe tests the new deferred functions, without disabling real seal guards.
CREATE TEMP TABLE f1_deferred_probe(id uuid);
CREATE CONSTRAINT TRIGGER f1_probe_key_complete AFTER INSERT ON f1_deferred_probe
 DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION canone_learning.trg_assert_answer_key_complete_ci();
SET CONSTRAINTS ALL DEFERRED;
INSERT INTO f1_deferred_probe VALUES('fb666666-6666-4666-8666-666666666666');
SET CONSTRAINTS ALL IMMEDIATE;
ROLLBACK;
SQL
echo PASS_F1_BATCH_ANSWER_KEY_VALIDATION_LINEAGE_COMPLETENESS
echo PASS_F1_BATCH_DEFERRED_COMPLETENESS_CONSTRAINTS
# F1-29: reconcile official answer projection, including annulment and deletion.
# Scoped by form+position; shared items with conflicting keys fail closed.
pg <<'SQL'
BEGIN;
SET LOCAL search_path=pg_catalog;
CREATE FUNCTION canone_learning.assert_official_projection_ci(p_item uuid) RETURNS void
LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog AS $projection$
DECLARE k record; expected text; seen boolean:=false; n integer; matched integer;
BEGIN
 FOR k IN
 SELECT f.exam_form_id, f.ordinal, a.id AS key_id,e.correct_option,e.is_annulled,e.ordinal AS entry_ordinal
 FROM canone_learning.exam_form_item f
 JOIN LATERAL (SELECT id FROM canone_learning.answer_key WHERE exam_form_id=f.exam_form_id ORDER BY (status='definitivo') DESC,published_at DESC NULLS LAST,created_at DESC,id LIMIT 1) a ON true
 LEFT JOIN canone_learning.answer_key_entry e ON e.answer_key_id=a.id AND e.ordinal=f.ordinal
 WHERE f.item_id=p_item
 LOOP
 IF k.entry_ordinal IS NULL THEN RAISE EXCEPTION 'F1_PROJECTION_MISSING_KEY_ENTRY' USING ERRCODE='23514'; END IF;
 IF seen AND expected IS DISTINCT FROM k.correct_option THEN RAISE EXCEPTION 'F1_PROJECTION_CONFLICT' USING ERRCODE='23514'; END IF;
 expected:=k.correct_option; seen:=true;
 END LOOP;
 IF NOT seen THEN RETURN; END IF;
 SELECT count(*) FILTER(WHERE is_correct),count(*) FILTER(WHERE is_correct AND ordinal=expected)
 INTO n,matched FROM canone_learning.item_option WHERE item_id=p_item;
 IF (expected IS NULL AND n<>0) OR (expected IS NOT NULL AND (n<>1 OR matched<>1)) THEN
 RAISE EXCEPTION 'F1_OFFICIAL_PROJECTION_MISMATCH' USING ERRCODE='23514'; END IF;
END $projection$;
CREATE FUNCTION canone_learning.reconcile_item_correct_ci() RETURNS trigger
LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog AS $reconcile$
BEGIN
 IF TG_OP<>'INSERT' THEN PERFORM canone_learning.assert_official_projection_ci(OLD.item_id); END IF;
 IF TG_OP<>'DELETE' THEN PERFORM canone_learning.assert_official_projection_ci(NEW.item_id); END IF;
 RETURN NULL;
END $reconcile$;
REVOKE ALL ON FUNCTION canone_learning.assert_official_projection_ci(uuid),canone_learning.reconcile_item_correct_ci() FROM PUBLIC,anon,authenticated,service_role;
-- Use the previously proven empty synthetic item 013 and explicit options.
INSERT INTO canone_taxonomy.exam_edition(id,code,label,edition_number,year,application_date,question_count,passing_score,status)
 VALUES('fc111111-1111-4111-8111-111111111111','f1-projection-ci','Synthetic projection edition',1,2026,'2026-01-01',1,1,'realizada');
INSERT INTO canone_taxonomy.exam_track(id,exam_edition_id,track_code,label,question_count,passing_score)
 VALUES('fc222222-2222-4222-8222-222222222222','fc111111-1111-4111-8111-111111111111','suficiencia','Synthetic track',1,1);
INSERT INTO canone_editorial.source(id,key,kind,title) VALUES('fc333333-3333-4333-8333-333333333333','f1-projection-ci','interno','Synthetic evidence');
INSERT INTO canone_learning.exam_form(id,exam_track_id,form_code,form_label) VALUES('fc444444-4444-4444-8444-444444444444','fc222222-2222-4222-8222-222222222222','T01','Synthetic projection');
-- Use an existing CI item; the fixture is rolled back and existing keys remain unchanged.
INSERT INTO canone_learning.item_option(item_id,ordinal,body,is_correct,ordinal_pos)
 VALUES ('00000000-0000-4000-8000-000000000013','A','Synthetic A',true,1),
 ('00000000-0000-4000-8000-000000000013','B','Synthetic B',false,2);
INSERT INTO canone_learning.exam_form_item(exam_form_id,ordinal,item_id) VALUES('fc444444-4444-4444-8444-444444444444',1,'00000000-0000-4000-8000-000000000013');
INSERT INTO canone_learning.answer_key(id,exam_form_id,status,source_id) VALUES('fc555555-5555-4555-8555-555555555555','fc444444-4444-4444-8444-444444444444','preliminar','fc333333-3333-4333-8333-333333333333');
-- Missing entry must fail even when another form has a complete key.
DO $missing$ BEGIN
 BEGIN PERFORM canone_learning.assert_official_projection_ci('00000000-0000-4000-8000-000000000013'); RAISE EXCEPTION 'F1_MISSING_ENTRY_ACCEPTED'; EXCEPTION WHEN check_violation THEN IF SQLERRM<>'F1_PROJECTION_MISSING_KEY_ENTRY' THEN RAISE; END IF; END;
END $missing$;
-- Explicit synthetic correct letter; no assumption about other fixtures.
INSERT INTO canone_learning.answer_key_entry(answer_key_id,ordinal,correct_option,is_annulled)
 SELECT 'fc555555-5555-4555-8555-555555555555',1,ordinal,false FROM canone_learning.item_option
 WHERE item_id='00000000-0000-4000-8000-000000000013' AND is_correct;
DO $fixture$ BEGIN
 IF (SELECT count(*) FROM canone_learning.answer_key_entry WHERE answer_key_id='fc555555-5555-4555-8555-555555555555')<>1 THEN RAISE EXCEPTION 'F1_PROJECTION_FIXTURE_EXPECTS_ONE_CORRECT'; END IF;
END $fixture$;
SELECT canone_learning.assert_official_projection_ci('00000000-0000-4000-8000-000000000013');
CREATE CONSTRAINT TRIGGER f1_ci_reconcile_projection AFTER INSERT OR UPDATE OR DELETE ON canone_learning.item_option DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION canone_learning.reconcile_item_correct_ci();
DO $tamper$ BEGIN
 BEGIN
 UPDATE canone_learning.item_option SET is_correct=false WHERE item_id='00000000-0000-4000-8000-000000000013' AND is_correct;
 SET CONSTRAINTS ALL IMMEDIATE;
 RAISE EXCEPTION 'F1_OFFICIAL_LETTER_REMOVAL_ACCEPTED';
 EXCEPTION WHEN check_violation THEN NULL; END;
END $tamper$;
SELECT canone_learning.assert_official_projection_ci('00000000-0000-4000-8000-000000000013');
ROLLBACK;
SQL
echo PASS_F1_BATCH_OFFICIAL_PROJECTION
# F1-30A: test the actual staged immutability triggers, not replacement stubs.
pg <<'SQL'
BEGIN;
INSERT INTO auth.users(id) VALUES('fd111111-1111-4111-8111-111111111111');
INSERT INTO canone_learning.review_event(id,user_id,item_id,grade,basis,correct)
 VALUES('fd222222-2222-4222-8222-222222222222','fd111111-1111-4111-8111-111111111111','00000000-0000-4000-8000-000000000011','facil','sistema',true);
INSERT INTO canone_audit.audit_log(id,action,entity_type,row_hash)
 VALUES('fd333333-3333-4333-8333-333333333333','f1.synthetic','test',repeat('0',64));
DO $immutable$
DECLARE denied boolean;
BEGIN
 denied:=false;
 BEGIN UPDATE canone_learning.review_event SET grade='errei' WHERE id='fd222222-2222-4222-8222-222222222222';
 EXCEPTION WHEN SQLSTATE '23514' OR SQLSTATE '55000' OR SQLSTATE 'P0001' OR SQLSTATE '42501' THEN denied:=true; END;
 IF NOT denied THEN RAISE EXCEPTION 'F1_REVIEW_UPDATE_NOT_BLOCKED'; END IF;
 denied:=false;
 BEGIN DELETE FROM canone_learning.review_event WHERE id='fd222222-2222-4222-8222-222222222222';
 EXCEPTION WHEN SQLSTATE '23514' OR SQLSTATE '55000' OR SQLSTATE 'P0001' OR SQLSTATE '42501' THEN denied:=true; END;
 IF NOT denied THEN RAISE EXCEPTION 'F1_REVIEW_DELETE_NOT_BLOCKED'; END IF;
 denied:=false;
 BEGIN UPDATE canone_audit.audit_log SET action='tampered' WHERE id='fd333333-3333-4333-8333-333333333333';
 EXCEPTION WHEN SQLSTATE '23514' OR SQLSTATE '55000' OR SQLSTATE 'P0001' OR SQLSTATE '42501' THEN denied:=true; END;
 IF NOT denied THEN RAISE EXCEPTION 'F1_AUDIT_UPDATE_NOT_BLOCKED'; END IF;
 denied:=false;
 BEGIN DELETE FROM canone_audit.audit_log WHERE id='fd333333-3333-4333-8333-333333333333';
 EXCEPTION WHEN SQLSTATE '23514' OR SQLSTATE '55000' OR SQLSTATE 'P0001' OR SQLSTATE '42501' THEN denied:=true; END;
 IF NOT denied THEN RAISE EXCEPTION 'F1_AUDIT_DELETE_NOT_BLOCKED'; END IF;
 IF NOT EXISTS(SELECT 1 FROM canone_learning.review_event WHERE id='fd222222-2222-4222-8222-222222222222' AND grade='facil' AND correct) THEN RAISE EXCEPTION 'F1_REVIEW_ORIGINAL_LOST'; END IF;
 IF NOT EXISTS(SELECT 1 FROM canone_audit.audit_log WHERE id='fd333333-3333-4333-8333-333333333333' AND action='f1.synthetic') THEN RAISE EXCEPTION 'F1_AUDIT_ORIGINAL_LOST'; END IF;
 IF (SELECT count(*) FROM canone_audit.verify_chain())<>0 THEN RAISE EXCEPTION 'F1_CHAIN_AFTER_TAMPER'; END IF;
END $immutable$;
ROLLBACK;
SQL
echo PASS_F1_BATCH_REVIEW_AUDIT_IMMUTABILITY
# Macro B: complete restricted exam relation matrix and minimize sensitive owner grants.
pg <<'SQL'
BEGIN;
SET LOCAL search_path=pg_catalog;
DO $matrix$
DECLARE relation_name text; p oid; r text;
BEGIN
 FOREACH relation_name IN ARRAY ARRAY['canone_taxonomy.exam_track','canone_learning.exam_form','canone_learning.exam_form_item','canone_learning.item','canone_learning.answer_key','canone_learning.answer_key_entry','canone_identity.private_profile','canone_admin.support_access_grant','canone_audit.audit_log'] LOOP
 p:=to_regclass(relation_name);
 IF p IS NULL THEN RAISE EXCEPTION 'F1_MISSING_RELATION %',relation_name; END IF;
 FOREACH r IN ARRAY ARRAY['anon','authenticated'] LOOP
 IF has_any_column_privilege(r,p,'SELECT,INSERT,UPDATE,REFERENCES') OR has_table_privilege(r,p,'DELETE,TRUNCATE,TRIGGER') THEN RAISE EXCEPTION 'F1_PRIVATE_RELATION_EXPOSED % %',r,relation_name; END IF;
 END LOOP;
 END LOOP;
END $matrix$;
-- Candidate financial field allowlists. No permanent migration.
REVOKE SELECT ON canone_commerce.payment,canone_commerce.subscription,canone_commerce.entitlement FROM authenticated;
GRANT SELECT(id,user_id,amount_cents,currency,status,paid_at,created_at) ON canone_commerce.payment TO authenticated;
GRANT SELECT(id,user_id,plan_id,status,current_period_start,current_period_end,cancel_at_period_end,cancelled_at,trial_ends_at) ON canone_commerce.subscription TO authenticated;
GRANT SELECT(id,user_id,feature_key,source,granted_at,expires_at,revoked_at) ON canone_commerce.entitlement TO authenticated;
-- Requests must be created by trusted server until server-owned status/deadline derivation exists.
REVOKE INSERT ON canone_identity.data_request FROM authenticated;
DO $minimize$
BEGIN
 IF has_column_privilege('authenticated','canone_commerce.payment','raw_payload','SELECT')
 OR has_column_privilege('authenticated','canone_commerce.subscription','provider_ref','SELECT')
 OR has_column_privilege('authenticated','canone_commerce.entitlement','metadata','SELECT')
 OR has_any_column_privilege('authenticated','canone_identity.data_request','INSERT') THEN RAISE EXCEPTION 'F1_SENSITIVE_FIELD_BOUNDARY'; END IF;
 IF NOT has_column_privilege('authenticated','canone_commerce.payment','amount_cents','SELECT')
 OR NOT has_column_privilege('authenticated','canone_commerce.subscription','status','SELECT')
 OR NOT has_column_privilege('authenticated','canone_commerce.entitlement','feature_key','SELECT') THEN RAISE EXCEPTION 'F1_SAFE_PROJECTION_MISSING'; END IF;
END $minimize$;
ROLLBACK;
SQL
echo PASS_F1_MACRO_PRIVATE_RELATIONS_AND_MINIMIZATION
# Macro A1: project only the explicitly selected current version; never overwrite official exam items.
pg <<'SQL'
BEGIN;
SET LOCAL search_path=pg_catalog;
CREATE FUNCTION canone_editorial.sync_learning_projection_ci() RETURNS trigger
LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog AS $sync$
DECLARE p jsonb; k text; family_v text; item_v uuid; opts jsonb;
BEGIN
 IF NEW.current_version_id IS NULL THEN RETURN NEW; END IF;
 IF TG_OP='UPDATE' THEN IF NEW.current_version_id IS NOT DISTINCT FROM OLD.current_version_id THEN RETURN NEW; END IF; END IF;
 SELECT key,family INTO STRICT k,family_v FROM canone_editorial.content_type WHERE id=NEW.content_type_id;
 IF family_v<>'avaliacao' THEN RETURN NEW; END IF;
 SELECT payload INTO p FROM canone_editorial.content_item_version WHERE id=NEW.current_version_id AND content_item_id=NEW.id;
 IF NOT FOUND THEN RAISE EXCEPTION 'F1_VERSION_WRONG_OWNER' USING ERRCODE='23514'; END IF;
 SELECT id INTO item_v FROM canone_learning.item WHERE content_item_id=NEW.id;
 IF EXISTS(SELECT 1 FROM canone_learning.exam_form_item WHERE item_id=item_v) THEN RAISE EXCEPTION 'F1_OFFICIAL_ITEM_PROJECTION_HOLD' USING ERRCODE='23514'; END IF;
 opts:=p->'options';
 IF jsonb_typeof(opts) IS DISTINCT FROM 'array' OR jsonb_array_length(opts)<2 OR jsonb_array_length(opts)>5 THEN RAISE EXCEPTION 'F1_OPTIONS_SHAPE' USING ERRCODE='23514'; END IF;
 IF EXISTS(SELECT 1 FROM jsonb_array_elements(opts) v WHERE jsonb_typeof(v)<>'object' OR COALESCE(v->>'ordinal','') NOT IN ('A','B','C','D','E') OR COALESCE(btrim(v->>'body'),'')='' OR jsonb_typeof(v->'correct') IS DISTINCT FROM 'boolean') THEN RAISE EXCEPTION 'F1_OPTION_FIELDS' USING ERRCODE='23514'; END IF;
 IF (SELECT count(DISTINCT v->>'ordinal') FROM jsonb_array_elements(opts) v)<>jsonb_array_length(opts) OR (SELECT count(*) FROM jsonb_array_elements(opts) v WHERE (v->>'correct')::boolean)<>1 THEN RAISE EXCEPTION 'F1_OPTION_CARDINALITY' USING ERRCODE='23514'; END IF;
 INSERT INTO canone_learning.item(content_item_id,content_type_key,kind,difficulty)
 VALUES(NEW.id,k,COALESCE(p->>'kind','questao'),COALESCE((p->>'difficulty')::numeric,2))
 ON CONFLICT(content_item_id) DO UPDATE SET kind=EXCLUDED.kind,difficulty=EXCLUDED.difficulty,updated_at=now()
 RETURNING id INTO item_v;
 DELETE FROM canone_learning.item_option WHERE item_id=item_v;
 INSERT INTO canone_learning.item_option(item_id,ordinal,body,is_correct,ordinal_pos)
 SELECT item_v,v->>'ordinal',v->>'body',(v->>'correct')::boolean,n::integer FROM jsonb_array_elements(opts) WITH ORDINALITY AS a(v,n);
 RETURN NEW;
END $sync$;
CREATE FUNCTION canone_learning.require_correct_option_to_publish_ci() RETURNS trigger
LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog AS $pub$
BEGIN
 IF NEW.state='publicado' AND EXISTS(SELECT 1 FROM canone_editorial.content_type WHERE id=NEW.content_type_id AND family='avaliacao') THEN
 IF (SELECT count(*) FROM canone_learning.item i JOIN canone_learning.item_option o ON o.item_id=i.id WHERE i.content_item_id=NEW.id AND o.is_correct)<>1 THEN RAISE EXCEPTION 'F1_PUBLISH_REQUIRES_CORRECT_OPTION' USING ERRCODE='23514'; END IF;
 END IF;
 RETURN NEW;
END $pub$;
REVOKE ALL ON FUNCTION canone_editorial.sync_learning_projection_ci(),canone_learning.require_correct_option_to_publish_ci() FROM PUBLIC,anon,authenticated,service_role;
CREATE TRIGGER f1_ci_sync_current AFTER UPDATE OF current_version_id ON canone_editorial.content_item FOR EACH ROW EXECUTE FUNCTION canone_editorial.sync_learning_projection_ci();
CREATE TRIGGER f1_ci_publish_option BEFORE INSERT OR UPDATE OF state ON canone_editorial.content_item FOR EACH ROW EXECUTE FUNCTION canone_learning.require_correct_option_to_publish_ci();
INSERT INTO canone_editorial.content_type(id,key,label,family,requires_verification) VALUES('fe111111-1111-4111-8111-111111111111','f1-projection-test','Synthetic assessment','avaliacao',false);
INSERT INTO canone_editorial.content_type_version(id,content_type_id,version) VALUES('fe222222-2222-4222-8222-222222222222','fe111111-1111-4111-8111-111111111111',1);
INSERT INTO canone_editorial.content_item(id,content_type_id,content_type_version_id,key,state,title,updated_at) VALUES('fe333333-3333-4333-8333-333333333333','fe111111-1111-4111-8111-111111111111','fe222222-2222-4222-8222-222222222222','f1-projection-test','rascunho','Synthetic item','2000-01-01');
DO $negative$ BEGIN
 BEGIN UPDATE canone_editorial.content_item SET state='publicado' WHERE id='fe333333-3333-4333-8333-333333333333'; RAISE EXCEPTION 'F1_EMPTY_PUBLICATION_ALLOWED'; EXCEPTION WHEN check_violation THEN IF SQLERRM<>'F1_PUBLISH_REQUIRES_CORRECT_OPTION' THEN RAISE; END IF; END;
END $negative$;
INSERT INTO canone_editorial.content_item_version(id,content_item_id,version,payload) VALUES
 ('fe444444-4444-4444-8444-444444444444','fe333333-3333-4333-8333-333333333333',1,'{"kind":"questao","options":[{"ordinal":"A","body":"Synthetic A","correct":true},{"ordinal":"B","body":"Synthetic B","correct":false}]}'),
 ('fe555555-5555-4555-8555-555555555555','fe333333-3333-4333-8333-333333333333',2,'{"kind":"questao","options":[{"ordinal":"A","body":"Synthetic A","correct":true},{"ordinal":"B","body":"Synthetic B","correct":true}]}');
UPDATE canone_editorial.content_item SET current_version_id='fe444444-4444-4444-8444-444444444444' WHERE id='fe333333-3333-4333-8333-333333333333';
DO $check$ BEGIN
 BEGIN UPDATE canone_editorial.content_item SET current_version_id='fe555555-5555-4555-8555-555555555555' WHERE id='fe333333-3333-4333-8333-333333333333'; RAISE EXCEPTION 'F1_DOUBLE_CORRECT_ALLOWED'; EXCEPTION WHEN check_violation THEN IF SQLERRM<>'F1_OPTION_CARDINALITY' THEN RAISE; END IF; END;
 IF (SELECT count(*) FROM canone_learning.item i JOIN canone_learning.item_option o ON o.item_id=i.id WHERE i.content_item_id='fe333333-3333-4333-8333-333333333333' AND o.is_correct AND o.ordinal='A')<>1 THEN RAISE EXCEPTION 'F1_PROJECTION_LOST'; END IF;
END $check$;
UPDATE canone_editorial.content_item SET state='publicado' WHERE id='fe333333-3333-4333-8333-333333333333';
ROLLBACK;
SQL
echo PASS_F1_MACRO_EDITORIAL_CURRENT_VERSION_PROJECTION
# Unified A2/A3/B1/B2/C/D. All database changes are disposable.
pg <<'SQL'
BEGIN;
SET LOCAL search_path=pg_catalog;
-- A2: private projection for non-sealed synthetic forms, never client callable.
CREATE FUNCTION canone_learning.apply_answer_key_ci(p_form uuid,p_position integer) RETURNS void
LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog AS $apply$
DECLARE item_v uuid; letter_v text; annulled_v boolean; state_v text;
BEGIN
 SELECT f.item_id,c.state INTO STRICT item_v,state_v FROM canone_learning.exam_form_item f JOIN canone_learning.item i ON i.id=f.item_id JOIN canone_editorial.content_item c ON c.id=i.content_item_id WHERE f.exam_form_id=p_form AND f.ordinal=p_position;
 PERFORM pg_advisory_xact_lock(hashtextextended(item_v::text,0));
 IF EXISTS(SELECT 1 FROM canone_learning.exam_form_item WHERE item_id=item_v AND exam_form_id<>p_form) THEN RAISE EXCEPTION 'F1_SHARED_ITEM_HOLD' USING ERRCODE='23514'; END IF;
 SELECT e.correct_option,e.is_annulled INTO letter_v,annulled_v FROM canone_learning.answer_key_entry e WHERE e.ordinal=p_position AND e.answer_key_id=(SELECT id FROM canone_learning.answer_key WHERE exam_form_id=p_form ORDER BY (status='definitivo') DESC,created_at DESC,id LIMIT 1);
 IF NOT FOUND THEN RAISE EXCEPTION 'F1_KEY_ENTRY_MISSING' USING ERRCODE='23514'; END IF;
 IF annulled_v AND state_v='publicado' THEN RAISE EXCEPTION 'F1_PUBLISHED_ANNULMENT_HOLD' USING ERRCODE='23514'; END IF;
 IF NOT annulled_v AND NOT EXISTS(SELECT 1 FROM canone_learning.item_option WHERE item_id=item_v AND ordinal=letter_v) THEN RAISE EXCEPTION 'F1_KEY_OPTION_MISSING' USING ERRCODE='23514'; END IF;
 UPDATE canone_learning.item_option SET is_correct=false WHERE item_id=item_v AND is_correct;
 IF NOT annulled_v THEN UPDATE canone_learning.item_option SET is_correct=true WHERE item_id=item_v AND ordinal=letter_v; END IF;
END $apply$;
CREATE FUNCTION canone_learning.project_answer_key_entry_ci() RETURNS trigger
LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog AS $project$
BEGIN
 PERFORM canone_learning.apply_answer_key_ci((SELECT exam_form_id FROM canone_learning.answer_key WHERE id=NEW.answer_key_id),NEW.ordinal);
 RETURN NEW;
END $project$;
REVOKE ALL ON FUNCTION canone_learning.apply_answer_key_ci(uuid,integer),canone_learning.project_answer_key_entry_ci() FROM PUBLIC,anon,authenticated,service_role;
CREATE TRIGGER f1_ci_project_key_entry AFTER INSERT OR UPDATE ON canone_learning.answer_key_entry FOR EACH ROW EXECUTE FUNCTION canone_learning.project_answer_key_entry_ci();
-- A3: bounded validation of incoming synthetic corpus; no licensed source ingestion.
CREATE FUNCTION canone_ops.validate_corpus_form_ci(p jsonb) RETURNS integer
LANGUAGE plpgsql IMMUTABLE SECURITY INVOKER SET search_path=pg_catalog AS $corpus$
DECLARE n integer; v jsonb;
BEGIN
 IF jsonb_typeof(p) IS DISTINCT FROM 'object' OR COALESCE(p->>'id','')='' OR COALESCE(p->>'tipo_prova','') !~ '^T[0-9]{2}$' OR jsonb_typeof(p->'questoes') IS DISTINCT FROM 'array' THEN RAISE EXCEPTION 'F1_CORPUS_SHAPE' USING ERRCODE='22023'; END IF;
 n:=jsonb_array_length(p->'questoes');
 IF n NOT BETWEEN 1 AND 100 THEN RAISE EXCEPTION 'F1_CORPUS_COUNT' USING ERRCODE='22023'; END IF;
 FOR v IN SELECT value FROM jsonb_array_elements(p->'questoes') LOOP
 IF jsonb_typeof(v) IS DISTINCT FROM 'object' OR COALESCE(v->>'ordinal','') !~ '^[1-9][0-9]{0,2}$' THEN RAISE EXCEPTION 'F1_CORPUS_ORDINAL' USING ERRCODE='22023'; END IF;
 END LOOP;
 IF (SELECT count(DISTINCT (value->>'ordinal')::int) FROM jsonb_array_elements(p->'questoes'))<>n OR EXISTS(SELECT 1 FROM jsonb_array_elements(p->'questoes') WHERE (value->>'ordinal')::int>n) THEN RAISE EXCEPTION 'F1_CORPUS_SEQUENCE' USING ERRCODE='22023'; END IF;
 RETURN n;
END $corpus$;
REVOKE ALL ON FUNCTION canone_ops.validate_corpus_form_ci(jsonb) FROM PUBLIC,anon,authenticated,service_role;
DO $corpus_test$ BEGIN
 IF canone_ops.validate_corpus_form_ci('{"id":"synthetic","tipo_prova":"T01","questoes":[{"ordinal":1},{"ordinal":2}]}')<>2 THEN RAISE EXCEPTION 'F1_CORPUS_POSITIVE'; END IF;
 BEGIN PERFORM canone_ops.validate_corpus_form_ci('{"id":"synthetic","tipo_prova":"T01","questoes":[{"ordinal":1},{"ordinal":1}]}'); RAISE EXCEPTION 'F1_DUPLICATE_CORPUS_ACCEPTED'; EXCEPTION WHEN invalid_parameter_value THEN IF SQLERRM<>'F1_CORPUS_SEQUENCE' THEN RAISE; END IF; END;
END $corpus_test$;
INSERT INTO canone_taxonomy.exam_edition(id,code,label,edition_number,year,application_date,question_count,passing_score,status) VALUES('ac111111-1111-4111-8111-111111111111','f1-unified-ci','Synthetic edition',1,2026,'2026-01-01',1,1,'realizada');
INSERT INTO canone_taxonomy.exam_track(id,exam_edition_id,track_code,label,question_count,passing_score) VALUES('ac222222-2222-4222-8222-222222222222','ac111111-1111-4111-8111-111111111111','suficiencia','Synthetic track',1,1);
INSERT INTO canone_editorial.source(id,key,kind,title) VALUES('ac333333-3333-4333-8333-333333333333','f1-unified-ci','interno','Synthetic evidence');
INSERT INTO canone_learning.exam_form(id,exam_track_id,form_code,form_label) VALUES('ac444444-4444-4444-8444-444444444444','ac222222-2222-4222-8222-222222222222','T01','Synthetic form');
INSERT INTO canone_learning.item_option(item_id,ordinal,body,is_correct,ordinal_pos) VALUES('00000000-0000-4000-8000-000000000013','A','Synthetic A',true,1),('00000000-0000-4000-8000-000000000013','B','Synthetic B',false,2);
INSERT INTO canone_learning.exam_form_item(exam_form_id,ordinal,item_id) VALUES('ac444444-4444-4444-8444-444444444444',1,'00000000-0000-4000-8000-000000000013');
INSERT INTO canone_learning.answer_key(id,exam_form_id,status,source_id) VALUES('ac555555-5555-4555-8555-555555555555','ac444444-4444-4444-8444-444444444444','preliminar','ac333333-3333-4333-8333-333333333333');
INSERT INTO canone_learning.answer_key_entry(answer_key_id,ordinal,correct_option,is_annulled) VALUES('ac555555-5555-4555-8555-555555555555',1,'B',false);
DO $projection_test$ BEGIN
 IF (SELECT count(*) FROM canone_learning.item_option WHERE item_id='00000000-0000-4000-8000-000000000013' AND is_correct AND ordinal='B')<>1 OR (SELECT count(*) FROM canone_learning.item_option WHERE item_id='00000000-0000-4000-8000-000000000013' AND is_correct)<>1 THEN RAISE EXCEPTION 'F1_KEY_PROJECTION_FAILED'; END IF;
END $projection_test$;
-- B1: catalog report rather than pretending a privileged test owner is production-safe.
CREATE FUNCTION canone_ops.system_reach_ci() RETURNS TABLE(signature text,owner_name text,owner_super boolean,owner_bypass boolean)
LANGUAGE sql STABLE SECURITY INVOKER SET search_path=pg_catalog AS $reach$
 SELECT p.oid::regprocedure::text,r.rolname::text,r.rolsuper,r.rolbypassrls FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace JOIN pg_roles r ON r.oid=p.proowner WHERE p.prosecdef AND n.nspname LIKE 'canone!_%' ESCAPE '!'
$reach$;
CREATE FUNCTION canone_ops.schema_usage_ci(p_role text) RETURNS TABLE(schema_name text,has_usage boolean)
LANGUAGE sql STABLE SECURITY INVOKER SET search_path=pg_catalog AS $usage$
 SELECT nspname::text,has_schema_privilege(p_role,oid,'USAGE') FROM pg_namespace WHERE nspname LIKE 'canone!_%' ESCAPE '!'
$usage$;
REVOKE ALL ON FUNCTION canone_ops.system_reach_ci(),canone_ops.schema_usage_ci(text) FROM PUBLIC,anon,authenticated,service_role;
DO $privileges$ DECLARE n integer;
BEGIN
 SELECT count(*) INTO n FROM canone_ops.system_reach_ci();
 IF n=0 THEN RAISE EXCEPTION 'F1_SYSTEM_REACH_EMPTY'; END IF;
 IF NOT EXISTS(SELECT 1 FROM canone_ops.schema_usage_ci('authenticated') WHERE schema_name='canone_identity' AND has_usage) THEN RAISE EXCEPTION 'F1_IDENTITY_USAGE_MISSING'; END IF;
 RAISE NOTICE 'F1_DEFINER_OWNERS_REQUIRING_REVIEW %',(SELECT count(*) FROM canone_ops.system_reach_ci() WHERE owner_super OR owner_bypass);
END $privileges$;
-- B2: direct account and admin-wide writes remain denied; positive admin API is separate.
DO $rls_remaining$
DECLARE r text; t text;
BEGIN
 FOREACH r IN ARRAY ARRAY['anon','authenticated'] LOOP
 FOREACH t IN ARRAY ARRAY['canone_identity.private_profile','canone_taxonomy.subtopic','canone_learning.mastery','canone_commerce.subscription','canone_learning.review_event'] LOOP
 IF has_any_column_privilege(r,t,'UPDATE,INSERT,REFERENCES') OR has_table_privilege(r,t,'DELETE,TRUNCATE,TRIGGER') THEN RAISE EXCEPTION 'F1_ADMIN_WIDE_WRITE % %',r,t; END IF;
 END LOOP;
 END LOOP;
END $rls_remaining$;
-- C: full rollback, D: no closure without independent evidence.
ROLLBACK;
SQL
echo PASS_F1_UNIFIED_PROJECTION_CORPUS_PREFLIGHT_PRIVILEGES
# B1: strict versioned synthetic corpus boundary; no source publication.
pg <<'SQL'
BEGIN;
SET LOCAL search_path=pg_catalog;
CREATE FUNCTION canone_ops.validate_corpus_v1_ci(p jsonb) RETURNS integer
LANGUAGE plpgsql IMMUTABLE SECURITY INVOKER SET search_path=pg_catalog AS $v$
DECLARE q jsonb; opts jsonb; n integer; ord integer; seen integer[]:=ARRAY[]::integer[]; k text; val jsonb;
BEGIN
 IF jsonb_typeof(p) IS DISTINCT FROM 'object' OR p->>'schema_version' IS DISTINCT FROM '1' OR p->>'scope' IS DISTINCT FROM 'synthetic_ci' OR COALESCE(p->>'id','') !~ '^[a-zA-Z0-9_-]{1,120}$' OR COALESCE(p->>'ano','') !~ '^(19|20)[0-9]{2}$' OR COALESCE(p->>'edicao','') !~ '^[1-9][0-9]?$' OR COALESCE(p->>'tipo_prova','') !~ '^T[0-9]{2}$' OR COALESCE(p->>'exam_type','') !~ '^[A-Za-z0-9_-]{1,40}$' OR COALESCE(btrim(p->>'banca'),'')='' OR COALESCE(p->>'gabarito_type','') NOT IN ('definitive','preliminary') OR jsonb_typeof(p->'questoes') IS DISTINCT FROM 'array' OR COALESCE(p->>'source_sha256','') !~ '^[a-f0-9]{64}$' OR p->>'rights_status' IS DISTINCT FROM 'synthetic_only' THEN
 RAISE EXCEPTION 'B1_INVALID_ENVELOPE' USING ERRCODE='22023';
 END IF;
 n:=jsonb_array_length(p->'questoes');
 IF n NOT BETWEEN 1 AND 100 OR octet_length(p::text)>2000000 THEN RAISE EXCEPTION 'B1_SIZE' USING ERRCODE='22023'; END IF;
 FOR q IN SELECT value FROM jsonb_array_elements(p->'questoes') LOOP
 IF jsonb_typeof(q) IS DISTINCT FROM 'object' OR COALESCE(q->>'numero','') !~ '^[1-9][0-9]{0,2}$' OR jsonb_typeof(q->'enunciado') IS DISTINCT FROM 'string' OR COALESCE(btrim(q->>'enunciado'),'')='' OR jsonb_typeof(q->'alternativas') IS DISTINCT FROM 'object' OR NOT(q ? 'gabarito') THEN RAISE EXCEPTION 'B1_QUESTION_SHAPE' USING ERRCODE='22023'; END IF;
 ord:=(q->>'numero')::integer;
 IF ord>n OR ord=ANY(seen) THEN RAISE EXCEPTION 'B1_ORDINAL' USING ERRCODE='22023'; END IF;
 seen:=array_append(seen,ord);
 opts:=q->'alternativas';
 IF (SELECT count(*) FROM jsonb_object_keys(opts)) NOT BETWEEN 2 AND 5 THEN RAISE EXCEPTION 'B1_OPTIONS_COUNT' USING ERRCODE='22023'; END IF;
 FOR k,val IN SELECT key,value FROM jsonb_each(opts) LOOP
 IF k !~ '^[A-E]$' OR jsonb_typeof(val) IS DISTINCT FROM 'string' OR btrim(val#>>'{}')='' THEN RAISE EXCEPTION 'B1_OPTION' USING ERRCODE='22023'; END IF;
 END LOOP;
 -- Missing/blank answer never implies annulment; require explicit marker.
 IF q->>'gabarito' IS NULL OR (q->>'gabarito'<>'*' AND NOT(opts ? (q->>'gabarito'))) THEN RAISE EXCEPTION 'B1_ANSWER' USING ERRCODE='22023'; END IF;
 END LOOP;
 RETURN n;
END $v$;
REVOKE ALL ON FUNCTION canone_ops.validate_corpus_v1_ci(jsonb) FROM PUBLIC,anon,authenticated,service_role;
DO $test$
DECLARE p jsonb; bad jsonb; n integer:=0;
BEGIN
 p:=jsonb_build_object('schema_version',1,'scope','synthetic_ci','id','b1-ci','ano',2026,'edicao',1,'tipo_prova','T01','exam_type','Suf','banca','Synthetic','gabarito_type','definitive','source_sha256',repeat('a',64),'rights_status','synthetic_only','questoes',jsonb_build_array(jsonb_build_object('numero',1,'enunciado','Synthetic question','alternativas',jsonb_build_object('A','One','B','Two'),'gabarito','A')));
 IF canone_ops.validate_corpus_v1_ci(p)<>1 OR canone_ops.validate_corpus_v1_ci(jsonb_set(p,'{questoes,0,gabarito}','"*"'))<>1 THEN RAISE EXCEPTION 'B1_VALID_REJECTED'; END IF;
 FOR bad IN SELECT x FROM unnest(ARRAY[p-'source_sha256',p-'rights_status',jsonb_set(p,'{scope}','"real"'),jsonb_set(p,'{questoes,0,numero}','2'),jsonb_set(p,'{questoes,0,enunciado}','" "'),jsonb_set(p,'{questoes,0,gabarito}','"Z"'),jsonb_set(p,'{questoes,0,gabarito}','null'),jsonb_set(p,'{questoes,0,alternativas}','{"A":"One","Z":"Two"}'),jsonb_set(p,'{questoes}', '[]'),p || jsonb_build_object('questoes',(p->'questoes')||(p->'questoes'))]) AS u(x) LOOP
 BEGIN PERFORM canone_ops.validate_corpus_v1_ci(bad); RAISE EXCEPTION 'B1_INVALID_ACCEPTED'; EXCEPTION WHEN SQLSTATE '22023' THEN n:=n+1; END;
 END LOOP;
 IF n<>10 THEN RAISE EXCEPTION 'B1_NEGATIVE_COUNT'; END IF;
END $test$;
-- B2: isolated intake, no publication or domain mutations.
CREATE SCHEMA canone_intake_ci;
REVOKE ALL ON SCHEMA canone_intake_ci FROM PUBLIC,anon,authenticated,service_role;
CREATE TABLE canone_intake_ci.corpus_batch(
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 source_key text NOT NULL CHECK(length(source_key) BETWEEN 1 AND 120),
 source_sha256 text NOT NULL CHECK(source_sha256 ~ '^[a-f0-9]{64}$'),
 payload jsonb NOT NULL CHECK(jsonb_typeof(payload)='object'),
 state text NOT NULL DEFAULT 'quarantine' CHECK(state IN ('quarantine','validated','rejected')),
 rejection_code text,
 created_at timestamptz NOT NULL DEFAULT now(),
 CHECK((state='rejected')=(rejection_code IS NOT NULL)),
 UNIQUE(source_key,source_sha256)
);
ALTER TABLE canone_intake_ci.corpus_batch ENABLE ROW LEVEL SECURITY;
ALTER TABLE canone_intake_ci.corpus_batch FORCE ROW LEVEL SECURITY;
REVOKE ALL ON canone_intake_ci.corpus_batch FROM PUBLIC,anon,authenticated,service_role;
CREATE ROLE canone_intake_owner_ci NOLOGIN NOINHERIT NOSUPERUSER NOBYPASSRLS NOCREATEDB NOCREATEROLE NOREPLICATION;
GRANT USAGE ON SCHEMA canone_intake_ci,canone_ops TO canone_intake_owner_ci;
GRANT EXECUTE ON FUNCTION canone_ops.validate_corpus_v1_ci(jsonb) TO canone_intake_owner_ci;
GRANT INSERT(source_key,source_sha256,payload),SELECT(id,source_key,source_sha256,payload,state,rejection_code),UPDATE(state,rejection_code) ON canone_intake_ci.corpus_batch TO canone_intake_owner_ci;
CREATE POLICY b2_intake_insert ON canone_intake_ci.corpus_batch FOR INSERT TO canone_intake_owner_ci WITH CHECK(state='quarantine' AND rejection_code IS NULL);
CREATE POLICY b2_intake_read ON canone_intake_ci.corpus_batch FOR SELECT TO canone_intake_owner_ci USING(true);
CREATE POLICY b2_intake_transition ON canone_intake_ci.corpus_batch FOR UPDATE TO canone_intake_owner_ci USING(state='quarantine') WITH CHECK(state IN ('validated','rejected'));
CREATE FUNCTION canone_ops.stage_corpus_ci(p jsonb) RETURNS uuid LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog AS $stage$
DECLARE v_id uuid; v_error text;
BEGIN
 IF jsonb_typeof(p) IS DISTINCT FROM 'object' OR COALESCE(p->>'id','') !~ '^[a-zA-Z0-9_-]{1,120}$' OR COALESCE(p->>'source_sha256','') !~ '^[a-f0-9]{64}$' OR octet_length(p::text)>2000000 THEN RAISE EXCEPTION 'B2_UNSAFE_ENVELOPE' USING ERRCODE='22023'; END IF;
 INSERT INTO canone_intake_ci.corpus_batch(source_key,source_sha256,payload) VALUES(p->>'id',p->>'source_sha256',p) RETURNING id INTO v_id;
 BEGIN
 PERFORM canone_ops.validate_corpus_v1_ci(p);
 EXCEPTION WHEN SQLSTATE '22023' THEN GET STACKED DIAGNOSTICS v_error=MESSAGE_TEXT;
 END;
 UPDATE canone_intake_ci.corpus_batch SET state=CASE WHEN v_error IS NULL THEN 'validated' ELSE 'rejected' END,rejection_code=v_error WHERE id=v_id;
 RETURN v_id;
END $stage$;
REVOKE ALL ON FUNCTION canone_ops.stage_corpus_ci(jsonb) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION canone_ops.stage_corpus_ci(jsonb) TO canone_intake_owner_ci;
SET LOCAL ROLE canone_intake_owner_ci;
DO $b2$
DECLARE p jsonb; good uuid; bad uuid;
BEGIN
 p:=jsonb_build_object('schema_version',1,'scope','synthetic_ci','id','b2-good','ano',2026,'edicao',1,'tipo_prova','T01','exam_type','Suf','banca','Synthetic','gabarito_type','definitive','source_sha256',repeat('b',64),'rights_status','synthetic_only','questoes',jsonb_build_array(jsonb_build_object('numero',1,'enunciado','Synthetic question','alternativas',jsonb_build_object('A','One','B','Two'),'gabarito','A')));
 good:=canone_ops.stage_corpus_ci(p);
 bad:=canone_ops.stage_corpus_ci(jsonb_set(jsonb_set(p,'{id}','"b2-bad"'),'{questoes,0,gabarito}','null'));
 IF NOT EXISTS(SELECT 1 FROM canone_intake_ci.corpus_batch WHERE id=good AND state='validated' AND rejection_code IS NULL) OR NOT EXISTS(SELECT 1 FROM canone_intake_ci.corpus_batch WHERE id=bad AND state='rejected' AND rejection_code='B1_ANSWER') THEN RAISE EXCEPTION 'B2_STATE_WRONG'; END IF;
 BEGIN PERFORM canone_ops.stage_corpus_ci(p-'source_sha256'); RAISE EXCEPTION 'B2_UNSAFE_ACCEPTED'; EXCEPTION WHEN SQLSTATE '22023' THEN NULL; END;
 UPDATE canone_intake_ci.corpus_batch SET state='validated',rejection_code=NULL WHERE id=bad;
 IF FOUND THEN RAISE EXCEPTION 'B2_REJECTED_REOPENED'; END IF;
END $b2$;
RESET ROLE;
DO $b2_acl$
DECLARE r text;
BEGIN
 FOREACH r IN ARRAY ARRAY['anon','authenticated','service_role'] LOOP
 IF has_schema_privilege(r,'canone_intake_ci','USAGE') OR has_any_column_privilege(r,'canone_intake_ci.corpus_batch','SELECT,INSERT,UPDATE') OR has_function_privilege(r,'canone_ops.stage_corpus_ci(jsonb)','EXECUTE') OR pg_has_role(r,'canone_intake_owner_ci','MEMBER') THEN RAISE EXCEPTION 'B2_EXPOSED %',r; END IF;
 END LOOP;
 IF EXISTS(SELECT 1 FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace WHERE n.nspname IN ('canone_learning','canone_editorial','canone_taxonomy') AND c.relkind IN ('r','p') AND (has_any_column_privilege('canone_intake_owner_ci',c.oid,'INSERT,UPDATE') OR has_table_privilege('canone_intake_owner_ci',c.oid,'DELETE,TRUNCATE'))) THEN RAISE EXCEPTION 'B2_DOMAIN_WRITE'; END IF;
END $b2_acl$;
-- B3-B8: atomic synthetic import into actual domain relations, not publication.
RESET ROLE;
CREATE TABLE canone_intake_ci.import_receipt(
 batch_id uuid PRIMARY KEY REFERENCES canone_intake_ci.corpus_batch(id),
 source_key text NOT NULL UNIQUE,
 payload jsonb NOT NULL,
 form_id uuid NOT NULL UNIQUE REFERENCES canone_learning.exam_form(id)
);
ALTER TABLE canone_intake_ci.import_receipt ENABLE ROW LEVEL SECURITY;
ALTER TABLE canone_intake_ci.import_receipt FORCE ROW LEVEL SECURITY;
REVOKE ALL ON canone_intake_ci.import_receipt FROM PUBLIC,anon,authenticated,service_role;
CREATE FUNCTION canone_ops.import_corpus_v1_ci(p_batch uuid) RETURNS uuid
LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog AS $import$
DECLARE b canone_intake_ci.corpus_batch%ROWTYPE; old canone_intake_ci.import_receipt%ROWTYPE;
 src uuid; ed uuid; tr uuid; fm uuid; ct uuid; cv uuid; ci uuid; ver uuid; it uuid; ak uuid;
 q jsonb; k text; body text; n integer; ord integer;
BEGIN
 SELECT * INTO STRICT b FROM canone_intake_ci.corpus_batch WHERE id=p_batch;
 IF b.state<>'validated' THEN RAISE EXCEPTION 'B3_NOT_VALIDATED' USING ERRCODE='22023'; END IF;
 n:=canone_ops.validate_corpus_v1_ci(b.payload);
 IF b.payload->>'id' IS DISTINCT FROM b.source_key OR b.payload->>'source_sha256' IS DISTINCT FROM b.source_sha256 THEN RAISE EXCEPTION 'B8_PROVENANCE_MISMATCH' USING ERRCODE='22023'; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended(b.source_key,0));
 SELECT * INTO old FROM canone_intake_ci.import_receipt WHERE source_key=b.source_key;
 IF FOUND THEN
 IF old.payload IS DISTINCT FROM b.payload THEN RAISE EXCEPTION 'B4_PAYLOAD_CONFLICT' USING ERRCODE='23505'; END IF;
 RETURN old.form_id;
 END IF;
 INSERT INTO canone_editorial.source(key,kind,title,content_sha256,notes) VALUES('ci-import-'||b.source_key,'interno','Synthetic CI source',b.source_sha256,'Synthetic only; no publication rights') RETURNING id INTO src;
 INSERT INTO canone_taxonomy.exam_edition(code,label,edition_number,year,application_date,question_count,passing_score,status) VALUES('ci-import-'||b.source_key,'Synthetic CI edition',(b.payload->>'edicao')::int,(b.payload->>'ano')::int,make_date((b.payload->>'ano')::int,1,1),n,1,'realizada') RETURNING id INTO ed;
 INSERT INTO canone_taxonomy.exam_track(exam_edition_id,track_code,specialty_code,label,question_count,passing_score) VALUES(ed,CASE WHEN lower(b.payload->>'exam_type')='suf' THEN 'suficiencia' ELSE 'eqt' END,CASE WHEN lower(b.payload->>'exam_type')='suf' THEN NULL ELSE upper(b.payload->>'exam_type') END,'Synthetic CI track',n,NULL) RETURNING id INTO tr;
 INSERT INTO canone_learning.exam_form(exam_track_id,form_code,form_label,source_id) VALUES(tr,b.payload->>'tipo_prova','Synthetic CI form',src) RETURNING id INTO fm;
 INSERT INTO canone_editorial.content_type(key,label,family,requires_verification) VALUES('ci-import-'||b.source_key,'Synthetic CI questions','avaliacao',false) RETURNING id INTO ct;
 INSERT INTO canone_editorial.content_type_version(content_type_id,version) VALUES(ct,1) RETURNING id INTO cv;
 FOR q IN SELECT value FROM jsonb_array_elements(b.payload->'questoes') ORDER BY (value->>'numero')::int LOOP
 ord:=(q->>'numero')::int;
 INSERT INTO canone_editorial.content_item(content_type_id,content_type_version_id,key,state,title) VALUES(ct,cv,b.source_key||'-'||ord,'rascunho',q->>'enunciado') RETURNING id INTO ci;
 INSERT INTO canone_editorial.content_item_version(content_item_id,version,payload) VALUES(ci,1,q) RETURNING id INTO ver;
 UPDATE canone_editorial.content_item SET current_version_id=ver WHERE id=ci;
 INSERT INTO canone_learning.item(content_item_id,content_type_key,kind) VALUES(ci,'ci-import-'||b.source_key,'questao') RETURNING id INTO it;
 FOR k,body IN SELECT key,value FROM jsonb_each_text(q->'alternativas') LOOP
 INSERT INTO canone_learning.item_option(item_id,ordinal,body,is_correct,ordinal_pos) VALUES(it,k,body,k=q->>'gabarito',ascii(k)-64);
 END LOOP;
 INSERT INTO canone_learning.exam_form_item(exam_form_id,ordinal,item_id) VALUES(fm,ord,it);
 END LOOP;
 -- Keep the synthetic key preliminary regardless of requested status: no release.
 INSERT INTO canone_learning.answer_key(exam_form_id,status,source_id,extraction) VALUES(fm,'preliminar',src,jsonb_build_object('scope','synthetic_ci','requested_status',b.payload->>'gabarito_type')) RETURNING id INTO ak;
 FOR q IN SELECT value FROM jsonb_array_elements(b.payload->'questoes') LOOP
 INSERT INTO canone_learning.answer_key_entry(answer_key_id,ordinal,correct_option,is_annulled) VALUES(ak,(q->>'numero')::int,NULLIF(q->>'gabarito','*'),q->>'gabarito'='*');
 END LOOP;
 INSERT INTO canone_intake_ci.import_receipt VALUES(p_batch,b.source_key,b.payload,fm);
 RETURN fm;
END $import$;
REVOKE ALL ON FUNCTION canone_ops.import_corpus_v1_ci(uuid) FROM PUBLIC,anon,authenticated,service_role;
DO $b_integrated$
DECLARE b uuid; fm uuid; other uuid; p jsonb; rejected uuid; n integer;
BEGIN
 SELECT id,payload INTO STRICT b,p FROM canone_intake_ci.corpus_batch WHERE source_key='b2-good';
 SELECT id INTO STRICT rejected FROM canone_intake_ci.corpus_batch WHERE source_key='b2-bad';
 fm:=canone_ops.import_corpus_v1_ci(b);
 IF fm IS NULL OR fm IS DISTINCT FROM canone_ops.import_corpus_v1_ci(b) THEN RAISE EXCEPTION 'B4_REPLAY_FAILED'; END IF;
 IF (SELECT count(*) FROM canone_learning.exam_form_item WHERE exam_form_id=fm)<>1 OR (SELECT count(*) FROM canone_learning.answer_key_entry e JOIN canone_learning.answer_key k ON k.id=e.answer_key_id WHERE k.exam_form_id=fm AND k.status='preliminar')<>1 THEN RAISE EXCEPTION 'B5_DOMAIN_CARDINALITY'; END IF;
 IF EXISTS(SELECT 1 FROM canone_learning.exam_form_item fi JOIN canone_learning.item i ON i.id=fi.item_id JOIN canone_editorial.content_item c ON c.id=i.content_item_id WHERE fi.exam_form_id=fm AND c.state<>'rascunho') THEN RAISE EXCEPTION 'B8_PUBLISHED'; END IF;
 BEGIN PERFORM canone_ops.import_corpus_v1_ci(rejected); RAISE EXCEPTION 'B3_REJECTED_IMPORTED'; EXCEPTION WHEN SQLSTATE '22023' THEN NULL; END;
 INSERT INTO canone_intake_ci.corpus_batch(source_key,source_sha256,payload,state) VALUES('b2-good',repeat('c',64),jsonb_set(p,'{source_sha256}',to_jsonb(repeat('c',64))),'validated') RETURNING id INTO other;
 BEGIN PERFORM canone_ops.import_corpus_v1_ci(other); RAISE EXCEPTION 'B4_CONFLICT_ACCEPTED'; EXCEPTION WHEN unique_violation THEN IF SQLERRM<>'B4_PAYLOAD_CONFLICT' THEN RAISE; END IF; END;
 -- Inject a failure after domain writes and verify subtransaction rollback.
 INSERT INTO canone_intake_ci.corpus_batch(source_key,source_sha256,payload,state) VALUES('b7-fail',repeat('b',64),jsonb_set(p,'{id}','"b7-fail"'),'validated') RETURNING id INTO other;
 BEGIN
 PERFORM canone_ops.import_corpus_v1_ci(other);
 RAISE EXCEPTION 'B7_INJECTED' USING ERRCODE='P0002';
 EXCEPTION WHEN SQLSTATE 'P0002' THEN NULL;
 END;
 IF EXISTS(SELECT 1 FROM canone_editorial.source WHERE key='ci-import-b7-fail') OR EXISTS(SELECT 1 FROM canone_intake_ci.import_receipt WHERE batch_id=other) THEN RAISE EXCEPTION 'B7_RESIDUE'; END IF;
 IF (SELECT count(*) FROM canone_intake_ci.import_receipt)<>1 THEN RAISE EXCEPTION 'B4_RECEIPT_COUNT'; END IF;
END $b_integrated$;
-- B8: bind actual input bytes to the parsed synthetic envelope; detached digest avoids self-reference.
CREATE FUNCTION canone_ops.verify_corpus_bytes_ci(p_raw bytea,p_sha text) RETURNS jsonb
LANGUAGE plpgsql IMMUTABLE SECURITY INVOKER SET search_path=pg_catalog AS $verify$
DECLARE p jsonb;
BEGIN
 IF p_raw IS NULL OR octet_length(p_raw)>2000000 OR COALESCE(p_sha,'') !~ '^[a-f0-9]{64}$' OR encode(sha256(p_raw),'hex') IS DISTINCT FROM p_sha THEN RAISE EXCEPTION 'B8_SOURCE_HASH_MISMATCH' USING ERRCODE='22023'; END IF;
 p:=convert_from(p_raw,'UTF8')::jsonb;
 IF jsonb_typeof(p) IS DISTINCT FROM 'object' OR p ? 'source_sha256' THEN RAISE EXCEPTION 'B8_SOURCE_ENVELOPE' USING ERRCODE='22023'; END IF;
 p:=p||jsonb_build_object('source_sha256',p_sha);
 PERFORM canone_ops.validate_corpus_v1_ci(p);
 RETURN p;
END $verify$;
REVOKE ALL ON FUNCTION canone_ops.verify_corpus_bytes_ci(bytea,text) FROM PUBLIC,anon,authenticated,service_role;
DO $b8_hash$
DECLARE raw bytea; actual text; p jsonb; b uuid; fm uuid;
BEGIN
 SELECT payload-'source_sha256' INTO STRICT p FROM canone_intake_ci.corpus_batch WHERE source_key='b2-good' AND source_sha256=repeat('b',64) AND state='validated';
 p:=jsonb_set(p,'{id}','"b8-verified"');
 raw:=convert_to(p::text,'UTF8');
 actual:=encode(sha256(raw),'hex');
 p:=canone_ops.verify_corpus_bytes_ci(raw,actual);
 b:=canone_ops.stage_corpus_ci(p);
 fm:=canone_ops.import_corpus_v1_ci(b);
 IF NOT EXISTS(SELECT 1 FROM canone_learning.exam_form f JOIN canone_editorial.source src ON src.id=f.source_id WHERE f.id=fm AND src.content_sha256=actual) THEN RAISE EXCEPTION 'B8_HASH_LINEAGE'; END IF;
 BEGIN PERFORM canone_ops.verify_corpus_bytes_ci(raw||convert_to(' ','UTF8'),actual); RAISE EXCEPTION 'B8_MUTATED_ACCEPTED'; EXCEPTION WHEN SQLSTATE '22023' THEN IF SQLERRM<>'B8_SOURCE_HASH_MISMATCH' THEN RAISE; END IF; END;
END $b8_hash$;
-- B5: exercise the real receipt FK with a nonexistent form; no fabricated success.
DO $b5_fk$
DECLARE b uuid; p jsonb;
BEGIN
 SELECT id,payload INTO STRICT b,p FROM canone_intake_ci.corpus_batch WHERE source_key='b2-bad';
 BEGIN
 INSERT INTO canone_intake_ci.import_receipt(batch_id,source_key,payload,form_id) VALUES(b,'b5-invalid-fk',p,'ffffffff-ffff-4fff-8fff-ffffffffffff');
 RAISE EXCEPTION 'B5_INVALID_FK_ACCEPTED';
 EXCEPTION WHEN foreign_key_violation THEN NULL;
 END;
 IF EXISTS(SELECT 1 FROM canone_intake_ci.import_receipt WHERE source_key='b5-invalid-fk') THEN RAISE EXCEPTION 'B5_INVALID_FK_RESIDUE'; END IF;
END $b5_fk$;
-- B9/B10: deny application roles and record experimental scope only.
DO $b_audit$ DECLARE r text; BEGIN
 FOREACH r IN ARRAY ARRAY['anon','authenticated','service_role'] LOOP
 IF has_function_privilege(r,'canone_ops.import_corpus_v1_ci(uuid)','EXECUTE') OR has_any_column_privilege(r,'canone_intake_ci.import_receipt','SELECT,INSERT,UPDATE') THEN RAISE EXCEPTION 'B10_IMPORT_EXPOSED %',r; END IF;
 END LOOP;
END $b_audit$;
ROLLBACK;
SQL
echo PASS_F1_B1_CORPUS_CONTRACT positives=2 negatives=10
[[ "$(db "SELECT count(*) FROM pg_namespace WHERE nspname='canone_intake_ci';")" == 0 ]] || { echo FAIL_B2_SCHEMA_RESIDUE;exit 1; }
[[ "$(db "SELECT count(*) FROM pg_roles WHERE rolname='canone_intake_owner_ci';")" == 0 ]] || { echo FAIL_B2_ROLE_RESIDUE;exit 1; }
echo PASS_F1_B2_QUARANTINE_ISOLATION
[[ "$(db "SELECT count(*) FROM canone_editorial.source WHERE key IN ('ci-import-b2-good','ci-import-b7-fail');")" == 0 ]] || { echo FAIL_B10_DOMAIN_RESIDUE;exit 1; }
echo PASS_F1_B_INTEGRATED_CANDIDATE atomic_import replay conflict rollback quarantine
# B6: two independent sessions contend on the same source lock key.
# Hold a session lock until signalled; polling proves it is acquired before contender starts.
lockdir=$(mktemp -d)
trap 'rm -rf "$lockdir"' EXIT
(
 pg <<'SQL'
SELECT pg_advisory_lock(hashtextextended('b6-concurrent-source-ci',0));
SELECT pg_sleep(8);
SELECT pg_advisory_unlock(hashtextextended('b6-concurrent-source-ci',0));
SQL
) >"$lockdir/holder.log" 2>&1 &
holder=$!
seen=no
for i in $(seq 1 60); do
 if [[ "$(db "SELECT NOT pg_try_advisory_lock(hashtextextended('b6-concurrent-source-ci',0));")" == t ]]; then seen=yes; break; fi
 sleep 0.1
done
if [[ "$seen" != yes ]]; then wait "$holder" || :; echo FAIL_B6_LOCK_NOT_OBSERVED; exit 1; fi
if ! db "DO \$probe\$ BEGIN IF pg_try_advisory_xact_lock(hashtextextended('b6-concurrent-source-ci',0)) THEN RAISE EXCEPTION 'B6_CONCURRENT_LOCK_ACQUIRED'; END IF; IF NOT pg_try_advisory_xact_lock(hashtextextended('b6-independent-source-ci',0)) THEN RAISE EXCEPTION 'B6_UNRELATED_LOCK_BLOCKED'; END IF; END \$probe\$;"; then wait "$holder" || :; exit 1; fi
wait "$holder"
[[ "$(db "SELECT pg_try_advisory_xact_lock(hashtextextended('b6-concurrent-source-ci',0));")" == t ]] || { echo FAIL_B6_LOCK_NOT_RELEASED;exit 1; }
rm -rf "$lockdir"
trap - EXIT
[[ "$(db "SELECT count(*) FROM canone_editorial.source WHERE key='ci-import-b8-verified';")" == 0 ]] || { echo FAIL_B8_SOURCE_RESIDUE;exit 1; }
echo PASS_F1_B6_ADVISORY_LOCK_TWO_SESSIONS
echo PASS_F1_B8_SYNTHETIC_BYTES_HASH_LINEAGE
# Final evidence batch: timestamps, actual SQL role, account/subtopic boundary.
pg <<'SQL'
BEGIN;
SET LOCAL search_path=pg_catalog;
CREATE TEMP TABLE f1_touch_probe(id int primary key, updated_at timestamptz);
CREATE TRIGGER f1_touch_probe BEFORE UPDATE ON f1_touch_probe FOR EACH ROW EXECUTE FUNCTION canone_ops.touch_updated_at();
INSERT INTO f1_touch_probe VALUES(1,'2000-01-01');
UPDATE f1_touch_probe SET updated_at='1999-01-01' WHERE id=1;
DO $touch$ BEGIN
 IF NOT EXISTS(SELECT 1 FROM f1_touch_probe WHERE id=1 AND updated_at=CURRENT_TIMESTAMP) THEN RAISE EXCEPTION 'F1_TOUCH_FAILED'; END IF;
END $touch$;
CREATE FUNCTION canone_ops.current_role_ci() RETURNS text
LANGUAGE sql STABLE SECURITY INVOKER SET search_path=pg_catalog AS $role$
 SELECT current_user::text
$role$;
REVOKE ALL ON FUNCTION canone_ops.current_role_ci() FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION canone_ops.current_role_ci() TO service_role;
SET LOCAL ROLE service_role;
SELECT set_config('app.current_area','admin',true);
DO $role_test$ BEGIN
 IF canone_ops.current_role_ci()<>'service_role' THEN RAISE EXCEPTION 'F1_FORGED_ROLE'; END IF;
END $role_test$;
RESET ROLE;
DO $boundary$
DECLARE r text; t text;
BEGIN
 FOREACH r IN ARRAY ARRAY['anon','authenticated'] LOOP
 FOREACH t IN ARRAY ARRAY['canone_identity.private_profile','canone_identity.user_role','canone_taxonomy.subtopic'] LOOP
 IF has_any_column_privilege(r,t,'SELECT') THEN RAISE EXCEPTION 'F1_DIRECT_READ_EXPOSED % %',r,t; END IF;
 END LOOP;
 IF has_function_privilege(r,'canone_ops.current_role_ci()','EXECUTE') THEN RAISE EXCEPTION 'F1_ROLE_EXECUTE_EXPOSED'; END IF;
 END LOOP;
END $boundary$;
-- Emit exact signatures, owner and grants for the privileged definer remediation.
SELECT 'F1_DEFINER_REVIEW|'||p.oid::regprocedure::text||'|'||r.rolname||'|'||COALESCE(p.proacl::text,'DEFAULT') FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace JOIN pg_roles r ON r.oid=p.proowner WHERE p.prosecdef AND n.nspname LIKE 'canone!_%' ESCAPE '!' AND (r.rolsuper OR r.rolbypassrls) ORDER BY 1;
ROLLBACK;
SQL
echo PASS_F1_FINAL_TOUCH_ROLE_DENY_BOUNDARY
# F1 accelerator integration: evidence and candidate checks run concurrently, no remote DB.
python3 scripts/canone_f1_accelerator.py
# The strict gate must reject the current unhomologated baseline.
if python3 scripts/canone_f1_accelerator.py --strict >/tmp/canone-f1-strict-report.json; then
 python3 - <<'PY_GATE'
import json
from pathlib import Path
r=json.loads(Path("/tmp/canone-f1-strict-report.json").read_text())
assert r["f1_gate"]=="REVIEW_REQUIRED"
assert r["checks"]["inventory"]["closed_recorded"]==182
assert r["deployment"]=="NO_GO"
PY_GATE
else
 python3 - <<'PY_GATE'
import json
from pathlib import Path
r=json.loads(Path("/tmp/canone-f1-strict-report.json").read_text())
assert r["f1_gate"]=="HOLD"
assert not r["errors"], r["errors"]
assert r["deployment"]=="NO_GO"
PY_GATE
fi
rm -f /tmp/canone-f1-strict-report.json
echo PASS_F1_ACCELERATOR_CI_INTEGRATION
# Macro C/D: automated inventory reconciliation integrity, fail closed on unsupported closure.
python3 - <<'PY'
import json, re
from pathlib import Path
from collections import Counter
base=Path("inventories/s22")
queue=json.loads((base/"CANONE_NS01_CLOSURE_QUEUE.json").read_text())
overlay=json.loads((base/"F1_CI157_EVIDENCE_OVERLAY.json").read_text())
q={x["id"]:x for x in queue["entries"]}
o={x["id"]:x for x in overlay["entries"]}
assert len(q)==len(queue["entries"])==len(o)==len(overlay["entries"])==182
assert q.keys()==o.keys()
for i,x in o.items():
    assert x["source_sha256"]==q[i]["source_sha256"]
    assert re.fullmatch(r"[0-9a-f]{64}",x["source_sha256"])
    assert x["category"]==q[i]["category"]
    ev=x.get("experimental_evidence")
    if ev:
        assert ev.get("marker") and ev.get("limitations")
    else:
        assert x.get("review_disposition",{}).get("status")=="HOLD_EVIDENCE_REQUIRED"
    if x.get("closure_state")!="OPEN_EVIDENCE_REQUIRED":
        assert q[i].get("reviewer_signoff") and q[i].get("ci_evidence_url") and q[i].get("decision")
linked=sum(bool(x.get("experimental_evidence")) for x in o.values())
assert linked==overlay["counts"]["explicit_experimental_links"]
assert len(o)-linked==overlay["counts"]["without_explicit_link_in_this_overlay"]
print("F1_MACRO_EVIDENCE_GATE",json.dumps({"total":len(o),"linked":linked,"pending":dict(Counter(x["category"] for x in o.values() if not x.get("experimental_evidence"))),"formal_closed":sum(bool(x.get("closed_at")) for x in q.values())},sort_keys=True))
PY
# F1-H inventory integrity gate, not formal closure. No synthetic signoff.
python3 - <<'PY'
import json
from pathlib import Path
q=json.loads(Path("inventories/s22/CANONE_NS01_CLOSURE_QUEUE.json").read_text())
e=q["entries"]
assert len(e)==182 and len({x["id"] for x in e})==182
assert sum(x["category"]=="policies" for x in e)==80
assert all(x.get("source_sha256") and x.get("required_evidence") for x in e)
closed=[x for x in e if x.get("closed_at")]
assert all(x.get("reviewer_signoff") and x.get("ci_evidence_url") and x.get("decision") for x in closed)
print("F1_H_INVENTORY_GATE",len(e),"closed",len(closed),"open",len(e)-len(closed))
PY
for role in authenticated anon;do
 if db "SET ROLE $role; SELECT * FROM canone_ops.srs_due_private_ci();" >/tmp/canone-f1-ns01-denial 2>&1;then
  echo "FAIL_BROWSER_SQL_EXECUTE_EXPOSED_$role";exit 1
 fi
 grep -q 'permission denied' /tmp/canone-f1-ns01-denial || { cat /tmp/canone-f1-ns01-denial;exit 1; }
done
rm -f /tmp/canone-f1-ns01-denial
pg < tests/sql/f1_ns01_due_owner_tests_ephemeral.sql
# A1: prove the SRS definer works with a segregated non-bypass owner.
# All role changes are scoped to the disposable CI database.
pg <<'SQL'
BEGIN;
SET LOCAL search_path=pg_catalog;
DO $guard$ BEGIN
 IF current_database()<>'canone_alpha7_ci' OR to_regclass('canone_control.migration_catalog') IS NOT NULL THEN RAISE EXCEPTION 'REFUSE_NON_EPHEMERAL_CANONE_ENV'; END IF;
END $guard$;
CREATE ROLE canone_srs_owner_ci NOLOGIN NOINHERIT NOSUPERUSER NOBYPASSRLS NOCREATEROLE NOCREATEDB NOREPLICATION;
CREATE ROLE canone_entitlement_owner_ci NOLOGIN NOINHERIT NOSUPERUSER NOBYPASSRLS NOCREATEROLE NOCREATEDB NOREPLICATION;
GRANT USAGE ON SCHEMA canone_ops,canone_commerce,auth TO canone_entitlement_owner_ci;
GRANT EXECUTE ON FUNCTION auth.uid() TO canone_entitlement_owner_ci;
GRANT SELECT(user_id,feature_key,source,revoked_at,expires_at) ON canone_commerce.entitlement TO canone_entitlement_owner_ci;
GRANT SELECT(user_id,plan_id,status,current_period_start,current_period_end,trial_ends_at) ON canone_commerce.subscription TO canone_entitlement_owner_ci;
GRANT SELECT(id,is_active) ON canone_commerce.plan TO canone_entitlement_owner_ci;
GRANT SELECT(plan_id,feature_key,enabled) ON canone_commerce.plan_feature TO canone_entitlement_owner_ci;
CREATE POLICY f1_ent_owner ON canone_commerce.entitlement FOR SELECT TO canone_entitlement_owner_ci USING(user_id=(SELECT auth.uid()));
CREATE POLICY f1_sub_owner ON canone_commerce.subscription FOR SELECT TO canone_entitlement_owner_ci USING(user_id=(SELECT auth.uid()));
CREATE POLICY f1_plan_owner ON canone_commerce.plan FOR SELECT TO canone_entitlement_owner_ci USING(EXISTS(SELECT 1 FROM canone_commerce.subscription s WHERE s.plan_id=plan.id AND s.user_id=(SELECT auth.uid())));
CREATE POLICY f1_feature_owner ON canone_commerce.plan_feature FOR SELECT TO canone_entitlement_owner_ci USING(EXISTS(SELECT 1 FROM canone_commerce.subscription s WHERE s.plan_id=plan_feature.plan_id AND s.user_id=(SELECT auth.uid())));
ALTER FUNCTION canone_ops.can_use_feature(uuid,text) OWNER TO canone_entitlement_owner_ci;
DO $ent_owner$ BEGIN
 IF NOT EXISTS(SELECT 1 FROM pg_proc p JOIN pg_roles r ON r.oid=p.proowner WHERE p.oid='canone_ops.can_use_feature(uuid,text)'::regprocedure AND p.prosecdef AND r.rolname='canone_entitlement_owner_ci' AND NOT(r.rolsuper OR r.rolbypassrls OR r.rolcanlogin OR r.rolinherit OR r.rolcreaterole OR r.rolcreatedb OR r.rolreplication)) THEN RAISE EXCEPTION 'F1_ENT_OWNER_UNSAFE'; END IF;
 IF pg_has_role('service_role','canone_entitlement_owner_ci','MEMBER') OR pg_has_role('authenticated','canone_entitlement_owner_ci','MEMBER') OR pg_has_role('anon','canone_entitlement_owner_ci','MEMBER') THEN RAISE EXCEPTION 'F1_ENT_OWNER_MEMBERSHIP'; END IF;
 IF has_any_column_privilege('canone_entitlement_owner_ci','canone_commerce.entitlement','INSERT,UPDATE') OR has_any_column_privilege('canone_entitlement_owner_ci','canone_commerce.payment','SELECT') OR has_any_column_privilege('canone_entitlement_owner_ci','canone_learning.answer_key_entry','SELECT') THEN RAISE EXCEPTION 'F1_ENT_OWNER_EXCESS_GRANT'; END IF;
END $ent_owner$;
GRANT USAGE ON SCHEMA canone_ops,canone_learning,auth TO canone_srs_owner_ci;
GRANT EXECUTE ON FUNCTION auth.uid(),canone_ops.can_use_feature(uuid,text) TO canone_srs_owner_ci;
GRANT SELECT(user_id,item_id,due_at,state,stability_days,is_fragile,last_grade) ON canone_learning.user_item_state TO canone_srs_owner_ci;
GRANT SELECT(item_id,subject_id) ON canone_learning.item_subject TO canone_srs_owner_ci;
CREATE POLICY f1_srs_owner_read ON canone_learning.user_item_state FOR SELECT TO canone_srs_owner_ci USING(user_id=(SELECT auth.uid()));
CREATE POLICY f1_srs_subject_read ON canone_learning.item_subject FOR SELECT TO canone_srs_owner_ci USING(EXISTS(SELECT 1 FROM canone_learning.user_item_state s WHERE s.item_id=item_subject.item_id AND s.user_id=(SELECT auth.uid())));
ALTER FUNCTION canone_ops.srs_due_private_ci(uuid,integer) OWNER TO canone_srs_owner_ci;
DO $owner$ BEGIN
 IF NOT EXISTS(SELECT 1 FROM pg_proc p JOIN pg_roles r ON r.oid=p.proowner WHERE p.oid='canone_ops.srs_due_private_ci(uuid,integer)'::regprocedure AND p.prosecdef AND r.rolname='canone_srs_owner_ci' AND NOT(r.rolsuper OR r.rolbypassrls OR r.rolcanlogin OR r.rolinherit OR r.rolcreaterole OR r.rolcreatedb OR r.rolreplication)) THEN RAISE EXCEPTION 'F1_SRS_OWNER_UNSAFE'; END IF;
 IF pg_has_role('service_role','canone_srs_owner_ci','MEMBER') OR pg_has_role('authenticated','canone_srs_owner_ci','MEMBER') OR pg_has_role('anon','canone_srs_owner_ci','MEMBER') THEN RAISE EXCEPTION 'F1_SRS_OWNER_MEMBERSHIP'; END IF;
 IF has_any_column_privilege('canone_srs_owner_ci','canone_learning.answer_key_entry','SELECT,INSERT,UPDATE') OR has_any_column_privilege('canone_srs_owner_ci','canone_learning.user_item_state','INSERT,UPDATE') THEN RAISE EXCEPTION 'F1_SRS_OWNER_EXCESS_GRANT'; END IF;
END $owner$;
COMMIT;
SQL
# Reuse the already proven two-user, entitlement and limits regression under the new owner.
pg < tests/sql/f1_ns01_due_owner_tests_ephemeral.sql
pg <<'SQL'
BEGIN;
ALTER FUNCTION canone_ops.srs_due_private_ci(uuid,integer) OWNER TO postgres;
DROP POLICY f1_srs_owner_read ON canone_learning.user_item_state;
DROP POLICY f1_srs_subject_read ON canone_learning.item_subject;
DROP OWNED BY canone_srs_owner_ci;
DROP ROLE canone_srs_owner_ci;
ALTER FUNCTION canone_ops.can_use_feature(uuid,text) OWNER TO postgres;
DROP POLICY f1_ent_owner ON canone_commerce.entitlement;
DROP POLICY f1_sub_owner ON canone_commerce.subscription;
DROP POLICY f1_plan_owner ON canone_commerce.plan;
DROP POLICY f1_feature_owner ON canone_commerce.plan_feature;
DROP OWNED BY canone_entitlement_owner_ci;
DROP ROLE canone_entitlement_owner_ci;
COMMIT;
SQL
echo PASS_F1_A_SRS_SEGREGATED_OWNER
echo PASS_F1_A_ENTITLEMENT_SEGREGATED_OWNER
# A3: independent exam-start owner, narrowly scoped insert and published form reads.
pg <<'SQL'
BEGIN;
SET LOCAL search_path=pg_catalog;
CREATE ROLE canone_exam_start_owner_ci NOLOGIN NOINHERIT NOSUPERUSER NOBYPASSRLS NOCREATEROLE NOCREATEDB NOREPLICATION;
GRANT USAGE ON SCHEMA canone_ops,canone_learning,canone_taxonomy,auth TO canone_exam_start_owner_ci;
GRANT EXECUTE ON FUNCTION auth.uid() TO canone_exam_start_owner_ci;
GRANT SELECT(id,exam_track_id) ON canone_learning.exam_form TO canone_exam_start_owner_ci;
GRANT SELECT(id,exam_edition_id) ON canone_taxonomy.exam_track TO canone_exam_start_owner_ci;
GRANT SELECT(id,status) ON canone_taxonomy.exam_edition TO canone_exam_start_owner_ci;
GRANT SELECT(exam_form_id,status) ON canone_learning.answer_key TO canone_exam_start_owner_ci;
GRANT INSERT(user_id,exam_form_id),SELECT(id,user_id) ON canone_learning.exam_attempt TO canone_exam_start_owner_ci;
CREATE POLICY f1_start_form ON canone_learning.exam_form FOR SELECT TO canone_exam_start_owner_ci USING((SELECT auth.uid()) IS NOT NULL);
CREATE POLICY f1_start_track ON canone_taxonomy.exam_track FOR SELECT TO canone_exam_start_owner_ci USING((SELECT auth.uid()) IS NOT NULL);
CREATE POLICY f1_start_edition ON canone_taxonomy.exam_edition FOR SELECT TO canone_exam_start_owner_ci USING(status='realizada' AND (SELECT auth.uid()) IS NOT NULL);
CREATE POLICY f1_start_key ON canone_learning.answer_key FOR SELECT TO canone_exam_start_owner_ci USING(status='definitivo' AND (SELECT auth.uid()) IS NOT NULL);
CREATE POLICY f1_start_attempt_insert ON canone_learning.exam_attempt FOR INSERT TO canone_exam_start_owner_ci WITH CHECK(user_id=(SELECT auth.uid()));
CREATE POLICY f1_start_attempt_read ON canone_learning.exam_attempt FOR SELECT TO canone_exam_start_owner_ci USING(user_id=(SELECT auth.uid()));
ALTER FUNCTION canone_ops.exam_start(uuid) OWNER TO canone_exam_start_owner_ci;
DO $owner$ BEGIN
 IF NOT EXISTS(SELECT 1 FROM pg_proc p JOIN pg_roles r ON r.oid=p.proowner WHERE p.oid='canone_ops.exam_start(uuid)'::regprocedure AND p.prosecdef AND r.rolname='canone_exam_start_owner_ci' AND NOT(r.rolsuper OR r.rolbypassrls OR r.rolcanlogin OR r.rolinherit OR r.rolcreaterole OR r.rolcreatedb OR r.rolreplication)) THEN RAISE EXCEPTION 'F1_START_OWNER_UNSAFE'; END IF;
 IF pg_has_role('service_role','canone_exam_start_owner_ci','MEMBER') OR pg_has_role('authenticated','canone_exam_start_owner_ci','MEMBER') OR pg_has_role('anon','canone_exam_start_owner_ci','MEMBER') THEN RAISE EXCEPTION 'F1_START_OWNER_MEMBERSHIP'; END IF;
 IF has_any_column_privilege('canone_exam_start_owner_ci','canone_learning.answer_key_entry','SELECT') OR has_any_column_privilege('canone_exam_start_owner_ci','canone_learning.exam_attempt','UPDATE') THEN RAISE EXCEPTION 'F1_START_OWNER_EXCESS_GRANT'; END IF;
END $owner$;
INSERT INTO auth.users(id) VALUES ('68686868-6868-4686-8686-686868686868');
-- Resolve a published synthetic form from existing CI fixtures, never invent a real exam.
SELECT set_config('canone.ci.start_form',COALESCE((SELECT f.id::text FROM canone_learning.exam_form f JOIN canone_taxonomy.exam_track t ON t.id=f.exam_track_id JOIN canone_taxonomy.exam_edition e ON e.id=t.exam_edition_id JOIN canone_learning.answer_key k ON k.exam_form_id=f.id WHERE e.status='realizada' AND k.status='definitivo' ORDER BY f.id LIMIT 1),''),true);
SET LOCAL ROLE service_role;
SELECT set_config('request.jwt.claim.sub','68686868-6868-4686-8686-686868686868',true);
DO $probe$ DECLARE v_form uuid; v_attempt uuid; BEGIN
 v_form:=NULLIF(current_setting('canone.ci.start_form',true),'')::uuid;
 IF v_form IS NULL THEN RAISE EXCEPTION 'F1_START_FIXTURE_MISSING'; END IF;
 v_attempt:=canone_ops.exam_start(v_form);
 IF v_attempt IS NULL THEN RAISE EXCEPTION 'F1_START_NO_ID'; END IF;
 PERFORM set_config('canone.ci.start_attempt',v_attempt::text,true);
 BEGIN PERFORM canone_ops.exam_start('ffffffff-ffff-4fff-8fff-ffffffffffff'); RAISE EXCEPTION 'F1_START_UNKNOWN_FORM_ALLOWED'; EXCEPTION WHEN SQLSTATE '23514' THEN NULL; END;
END $probe$;
SELECT set_config('request.jwt.claim.sub','',true);
DO $probe$ BEGIN
 BEGIN PERFORM canone_ops.exam_start(current_setting('canone.ci.start_form')::uuid); RAISE EXCEPTION 'F1_START_ANON_ALLOWED'; EXCEPTION WHEN SQLSTATE '42501' THEN NULL; END;
END $probe$;
RESET ROLE;
DO $probe$ BEGIN
 IF NOT EXISTS(SELECT 1 FROM canone_learning.exam_attempt WHERE id=current_setting('canone.ci.start_attempt')::uuid AND user_id='68686868-6868-4686-8686-686868686868' AND exam_form_id=current_setting('canone.ci.start_form')::uuid) THEN RAISE EXCEPTION 'F1_START_WRONG_OWNER'; END IF;
END $probe$;
ROLLBACK;
SQL
echo PASS_F1_A_EXAM_START_SEGREGATED_OWNER
# A4: segregated finish owner; no gabarito or answer writes.
pg <<'SQL'
BEGIN;
SET LOCAL search_path=pg_catalog;
CREATE ROLE canone_exam_finish_owner_ci NOLOGIN NOINHERIT NOSUPERUSER NOBYPASSRLS NOCREATEROLE NOCREATEDB NOREPLICATION;
GRANT USAGE ON SCHEMA canone_ops,canone_learning,auth TO canone_exam_finish_owner_ci;
GRANT EXECUTE ON FUNCTION auth.uid() TO canone_exam_finish_owner_ci;
GRANT SELECT ON canone_learning.exam_attempt TO canone_exam_finish_owner_ci;
GRANT UPDATE(status,finished_at) ON canone_learning.exam_attempt TO canone_exam_finish_owner_ci;
CREATE POLICY f1_finish_read ON canone_learning.exam_attempt FOR SELECT TO canone_exam_finish_owner_ci USING(user_id=(SELECT auth.uid()));
CREATE POLICY f1_finish_write ON canone_learning.exam_attempt FOR UPDATE TO canone_exam_finish_owner_ci USING(user_id=(SELECT auth.uid())) WITH CHECK(user_id=(SELECT auth.uid()));
ALTER FUNCTION canone_ops.exam_finish(uuid) OWNER TO canone_exam_finish_owner_ci;
DO $owner$ BEGIN
 IF NOT EXISTS(SELECT 1 FROM pg_proc p JOIN pg_roles r ON r.oid=p.proowner WHERE p.oid='canone_ops.exam_finish(uuid)'::regprocedure AND p.prosecdef AND r.rolname='canone_exam_finish_owner_ci' AND NOT(r.rolsuper OR r.rolbypassrls OR r.rolcanlogin OR r.rolinherit OR r.rolcreaterole OR r.rolcreatedb OR r.rolreplication)) THEN RAISE EXCEPTION 'F1_FINISH_OWNER_UNSAFE'; END IF;
 IF pg_has_role('service_role','canone_exam_finish_owner_ci','MEMBER') OR pg_has_role('authenticated','canone_exam_finish_owner_ci','MEMBER') OR pg_has_role('anon','canone_exam_finish_owner_ci','MEMBER') THEN RAISE EXCEPTION 'F1_FINISH_OWNER_MEMBERSHIP'; END IF;
 IF has_any_column_privilege('canone_exam_finish_owner_ci','canone_learning.answer_key_entry','SELECT') OR has_any_column_privilege('canone_exam_finish_owner_ci','canone_learning.exam_attempt_answer','INSERT,UPDATE') OR has_column_privilege('canone_exam_finish_owner_ci','canone_learning.exam_attempt','correct_count','UPDATE') THEN RAISE EXCEPTION 'F1_FINISH_OWNER_EXCESS_GRANT'; END IF;
END $owner$;
INSERT INTO auth.users(id) VALUES ('68686868-6868-4686-8686-686868686868'),('69696969-6969-4696-8696-696969696969');
SELECT set_config('canone.ci.finish_form',COALESCE((SELECT f.id::text FROM canone_learning.exam_form f JOIN canone_taxonomy.exam_track t ON t.id=f.exam_track_id JOIN canone_taxonomy.exam_edition e ON e.id=t.exam_edition_id JOIN canone_learning.answer_key k ON k.exam_form_id=f.id WHERE e.status='realizada' AND k.status='definitivo' ORDER BY f.id LIMIT 1),''),true);
SET LOCAL ROLE service_role;
SELECT set_config('request.jwt.claim.sub','68686868-6868-4686-8686-686868686868',true);
DO $probe$ DECLARE v_attempt uuid; BEGIN
 v_attempt:=canone_ops.exam_start(current_setting('canone.ci.finish_form')::uuid);
 PERFORM set_config('canone.ci.finish_attempt',v_attempt::text,true);
 BEGIN PERFORM * FROM canone_ops.exam_finish(v_attempt); RAISE EXCEPTION 'F1_FINISH_EMPTY_ALLOWED'; EXCEPTION WHEN SQLSTATE '23514' THEN NULL; END;
 PERFORM canone_ops.exam_answer(v_attempt,1,'A');
END $probe$;
SELECT set_config('request.jwt.claim.sub','69696969-6969-4696-8696-696969696969',true);
DO $probe$ BEGIN
 BEGIN PERFORM * FROM canone_ops.exam_finish(current_setting('canone.ci.finish_attempt')::uuid); RAISE EXCEPTION 'F1_FINISH_CROSS_USER_ALLOWED'; EXCEPTION WHEN SQLSTATE '23503' THEN NULL; END;
END $probe$;
SELECT set_config('request.jwt.claim.sub','68686868-6868-4686-8686-686868686868',true);
DO $probe$ DECLARE v record; w record; BEGIN
 SELECT * INTO v FROM canone_ops.exam_finish(current_setting('canone.ci.finish_attempt')::uuid);
 SELECT * INTO w FROM canone_ops.exam_finish(current_setting('canone.ci.finish_attempt')::uuid);
 IF v.answered_count IS DISTINCT FROM 1 OR v IS DISTINCT FROM w THEN RAISE EXCEPTION 'F1_FINISH_IDEMPOTENCE_FAILED'; END IF;
END $probe$;
SELECT set_config('request.jwt.claim.sub','',true);
DO $probe$ BEGIN
 BEGIN PERFORM * FROM canone_ops.exam_finish(current_setting('canone.ci.finish_attempt')::uuid); RAISE EXCEPTION 'F1_FINISH_ANON_ALLOWED'; EXCEPTION WHEN SQLSTATE '42501' THEN NULL; END;
END $probe$;
RESET ROLE;
DO $probe$ BEGIN
 IF NOT EXISTS(SELECT 1 FROM canone_learning.exam_attempt WHERE id=current_setting('canone.ci.finish_attempt')::uuid AND status='concluida' AND finished_at IS NOT NULL) THEN RAISE EXCEPTION 'F1_FINISH_STATE_WRONG'; END IF;
END $probe$;
ROLLBACK;
SQL
echo PASS_F1_A_EXAM_FINISH_SEGREGATED_OWNER
# A5: answer owner, isolated by attempt identity and restricted write columns.
pg <<'SQL'
BEGIN;
SET LOCAL search_path=pg_catalog;
CREATE ROLE canone_exam_answer_owner_ci NOLOGIN NOINHERIT NOSUPERUSER NOBYPASSRLS NOCREATEROLE NOCREATEDB NOREPLICATION;
GRANT USAGE ON SCHEMA canone_ops,canone_learning,auth TO canone_exam_answer_owner_ci;
GRANT EXECUTE ON FUNCTION auth.uid() TO canone_exam_answer_owner_ci;
GRANT SELECT ON canone_learning.exam_attempt TO canone_exam_answer_owner_ci;
GRANT UPDATE(answered_count,correct_count,wrong_count,annulled_count) ON canone_learning.exam_attempt TO canone_exam_answer_owner_ci;
GRANT SELECT(exam_form_id,ordinal,item_id) ON canone_learning.exam_form_item TO canone_exam_answer_owner_ci;
GRANT SELECT(id,exam_form_id,status) ON canone_learning.answer_key TO canone_exam_answer_owner_ci;
GRANT SELECT(answer_key_id,ordinal,correct_option,is_annulled) ON canone_learning.answer_key_entry TO canone_exam_answer_owner_ci;
GRANT SELECT(attempt_id,ordinal,item_id,chosen_option,verdict,answered_at),INSERT(attempt_id,ordinal,item_id,chosen_option,verdict),UPDATE(chosen_option,verdict,answered_at) ON canone_learning.exam_attempt_answer TO canone_exam_answer_owner_ci;
CREATE POLICY f1_answer_attempt_read ON canone_learning.exam_attempt FOR SELECT TO canone_exam_answer_owner_ci USING(user_id=(SELECT auth.uid()));
-- SELECT FOR UPDATE needs visibility of own closed attempts; WITH CHECK still prohibits writes to them.
CREATE POLICY f1_answer_attempt_write ON canone_learning.exam_attempt FOR UPDATE TO canone_exam_answer_owner_ci USING(user_id=(SELECT auth.uid())) WITH CHECK(user_id=(SELECT auth.uid()) AND status='em_andamento');
CREATE POLICY f1_answer_form ON canone_learning.exam_form_item FOR SELECT TO canone_exam_answer_owner_ci USING(EXISTS(SELECT 1 FROM canone_learning.exam_attempt a WHERE a.exam_form_id=exam_form_item.exam_form_id AND a.user_id=(SELECT auth.uid()) AND a.status='em_andamento'));
CREATE POLICY f1_answer_key ON canone_learning.answer_key FOR SELECT TO canone_exam_answer_owner_ci USING(status='definitivo' AND EXISTS(SELECT 1 FROM canone_learning.exam_attempt a WHERE a.exam_form_id=answer_key.exam_form_id AND a.user_id=(SELECT auth.uid()) AND a.status='em_andamento'));
CREATE POLICY f1_answer_entry ON canone_learning.answer_key_entry FOR SELECT TO canone_exam_answer_owner_ci USING(EXISTS(SELECT 1 FROM canone_learning.answer_key k WHERE k.id=answer_key_entry.answer_key_id AND k.status='definitivo'));
CREATE POLICY f1_answer_read ON canone_learning.exam_attempt_answer FOR SELECT TO canone_exam_answer_owner_ci USING(EXISTS(SELECT 1 FROM canone_learning.exam_attempt a WHERE a.id=exam_attempt_answer.attempt_id AND a.user_id=(SELECT auth.uid())));
CREATE POLICY f1_answer_insert ON canone_learning.exam_attempt_answer FOR INSERT TO canone_exam_answer_owner_ci WITH CHECK(EXISTS(SELECT 1 FROM canone_learning.exam_attempt a WHERE a.id=exam_attempt_answer.attempt_id AND a.user_id=(SELECT auth.uid()) AND a.status='em_andamento'));
CREATE POLICY f1_answer_update ON canone_learning.exam_attempt_answer FOR UPDATE TO canone_exam_answer_owner_ci USING(EXISTS(SELECT 1 FROM canone_learning.exam_attempt a WHERE a.id=exam_attempt_answer.attempt_id AND a.user_id=(SELECT auth.uid()) AND a.status='em_andamento')) WITH CHECK(EXISTS(SELECT 1 FROM canone_learning.exam_attempt a WHERE a.id=exam_attempt_answer.attempt_id AND a.user_id=(SELECT auth.uid()) AND a.status='em_andamento'));
ALTER FUNCTION canone_ops.exam_answer(uuid,integer,text) OWNER TO canone_exam_answer_owner_ci;
DO $owner$ BEGIN
 IF NOT EXISTS(SELECT 1 FROM pg_proc p JOIN pg_roles r ON r.oid=p.proowner WHERE p.oid='canone_ops.exam_answer(uuid,integer,text)'::regprocedure AND p.prosecdef AND r.rolname='canone_exam_answer_owner_ci' AND NOT(r.rolsuper OR r.rolbypassrls OR r.rolcanlogin OR r.rolinherit OR r.rolcreaterole OR r.rolcreatedb OR r.rolreplication)) THEN RAISE EXCEPTION 'F1_ANSWER_OWNER_UNSAFE'; END IF;
 IF pg_has_role('service_role','canone_exam_answer_owner_ci','MEMBER') OR pg_has_role('authenticated','canone_exam_answer_owner_ci','MEMBER') OR pg_has_role('anon','canone_exam_answer_owner_ci','MEMBER') THEN RAISE EXCEPTION 'F1_ANSWER_OWNER_MEMBERSHIP'; END IF;
 IF has_any_column_privilege('canone_exam_answer_owner_ci','canone_learning.answer_key_entry','INSERT,UPDATE') OR has_column_privilege('canone_exam_answer_owner_ci','canone_learning.exam_attempt','status','UPDATE') OR has_table_privilege('canone_exam_answer_owner_ci','canone_learning.exam_attempt_answer','DELETE') THEN RAISE EXCEPTION 'F1_ANSWER_OWNER_EXCESS_GRANT'; END IF;
END $owner$;
INSERT INTO auth.users(id) VALUES ('68686868-6868-4686-8686-686868686868'),('69696969-6969-4696-8696-696969696969');
SELECT set_config('canone.ci.answer_form',COALESCE((SELECT f.id::text FROM canone_learning.exam_form f JOIN canone_taxonomy.exam_track t ON t.id=f.exam_track_id JOIN canone_taxonomy.exam_edition e ON e.id=t.exam_edition_id JOIN canone_learning.answer_key k ON k.exam_form_id=f.id WHERE e.status='realizada' AND k.status='definitivo' ORDER BY f.id LIMIT 1),''),true);
SET LOCAL ROLE service_role;
SELECT set_config('request.jwt.claim.sub','68686868-6868-4686-8686-686868686868',true);
DO $probe$ DECLARE v_attempt uuid; BEGIN
 v_attempt:=canone_ops.exam_start(current_setting('canone.ci.answer_form')::uuid);
 PERFORM set_config('canone.ci.answer_attempt',v_attempt::text,true);
 PERFORM canone_ops.exam_answer(v_attempt,1,'A');
 PERFORM canone_ops.exam_answer(v_attempt,1,'B');
 BEGIN PERFORM canone_ops.exam_answer(v_attempt,0,'A'); RAISE EXCEPTION 'F1_ANSWER_INVALID_ALLOWED'; EXCEPTION WHEN SQLSTATE '23514' THEN NULL; END;
END $probe$;
SELECT set_config('request.jwt.claim.sub','69696969-6969-4696-8696-696969696969',true);
DO $probe$ BEGIN
 BEGIN PERFORM canone_ops.exam_answer(current_setting('canone.ci.answer_attempt')::uuid,1,'C'); RAISE EXCEPTION 'F1_ANSWER_CROSS_USER_ALLOWED'; EXCEPTION WHEN SQLSTATE '23503' THEN NULL; END;
END $probe$;
SELECT set_config('request.jwt.claim.sub','68686868-6868-4686-8686-686868686868',true);
SELECT * FROM canone_ops.exam_finish(current_setting('canone.ci.answer_attempt')::uuid);
DO $probe$ BEGIN
 BEGIN PERFORM canone_ops.exam_answer(current_setting('canone.ci.answer_attempt')::uuid,1,'C'); RAISE EXCEPTION 'F1_ANSWER_CLOSED_ALLOWED'; EXCEPTION WHEN SQLSTATE '23514' THEN NULL; END;
END $probe$;
SELECT set_config('request.jwt.claim.sub','',true);
DO $probe$ BEGIN
 BEGIN PERFORM canone_ops.exam_answer(current_setting('canone.ci.answer_attempt')::uuid,1,'C'); RAISE EXCEPTION 'F1_ANSWER_ANON_ALLOWED'; EXCEPTION WHEN SQLSTATE '42501' THEN NULL; END;
END $probe$;
RESET ROLE;
DO $probe$ BEGIN
 IF NOT EXISTS(SELECT 1 FROM canone_learning.exam_attempt WHERE id=current_setting('canone.ci.answer_attempt')::uuid AND answered_count=1 AND correct_count+wrong_count+annulled_count=1) OR NOT EXISTS(SELECT 1 FROM canone_learning.exam_attempt_answer WHERE attempt_id=current_setting('canone.ci.answer_attempt')::uuid AND ordinal=1 AND chosen_option='B') THEN RAISE EXCEPTION 'F1_ANSWER_IDEMPOTENCE_FAILED'; END IF;
END $probe$;
ROLLBACK;
SQL
echo PASS_F1_A_EXAM_ANSWER_SEGREGATED_OWNER
# A6: read-only reveal role; only completed own attempts authorize key reads.
pg <<'SQL'
BEGIN;
SET LOCAL search_path=pg_catalog;
CREATE ROLE canone_exam_reveal_owner_ci NOLOGIN NOINHERIT NOSUPERUSER NOBYPASSRLS NOCREATEROLE NOCREATEDB NOREPLICATION;
GRANT USAGE ON SCHEMA canone_ops,canone_learning,auth TO canone_exam_reveal_owner_ci;
GRANT EXECUTE ON FUNCTION auth.uid() TO canone_exam_reveal_owner_ci;
GRANT SELECT ON canone_learning.exam_attempt TO canone_exam_reveal_owner_ci;
GRANT SELECT(attempt_id,ordinal,chosen_option,verdict) ON canone_learning.exam_attempt_answer TO canone_exam_reveal_owner_ci;
GRANT SELECT(id,exam_form_id,status) ON canone_learning.answer_key TO canone_exam_reveal_owner_ci;
GRANT SELECT(answer_key_id,ordinal,correct_option,is_annulled) ON canone_learning.answer_key_entry TO canone_exam_reveal_owner_ci;
CREATE POLICY f1_reveal_attempt ON canone_learning.exam_attempt FOR SELECT TO canone_exam_reveal_owner_ci USING(user_id=(SELECT auth.uid()));
CREATE POLICY f1_reveal_answer ON canone_learning.exam_attempt_answer FOR SELECT TO canone_exam_reveal_owner_ci USING(EXISTS(SELECT 1 FROM canone_learning.exam_attempt a WHERE a.id=exam_attempt_answer.attempt_id AND a.user_id=(SELECT auth.uid()) AND a.status='concluida'));
CREATE POLICY f1_reveal_key ON canone_learning.answer_key FOR SELECT TO canone_exam_reveal_owner_ci USING(status='definitivo' AND EXISTS(SELECT 1 FROM canone_learning.exam_attempt a WHERE a.exam_form_id=answer_key.exam_form_id AND a.user_id=(SELECT auth.uid()) AND a.status='concluida'));
CREATE POLICY f1_reveal_entry ON canone_learning.answer_key_entry FOR SELECT TO canone_exam_reveal_owner_ci USING(EXISTS(SELECT 1 FROM canone_learning.answer_key k WHERE k.id=answer_key_entry.answer_key_id AND k.status='definitivo'));
ALTER FUNCTION canone_ops.exam_reveal(uuid) OWNER TO canone_exam_reveal_owner_ci;
DO $owner$ BEGIN
 IF NOT EXISTS(SELECT 1 FROM pg_proc p JOIN pg_roles r ON r.oid=p.proowner WHERE p.oid='canone_ops.exam_reveal(uuid)'::regprocedure AND p.prosecdef AND r.rolname='canone_exam_reveal_owner_ci' AND NOT(r.rolsuper OR r.rolbypassrls OR r.rolcanlogin OR r.rolinherit OR r.rolcreaterole OR r.rolcreatedb OR r.rolreplication)) THEN RAISE EXCEPTION 'F1_REVEAL_OWNER_UNSAFE'; END IF;
 IF pg_has_role('service_role','canone_exam_reveal_owner_ci','MEMBER') OR pg_has_role('authenticated','canone_exam_reveal_owner_ci','MEMBER') OR pg_has_role('anon','canone_exam_reveal_owner_ci','MEMBER') THEN RAISE EXCEPTION 'F1_REVEAL_OWNER_MEMBERSHIP'; END IF;
 IF EXISTS(SELECT 1 FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace WHERE n.nspname LIKE 'canone!_%' ESCAPE '!' AND c.relkind IN ('r','p') AND (has_any_column_privilege('canone_exam_reveal_owner_ci',c.oid,'INSERT,UPDATE') OR has_table_privilege('canone_exam_reveal_owner_ci',c.oid,'DELETE,TRUNCATE'))) THEN RAISE EXCEPTION 'F1_REVEAL_OWNER_WRITE'; END IF;
END $owner$;
INSERT INTO auth.users(id) VALUES ('68686868-6868-4686-8686-686868686868'),('69696969-6969-4696-8696-696969696969');
SELECT set_config('canone.ci.reveal_form',COALESCE((SELECT f.id::text FROM canone_learning.exam_form f JOIN canone_taxonomy.exam_track t ON t.id=f.exam_track_id JOIN canone_taxonomy.exam_edition e ON e.id=t.exam_edition_id JOIN canone_learning.answer_key k ON k.exam_form_id=f.id WHERE e.status='realizada' AND k.status='definitivo' ORDER BY f.id LIMIT 1),''),true);
SET LOCAL ROLE service_role;
SELECT set_config('request.jwt.claim.sub','68686868-6868-4686-8686-686868686868',true);
DO $probe$ DECLARE v_attempt uuid; BEGIN
 v_attempt:=canone_ops.exam_start(current_setting('canone.ci.reveal_form')::uuid);
 PERFORM set_config('canone.ci.reveal_attempt',v_attempt::text,true);
 PERFORM canone_ops.exam_answer(v_attempt,1,'A');
 BEGIN PERFORM * FROM canone_ops.exam_reveal(v_attempt); RAISE EXCEPTION 'F1_REVEAL_OPEN_ALLOWED'; EXCEPTION WHEN SQLSTATE '42501' THEN NULL; END;
 PERFORM * FROM canone_ops.exam_finish(v_attempt);
END $probe$;
SELECT set_config('request.jwt.claim.sub','69696969-6969-4696-8696-696969696969',true);
DO $probe$ BEGIN
 BEGIN PERFORM * FROM canone_ops.exam_reveal(current_setting('canone.ci.reveal_attempt')::uuid); RAISE EXCEPTION 'F1_REVEAL_CROSS_USER_ALLOWED'; EXCEPTION WHEN SQLSTATE '23503' THEN NULL; END;
END $probe$;
SELECT set_config('request.jwt.claim.sub','68686868-6868-4686-8686-686868686868',true);
DO $probe$ DECLARE n integer; BEGIN
 SELECT count(*) INTO n FROM canone_ops.exam_reveal(current_setting('canone.ci.reveal_attempt')::uuid) WHERE ordinal=1 AND chosen_option='A';
 IF n<>1 THEN RAISE EXCEPTION 'F1_REVEAL_RESULT_WRONG %',n; END IF;
END $probe$;
SELECT set_config('request.jwt.claim.sub','',true);
DO $probe$ BEGIN
 BEGIN PERFORM * FROM canone_ops.exam_reveal(current_setting('canone.ci.reveal_attempt')::uuid); RAISE EXCEPTION 'F1_REVEAL_ANON_ALLOWED'; EXCEPTION WHEN SQLSTATE '42501' THEN NULL; END;
END $probe$;
RESET ROLE;
ROLLBACK;
SQL
echo PASS_F1_A_EXAM_REVEAL_SEGREGATED_OWNER
# A7: separate SRS materialization owner, exact-once receipt and own-row state.
pg <<'SQL'
BEGIN;
SET LOCAL search_path=pg_catalog;
CREATE ROLE canone_exam_srs_owner_ci NOLOGIN NOINHERIT NOSUPERUSER NOBYPASSRLS NOCREATEROLE NOCREATEDB NOREPLICATION;
GRANT USAGE ON SCHEMA canone_ops,canone_learning,auth TO canone_exam_srs_owner_ci;
GRANT EXECUTE ON FUNCTION auth.uid() TO canone_exam_srs_owner_ci;
GRANT SELECT ON canone_learning.exam_attempt TO canone_exam_srs_owner_ci;
-- PostgreSQL requires UPDATE privilege for SELECT FOR UPDATE; deny actual updates with WITH CHECK.
GRANT UPDATE(id) ON canone_learning.exam_attempt TO canone_exam_srs_owner_ci;
GRANT SELECT(attempt_id,ordinal,item_id,verdict) ON canone_learning.exam_attempt_answer TO canone_exam_srs_owner_ci;
GRANT SELECT(attempt_id,ordinal,review_event_id,user_id),INSERT(attempt_id,ordinal,review_event_id,user_id) ON canone_learning.exam_review_receipt TO canone_exam_srs_owner_ci;
GRANT SELECT(id,user_id),INSERT(user_id,item_id,grade,basis,correct,algorithm_version) ON canone_learning.review_event TO canone_exam_srs_owner_ci;
GRANT SELECT(user_id,item_id,state,stability_days,difficulty,due_at,last_review_at,last_grade,last_interval_days,repetitions,lapses,fragile_streak,algorithm_version),INSERT(user_id,item_id,state,stability_days,difficulty,due_at,last_review_at,last_grade,last_interval_days,repetitions,lapses,algorithm_version),UPDATE(state,stability_days,difficulty,due_at,last_review_at,last_grade,last_interval_days,repetitions,lapses,fragile_streak,algorithm_version) ON canone_learning.user_item_state TO canone_exam_srs_owner_ci;
CREATE POLICY f1_srs_material_attempt ON canone_learning.exam_attempt FOR SELECT TO canone_exam_srs_owner_ci USING(user_id=(SELECT auth.uid()));
CREATE POLICY f1_srs_material_lock ON canone_learning.exam_attempt FOR UPDATE TO canone_exam_srs_owner_ci USING(user_id=(SELECT auth.uid())) WITH CHECK(false);
CREATE POLICY f1_srs_material_answer ON canone_learning.exam_attempt_answer FOR SELECT TO canone_exam_srs_owner_ci USING(EXISTS(SELECT 1 FROM canone_learning.exam_attempt a WHERE a.id=exam_attempt_answer.attempt_id AND a.user_id=(SELECT auth.uid()) AND a.status='concluida'));
CREATE POLICY f1_srs_material_receipt_read ON canone_learning.exam_review_receipt FOR SELECT TO canone_exam_srs_owner_ci USING(user_id=(SELECT auth.uid()));
CREATE POLICY f1_srs_material_receipt_insert ON canone_learning.exam_review_receipt FOR INSERT TO canone_exam_srs_owner_ci WITH CHECK(user_id=(SELECT auth.uid()) AND EXISTS(SELECT 1 FROM canone_learning.exam_attempt a WHERE a.id=exam_review_receipt.attempt_id AND a.user_id=(SELECT auth.uid()) AND a.status='concluida'));
CREATE POLICY f1_srs_material_event_read ON canone_learning.review_event FOR SELECT TO canone_exam_srs_owner_ci USING(user_id=(SELECT auth.uid()));
CREATE POLICY f1_srs_material_event_insert ON canone_learning.review_event FOR INSERT TO canone_exam_srs_owner_ci WITH CHECK(user_id=(SELECT auth.uid()) AND basis='sistema');
CREATE POLICY f1_srs_material_state_read ON canone_learning.user_item_state FOR SELECT TO canone_exam_srs_owner_ci USING(user_id=(SELECT auth.uid()));
CREATE POLICY f1_srs_material_state_insert ON canone_learning.user_item_state FOR INSERT TO canone_exam_srs_owner_ci WITH CHECK(user_id=(SELECT auth.uid()));
CREATE POLICY f1_srs_material_state_update ON canone_learning.user_item_state FOR UPDATE TO canone_exam_srs_owner_ci USING(user_id=(SELECT auth.uid())) WITH CHECK(user_id=(SELECT auth.uid()));
ALTER FUNCTION canone_ops.exam_to_srs(uuid,integer) OWNER TO canone_exam_srs_owner_ci;
DO $owner$ BEGIN
 IF NOT EXISTS(SELECT 1 FROM pg_proc p JOIN pg_roles r ON r.oid=p.proowner WHERE p.oid='canone_ops.exam_to_srs(uuid,integer)'::regprocedure AND p.prosecdef AND r.rolname='canone_exam_srs_owner_ci' AND NOT(r.rolsuper OR r.rolbypassrls OR r.rolcanlogin OR r.rolinherit OR r.rolcreaterole OR r.rolcreatedb OR r.rolreplication)) THEN RAISE EXCEPTION 'F1_MATERIAL_OWNER_UNSAFE'; END IF;
 IF pg_has_role('service_role','canone_exam_srs_owner_ci','MEMBER') OR pg_has_role('authenticated','canone_exam_srs_owner_ci','MEMBER') OR pg_has_role('anon','canone_exam_srs_owner_ci','MEMBER') THEN RAISE EXCEPTION 'F1_MATERIAL_OWNER_MEMBERSHIP'; END IF;
 IF has_any_column_privilege('canone_exam_srs_owner_ci','canone_learning.answer_key_entry','SELECT') OR has_any_column_privilege('canone_exam_srs_owner_ci','canone_learning.review_event','UPDATE') OR has_table_privilege('canone_exam_srs_owner_ci','canone_learning.review_event','DELETE') THEN RAISE EXCEPTION 'F1_MATERIAL_OWNER_EXCESS_GRANT'; END IF;
END $owner$;
INSERT INTO auth.users(id) VALUES ('68686868-6868-4686-8686-686868686868'),('69696969-6969-4696-8696-696969696969');
SELECT set_config('canone.ci.material_form',COALESCE((SELECT f.id::text FROM canone_learning.exam_form f JOIN canone_taxonomy.exam_track t ON t.id=f.exam_track_id JOIN canone_taxonomy.exam_edition e ON e.id=t.exam_edition_id JOIN canone_learning.answer_key k ON k.exam_form_id=f.id JOIN canone_learning.answer_key_entry ke ON ke.answer_key_id=k.id AND ke.ordinal=1 AND NOT ke.is_annulled WHERE e.status='realizada' AND k.status='definitivo' ORDER BY f.id LIMIT 1),''),true);
SET LOCAL ROLE service_role;
SELECT set_config('request.jwt.claim.sub','68686868-6868-4686-8686-686868686868',true);
DO $probe$ DECLARE v_attempt uuid; BEGIN
 v_attempt:=canone_ops.exam_start(current_setting('canone.ci.material_form')::uuid);
 PERFORM set_config('canone.ci.material_attempt',v_attempt::text,true);
 PERFORM canone_ops.exam_answer(v_attempt,1,'A');
 BEGIN PERFORM canone_ops.exam_to_srs(v_attempt,1); RAISE EXCEPTION 'F1_MATERIAL_OPEN_ALLOWED'; EXCEPTION WHEN SQLSTATE '23514' THEN NULL; END;
 PERFORM * FROM canone_ops.exam_finish(v_attempt);
END $probe$;
SELECT set_config('request.jwt.claim.sub','69696969-6969-4696-8696-696969696969',true);
DO $probe$ BEGIN
 BEGIN PERFORM canone_ops.exam_to_srs(current_setting('canone.ci.material_attempt')::uuid,1); RAISE EXCEPTION 'F1_MATERIAL_CROSS_USER_ALLOWED'; EXCEPTION WHEN SQLSTATE '23503' THEN NULL; END;
END $probe$;
SELECT set_config('request.jwt.claim.sub','68686868-6868-4686-8686-686868686868',true);
DO $probe$ DECLARE v_event uuid; w_event uuid; BEGIN
 v_event:=canone_ops.exam_to_srs(current_setting('canone.ci.material_attempt')::uuid,1);
 w_event:=canone_ops.exam_to_srs(current_setting('canone.ci.material_attempt')::uuid,1);
 IF v_event IS NULL OR v_event IS DISTINCT FROM w_event THEN RAISE EXCEPTION 'F1_MATERIAL_IDEMPOTENCE_FAILED'; END IF;
 PERFORM set_config('canone.ci.material_event',v_event::text,true);
END $probe$;
SELECT set_config('request.jwt.claim.sub','',true);
DO $probe$ BEGIN
 BEGIN PERFORM canone_ops.exam_to_srs(current_setting('canone.ci.material_attempt')::uuid,1); RAISE EXCEPTION 'F1_MATERIAL_ANON_ALLOWED'; EXCEPTION WHEN SQLSTATE '42501' THEN NULL; END;
END $probe$;
RESET ROLE;
DO $probe$ BEGIN
 IF (SELECT count(*) FROM canone_learning.exam_review_receipt WHERE attempt_id=current_setting('canone.ci.material_attempt')::uuid AND review_event_id=current_setting('canone.ci.material_event')::uuid AND user_id='68686868-6868-4686-8686-686868686868')<>1 OR (SELECT count(*) FROM canone_learning.review_event WHERE user_id='68686868-6868-4686-8686-686868686868')<>1 OR (SELECT count(*) FROM canone_learning.user_item_state WHERE user_id='68686868-6868-4686-8686-686868686868')<>1 THEN RAISE EXCEPTION 'F1_MATERIAL_WRONG_CARDINALITY'; END IF;
END $probe$;
ROLLBACK;
SQL
echo PASS_F1_A_EXAM_SRS_SEGREGATED_OWNER
# A8: simultaneous least-privilege owners, one atomic rollback boundary.
{
cat <<'SQL'
BEGIN;
SET LOCAL search_path=pg_catalog;
DO $guard$ BEGIN
 IF current_database()<>'canone_alpha7_ci' OR to_regclass('canone_control.migration_catalog') IS NOT NULL THEN RAISE EXCEPTION 'REFUSE_NON_EPHEMERAL_CANONE_ENV'; END IF;
END $guard$;
SQL
cat 'staging/supabase/runtime/011_segregated_runtime_owners.candidate.sql.txt'
cat <<'SQL'
DO $all_owners$
DECLARE n integer; sig text;
BEGIN
 SELECT count(*) INTO n FROM pg_proc p JOIN pg_roles r ON r.oid=p.proowner WHERE p.oid IN (
 'canone_ops.can_use_feature(uuid,text)'::regprocedure,'canone_ops.srs_due_private_ci(uuid,integer)'::regprocedure,'canone_ops.exam_start(uuid)'::regprocedure,'canone_ops.exam_answer(uuid,integer,text)'::regprocedure,'canone_ops.exam_finish(uuid)'::regprocedure,'canone_ops.exam_reveal(uuid)'::regprocedure,'canone_ops.exam_to_srs(uuid,integer)'::regprocedure)
 AND p.prosecdef AND NOT(r.rolsuper OR r.rolbypassrls OR r.rolcanlogin OR r.rolinherit) AND 'search_path=pg_catalog'=ANY(p.proconfig);
 IF n<>7 THEN RAISE EXCEPTION 'F1_A8_OWNER_COUNT %',n; END IF;
 FOREACH sig IN ARRAY ARRAY['canone_ops.can_use_feature(uuid,text)','canone_ops.srs_due_private_ci(uuid,integer)','canone_ops.exam_start(uuid)','canone_ops.exam_answer(uuid,integer,text)','canone_ops.exam_finish(uuid)','canone_ops.exam_reveal(uuid)','canone_ops.exam_to_srs(uuid,integer)'] LOOP
 IF has_function_privilege('anon',sig,'EXECUTE') OR has_function_privilege('authenticated',sig,'EXECUTE') OR NOT has_function_privilege('service_role',sig,'EXECUTE') THEN RAISE EXCEPTION 'F1_A8_ACL %',sig; END IF;
 END LOOP;
END $all_owners$;
-- A10: audit effective ownership, FORCE RLS and absence of public execution.
DO $a10$
DECLARE sig text; t text; p oid; owner_id oid; n integer;
BEGIN
 FOREACH t IN ARRAY ARRAY['canone_commerce.entitlement','canone_commerce.subscription','canone_commerce.plan','canone_commerce.plan_feature','canone_learning.user_item_state','canone_learning.item_subject','canone_learning.exam_form','canone_taxonomy.exam_track','canone_taxonomy.exam_edition','canone_learning.answer_key','canone_learning.exam_attempt','canone_learning.exam_form_item','canone_learning.answer_key_entry','canone_learning.exam_attempt_answer','canone_learning.exam_review_receipt','canone_learning.review_event'] LOOP
 IF NOT EXISTS(SELECT 1 FROM pg_class WHERE oid=to_regclass(t) AND relrowsecurity AND relforcerowsecurity) THEN RAISE EXCEPTION 'F1_A10_FORCE_RLS_MISSING %',t; END IF;
 END LOOP;
 FOREACH sig IN ARRAY ARRAY['canone_ops.can_use_feature(uuid,text)','canone_ops.srs_due_private_ci(uuid,integer)','canone_ops.exam_start(uuid)','canone_ops.exam_answer(uuid,integer,text)','canone_ops.exam_finish(uuid)','canone_ops.exam_reveal(uuid)','canone_ops.exam_to_srs(uuid,integer)'] LOOP
 p:=to_regprocedure(sig);
 SELECT proowner INTO owner_id FROM pg_proc WHERE oid=p;
 IF EXISTS(SELECT 1 FROM pg_class WHERE relowner=owner_id AND relkind IN ('r','p')) OR EXISTS(SELECT 1 FROM pg_namespace WHERE nspowner=owner_id) THEN RAISE EXCEPTION 'F1_A10_OWNER_DDL_CONTROL %',sig; END IF;
 IF EXISTS(SELECT 1 FROM pg_proc q,LATERAL aclexplode(COALESCE(q.proacl,acldefault('f',q.proowner))) a WHERE q.oid=p AND a.grantee=0 AND a.privilege_type='EXECUTE') THEN RAISE EXCEPTION 'F1_A10_PUBLIC_EXECUTE %',sig; END IF;
 IF EXISTS(SELECT 1 FROM pg_auth_members WHERE member=owner_id OR roleid=owner_id) THEN RAISE EXCEPTION 'F1_A10_ROLE_MEMBERSHIP %',sig; END IF;
 END LOOP;
 SELECT count(*) INTO n FROM pg_policy WHERE polname IN ('f1_ent_owner','f1_sub_owner','f1_plan_owner','f1_feature_owner','f1_srs_owner_read','f1_srs_subject_read','f1_start_form','f1_start_track','f1_start_edition','f1_start_key','f1_start_attempt_insert','f1_start_attempt_read','f1_finish_read','f1_finish_write','f1_answer_attempt_read','f1_answer_attempt_write','f1_answer_form','f1_answer_key','f1_answer_entry','f1_answer_read','f1_answer_insert','f1_answer_update','f1_reveal_attempt','f1_reveal_answer','f1_reveal_key','f1_reveal_entry','f1_srs_material_attempt','f1_srs_material_lock','f1_srs_material_answer','f1_srs_material_receipt_read','f1_srs_material_receipt_insert','f1_srs_material_event_read','f1_srs_material_event_insert','f1_srs_material_state_read','f1_srs_material_state_insert','f1_srs_material_state_update');
 IF n<>36 THEN RAISE EXCEPTION 'F1_A10_POLICY_COUNT %',n; END IF;
END $a10$;
INSERT INTO auth.users(id) VALUES ('68686868-6868-4686-8686-686868686868'),('69696969-6969-4696-8696-696969696969');
INSERT INTO canone_commerce.entitlement(user_id,feature_key,source,expires_at) VALUES ('68686868-6868-4686-8686-686868686868','cfc.exam','admin',now()+interval '2 hours');
SELECT set_config('canone.ci.a8_form',COALESCE((SELECT f.id::text FROM canone_learning.exam_form f JOIN canone_taxonomy.exam_track t ON t.id=f.exam_track_id JOIN canone_taxonomy.exam_edition e ON e.id=t.exam_edition_id JOIN canone_learning.answer_key k ON k.exam_form_id=f.id JOIN canone_learning.answer_key_entry ke ON ke.answer_key_id=k.id AND ke.ordinal=1 AND NOT ke.is_annulled WHERE e.status='realizada' AND k.status='definitivo' ORDER BY f.id LIMIT 1),''),true);
SET LOCAL ROLE service_role;
SELECT set_config('request.jwt.claim.sub','68686868-6868-4686-8686-686868686868',true);
DO $flow$ DECLARE a uuid; ev uuid; n integer; BEGIN
 IF NOT canone_ops.can_use_feature(auth.uid(),'cfc.exam') THEN RAISE EXCEPTION 'F1_A8_ENTITLEMENT'; END IF;
 a:=canone_ops.exam_start(current_setting('canone.ci.a8_form')::uuid);
 PERFORM set_config('canone.ci.a8_attempt',a::text,true);
 PERFORM canone_ops.exam_answer(a,1,'A');
 BEGIN PERFORM * FROM canone_ops.exam_reveal(a); RAISE EXCEPTION 'F1_A8_EARLY_REVEAL'; EXCEPTION WHEN SQLSTATE '42501' THEN NULL; END;
 PERFORM * FROM canone_ops.exam_finish(a);
 SELECT count(*) INTO n FROM canone_ops.exam_reveal(a);
 IF n<>1 THEN RAISE EXCEPTION 'F1_A8_REVEAL_COUNT %',n; END IF;
 ev:=canone_ops.exam_to_srs(a,1);
 IF ev IS NULL OR ev IS DISTINCT FROM canone_ops.exam_to_srs(a,1) THEN RAISE EXCEPTION 'F1_A8_RECEIPT'; END IF;
 PERFORM * FROM canone_ops.srs_due_private_ci(NULL,50);
END $flow$;
SELECT set_config('request.jwt.claim.sub','69696969-6969-4696-8696-696969696969',true);
DO $negative$ DECLARE a uuid:=current_setting('canone.ci.a8_attempt')::uuid; BEGIN
 IF canone_ops.can_use_feature('68686868-6868-4686-8686-686868686868','cfc.exam') THEN RAISE EXCEPTION 'F1_A8_ENTITLEMENT_LEAK'; END IF;
 BEGIN PERFORM canone_ops.exam_answer(a,1,'B'); RAISE EXCEPTION 'F1_A8_ANSWER_LEAK'; EXCEPTION WHEN SQLSTATE '23503' THEN NULL; END;
 BEGIN PERFORM * FROM canone_ops.exam_finish(a); RAISE EXCEPTION 'F1_A8_FINISH_LEAK'; EXCEPTION WHEN SQLSTATE '23503' THEN NULL; END;
 BEGIN PERFORM * FROM canone_ops.exam_reveal(a); RAISE EXCEPTION 'F1_A8_REVEAL_LEAK'; EXCEPTION WHEN SQLSTATE '23503' THEN NULL; END;
 BEGIN PERFORM canone_ops.exam_to_srs(a,1); RAISE EXCEPTION 'F1_A8_SRS_LEAK'; EXCEPTION WHEN SQLSTATE '23503' THEN NULL; END;
 BEGIN PERFORM * FROM canone_ops.srs_due_private_ci(NULL,50); RAISE EXCEPTION 'F1_A8_DUE_LEAK'; EXCEPTION WHEN SQLSTATE '42501' THEN NULL; END;
END $negative$;
RESET ROLE;
DO $receipt$ BEGIN
 IF (SELECT count(*) FROM canone_learning.exam_review_receipt WHERE attempt_id=current_setting('canone.ci.a8_attempt')::uuid)<>1 THEN RAISE EXCEPTION 'F1_A8_DUPLICATE_RECEIPT'; END IF;
END $receipt$;
ROLLBACK;
SQL
} | pg
echo PASS_F1_A8_SIMULTANEOUS_SEVEN_OWNERS
[[ "$(db "SELECT count(*) FROM pg_roles WHERE rolname IN ('canone_srs_owner_ci','canone_entitlement_owner_ci','canone_exam_start_owner_ci','canone_exam_finish_owner_ci','canone_exam_answer_owner_ci','canone_exam_reveal_owner_ci','canone_exam_srs_owner_ci');")" == 0 ]] || { echo FAIL_F1_A10_ROLE_RESIDUE;exit 1; }
[[ "$(db "SELECT count(*) FROM auth.users WHERE id IN ('68686868-6868-4686-8686-686868686868','69696969-6969-4696-8696-696969696969');")" == 0 ]] || { echo FAIL_F1_A10_FIXTURE_RESIDUE;exit 1; }
echo PASS_F1_A10_RUNTIME_OWNER_AUDIT roles=7 policies=36 rollback=clean
[[ "$(db "SELECT count(*) FROM auth.users WHERE id IN ('66666666-6666-4666-8666-666666666666','77777777-7777-4777-8777-777777777777');")" == 0 ]] ||
 { echo FAIL_TEST_FIXTURE_PERSISTED;exit 1; }
echo PASS_F1_NS01_SRS_DUE_CANDIDATE two_users=isolated browser=denied entitlement=revoked limit=bounded

# A13: committed installation, restart of connection, exact reversal, reinstall.
a13_baseline=$(db "SELECT p.oid::regprocedure::text||'|'||r.rolname||'|'||COALESCE(p.proacl::text,'NULL') FROM pg_proc p JOIN pg_roles r ON r.oid=p.proowner WHERE p.oid IN ('canone_ops.can_use_feature(uuid,text)'::regprocedure,'canone_ops.srs_due_private_ci(uuid,integer)'::regprocedure,'canone_ops.exam_start(uuid)'::regprocedure,'canone_ops.exam_finish(uuid)'::regprocedure,'canone_ops.exam_answer(uuid,integer,text)'::regprocedure,'canone_ops.exam_reveal(uuid)'::regprocedure,'canone_ops.exam_to_srs(uuid,integer)'::regprocedure) ORDER BY 1;")
a13_check_installed(){
 pg <<'SQL'
DO $a13$ DECLARE n integer; BEGIN
 SELECT count(*) INTO n FROM pg_proc p JOIN pg_roles r ON r.oid=p.proowner WHERE (p.oid,r.rolname) IN (('canone_ops.can_use_feature(uuid,text)'::regprocedure,'canone_entitlement_owner_ci'),('canone_ops.srs_due_private_ci(uuid,integer)'::regprocedure,'canone_srs_owner_ci'),('canone_ops.exam_start(uuid)'::regprocedure,'canone_exam_start_owner_ci'),('canone_ops.exam_finish(uuid)'::regprocedure,'canone_exam_finish_owner_ci'),('canone_ops.exam_answer(uuid,integer,text)'::regprocedure,'canone_exam_answer_owner_ci'),('canone_ops.exam_reveal(uuid)'::regprocedure,'canone_exam_reveal_owner_ci'),('canone_ops.exam_to_srs(uuid,integer)'::regprocedure,'canone_exam_srs_owner_ci')) AND NOT(r.rolsuper OR r.rolbypassrls OR r.rolcanlogin OR r.rolinherit);
 IF n<>7 THEN RAISE EXCEPTION 'A13_DURABLE_OWNER_COUNT %',n; END IF;
 IF (SELECT count(*) FROM canone_owner_install_ci.previous_owner)<>7 THEN RAISE EXCEPTION 'A13_BASELINE_MISSING'; END IF;
END $a13$;
SQL
}
a13_check_reversed(){
 [[ "$(db "SELECT p.oid::regprocedure::text||'|'||r.rolname||'|'||COALESCE(p.proacl::text,'NULL') FROM pg_proc p JOIN pg_roles r ON r.oid=p.proowner WHERE p.oid IN ('canone_ops.can_use_feature(uuid,text)'::regprocedure,'canone_ops.srs_due_private_ci(uuid,integer)'::regprocedure,'canone_ops.exam_start(uuid)'::regprocedure,'canone_ops.exam_finish(uuid)'::regprocedure,'canone_ops.exam_answer(uuid,integer,text)'::regprocedure,'canone_ops.exam_reveal(uuid)'::regprocedure,'canone_ops.exam_to_srs(uuid,integer)'::regprocedure) ORDER BY 1;")" == "$a13_baseline" ]] || { echo FAIL_A13_BASELINE_DRIFT; exit 1; }
 [[ "$(db "SELECT count(*) FROM pg_roles WHERE rolname IN ('canone_entitlement_owner_ci','canone_srs_owner_ci','canone_exam_start_owner_ci','canone_exam_finish_owner_ci','canone_exam_answer_owner_ci','canone_exam_reveal_owner_ci','canone_exam_srs_owner_ci');")" == 0 ]] || { echo FAIL_A13_ROLE_RESIDUE; exit 1; }
 [[ "$(db "SELECT count(*) FROM pg_namespace WHERE nspname='canone_owner_install_ci';")" == 0 ]] || { echo FAIL_A13_SCHEMA_RESIDUE; exit 1; }
}
for cycle in 1 2; do
 pg < 'staging/supabase/runtime/012_owner_install_rehearsal.candidate.sql.txt'
 a13_check_installed
 pg < 'tests/sql/f1_a15_owner_permissions_ephemeral.sql'
 echo PASS_F1_A15_EFFECTIVE_COLUMN_MATRIX
 # A second install over active owners must fail and leave the installation intact.
 if pg < 'staging/supabase/runtime/012_owner_install_rehearsal.candidate.sql.txt' >/tmp/canone-a13-duplicate.log 2>&1; then echo FAIL_A13_DUPLICATE_INSTALL; exit 1; fi
 a13_check_installed
 pg < 'staging/supabase/runtime/013_owner_reversal_rehearsal.candidate.sql.txt'
 a13_check_reversed
done
rm -f /tmp/canone-a13-duplicate.log
echo PASS_F1_A13_INSTALL_REVERSE_REINSTALL cycles=2 owners=7
