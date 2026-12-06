-- A distinct rollback-only test, no runtime role mapping.
CREATE TEMP TABLE f1_68_expected(rel text,policy text,role_name text,op text);
INSERT INTO f1_68_expected VALUES
('canone_commerce.plan','f1_legacy_pub_read_plan','canone_legacy_public_ci','SELECT'),
('canone_taxonomy.subject','f1_legacy_pub_read_subject','canone_legacy_public_ci','SELECT'),
('canone_taxonomy.subtopic','f1_legacy_pub_read_subtopic','canone_legacy_public_ci','SELECT'),
('canone_taxonomy.module','f1_legacy_pub_read_module','canone_legacy_public_ci','SELECT'),
('canone_editorial.content_item','f1_legacy_pub_read_content','canone_legacy_public_ci','SELECT'),
('canone_editorial.content_item_version','f1_legacy_pub_read_content_version','canone_legacy_public_ci','SELECT'),
('canone_editorial.content_relation','f1_legacy_pub_read_relation','canone_legacy_public_ci','SELECT'),
('canone_norms.norm','f1_legacy_pub_read_norm','canone_legacy_public_ci','SELECT'),
('canone_norms.norm_version','f1_legacy_pub_read_norm_version','canone_legacy_public_ci','SELECT'),
('canone_norms.norm_item','f1_legacy_pub_read_norm_item','canone_legacy_public_ci','SELECT'),
('canone_editorial.source','f1_legacy_pub_read_source','canone_legacy_public_ci','SELECT'),
('canone_learning.item','f1_legacy_pub_read_learning_item','canone_legacy_public_ci','SELECT'),
('canone_identity.consent','f1_legacy_sub_own_consent','canone_legacy_subscriber_ci','SELECT'),
('canone_identity.consent','f1_legacy_sub_insert_consent','canone_legacy_subscriber_ci','INSERT'),
('canone_identity.private_profile','f1_legacy_staff_read_account','canone_legacy_staff_ci','SELECT'),
('canone_identity.user_profile','f1_legacy_staff_read_profile','canone_legacy_staff_ci','SELECT'),
('canone_editorial.content_item','f1_legacy_staff_read_content','canone_legacy_staff_ci','SELECT'),
('canone_editorial.content_item','f1_legacy_staff_write_content','canone_legacy_staff_ci','ALL'),
('canone_editorial.content_item_version','f1_legacy_staff_read_version','canone_legacy_staff_ci','SELECT'),
('canone_editorial.content_item_version','f1_legacy_staff_write_version','canone_legacy_staff_ci','ALL'),
('canone_editorial.verification','f1_legacy_staff_read_verification','canone_legacy_staff_ci','SELECT'),
('canone_editorial.verification','f1_legacy_staff_write_verification','canone_legacy_staff_ci','ALL'),
('canone_admin.moderation_queue','f1_legacy_staff_read_moderation','canone_legacy_staff_ci','ALL'),
('canone_admin.support_access_grant','f1_legacy_staff_read_grant','canone_legacy_staff_ci','ALL'),
('canone_admin.support_access_grant','f1_legacy_staff_insert_grant','canone_legacy_staff_ci','INSERT'),
('canone_audit.audit_log','f1_legacy_staff_read_audit','canone_legacy_staff_ci','SELECT'),
('canone_audit.audit_log','f1_legacy_staff_insert_audit','canone_legacy_staff_ci','INSERT'),
('canone_ops.setting','f1_legacy_staff_read_ops','canone_legacy_staff_ci','SELECT'),
('canone_identity.private_profile','f1_legacy_admin_read_all_account','canone_legacy_admin_ci','SELECT'),
('canone_identity.user_profile','f1_legacy_admin_read_all_profile','canone_legacy_admin_ci','ALL'),
('canone_learning.review_event','f1_legacy_admin_all_learning','canone_legacy_admin_ci','ALL'),
('canone_learning.mastery','f1_legacy_admin_all_mastery','canone_legacy_admin_ci','ALL'),
('canone_commerce.subscription','f1_legacy_admin_all_subscription','canone_legacy_admin_ci','ALL'),
('canone_ops.setting','f1_legacy_admin_all_ops','canone_legacy_admin_ci','ALL'),
('canone_ops.integration','f1_legacy_admin_all_integration','canone_legacy_admin_ci','ALL'),
('canone_admin.support_access_grant','f1_legacy_admin_all_grant','canone_legacy_admin_ci','ALL'),
('canone_taxonomy.exam_track','f1_legacy_pub_read_exam_track','canone_legacy_public_ci','SELECT'),
('canone_learning.exam_form','f1_legacy_pub_read_exam_form','canone_legacy_public_ci','SELECT'),
('canone_taxonomy.exam_track','f1_legacy_sub_read_exam_track','canone_legacy_subscriber_ci','SELECT'),
('canone_learning.exam_form','f1_legacy_sub_read_exam_form','canone_legacy_subscriber_ci','SELECT'),
('canone_learning.exam_form_item','f1_legacy_sub_read_exam_form_item','canone_legacy_subscriber_ci','SELECT'),
('canone_taxonomy.exam_track','f1_legacy_staff_read_exam_track','canone_legacy_staff_ci','SELECT'),
('canone_taxonomy.exam_track','f1_legacy_staff_write_exam_track','canone_legacy_staff_ci','ALL'),
('canone_learning.exam_form','f1_legacy_staff_read_exam_form','canone_legacy_staff_ci','SELECT'),
('canone_learning.exam_form','f1_legacy_staff_write_exam_form','canone_legacy_staff_ci','ALL'),
('canone_learning.exam_form_item','f1_legacy_staff_read_exam_form_item','canone_legacy_staff_ci','SELECT'),
('canone_learning.exam_form_item','f1_legacy_staff_write_exam_form_item','canone_legacy_staff_ci','ALL'),
('canone_learning.answer_key','f1_legacy_staff_read_answer_key','canone_legacy_staff_ci','SELECT'),
('canone_learning.answer_key','f1_legacy_staff_write_answer_key','canone_legacy_staff_ci','ALL'),
('canone_learning.answer_key_entry','f1_legacy_staff_read_answer_key_entry','canone_legacy_staff_ci','SELECT'),
('canone_learning.answer_key_entry','f1_legacy_staff_write_answer_key_entry','canone_legacy_staff_ci','ALL'),
('canone_taxonomy.exam_track','f1_legacy_admin_read_exam_track','canone_legacy_admin_ci','SELECT'),
('canone_taxonomy.exam_track','f1_legacy_admin_write_exam_track','canone_legacy_admin_ci','ALL'),
('canone_learning.exam_form','f1_legacy_admin_read_exam_form','canone_legacy_admin_ci','SELECT'),
('canone_learning.exam_form','f1_legacy_admin_write_exam_form','canone_legacy_admin_ci','ALL'),
('canone_learning.exam_form_item','f1_legacy_admin_read_exam_form_item','canone_legacy_admin_ci','SELECT'),
('canone_learning.exam_form_item','f1_legacy_admin_write_exam_form_item','canone_legacy_admin_ci','ALL'),
('canone_learning.answer_key','f1_legacy_admin_read_answer_key','canone_legacy_admin_ci','SELECT'),
('canone_learning.answer_key','f1_legacy_admin_write_answer_key','canone_legacy_admin_ci','ALL'),
('canone_learning.answer_key_entry','f1_legacy_admin_read_answer_key_entry','canone_legacy_admin_ci','SELECT'),
('canone_learning.answer_key_entry','f1_legacy_admin_write_answer_key_entry','canone_legacy_admin_ci','ALL'),
('canone_learning.exam_attempt','f1_legacy_sub_own_attempt','canone_legacy_subscriber_ci','ALL'),
('canone_learning.exam_attempt_answer','f1_legacy_sub_own_attempt_answer','canone_legacy_subscriber_ci','ALL'),
('canone_learning.item_option','f1_legacy_staff_read_item_option','canone_legacy_staff_ci','SELECT'),
('canone_learning.item_option','f1_legacy_admin_read_item_option','canone_legacy_admin_ci','SELECT');
DO $audit$ DECLARE x record; b text; BEGIN
 IF (SELECT count(*) FROM f1_68_expected)<>65 THEN RAISE EXCEPTION 'F1_68_COUNT'; END IF;
 FOR x IN SELECT * FROM f1_68_expected LOOP
 IF NOT EXISTS(SELECT 1 FROM pg_policy p JOIN pg_class c ON c.oid=p.polrelid JOIN pg_roles r ON r.oid=ANY(p.polroles) WHERE p.polrelid=to_regclass(x.rel) AND p.polname=x.policy AND NOT p.polpermissive AND r.rolname=x.role_name AND c.relrowsecurity AND c.relforcerowsecurity AND p.polcmd=CASE x.op WHEN 'ALL' THEN '*' WHEN 'SELECT' THEN 'r' WHEN 'UPDATE' THEN 'w' WHEN 'INSERT' THEN 'a' END::"char" AND (p.polqual IS NULL OR pg_get_expr(p.polqual,p.polrelid)='false') AND (p.polwithcheck IS NULL OR pg_get_expr(p.polwithcheck,p.polrelid)='false')) THEN RAISE EXCEPTION 'F1_68_POLICY_MISMATCH %',x.policy; END IF;
 IF has_any_column_privilege(x.role_name,x.rel,'SELECT,INSERT,UPDATE,REFERENCES') OR has_table_privilege(x.role_name,x.rel,'DELETE,TRUNCATE,TRIGGER') THEN RAISE EXCEPTION 'F1_68_ROLE_ACL %',x.policy; END IF;
 FOREACH b IN ARRAY ARRAY['anon','authenticated','service_role'] LOOP
 IF pg_has_role(b,x.role_name,'MEMBER') THEN RAISE EXCEPTION 'F1_68_ROLE_MEMBERSHIP'; END IF;
 END LOOP;
 END LOOP;
 IF (SELECT count(*) FROM pg_policy WHERE polrelid='canone_identity.user_profile'::regclass AND polname IN ('canone_profile_self_select','canone_profile_self_update'))<>2 THEN RAISE EXCEPTION 'F1_68_PROFILE_POLICY'; END IF;
 FOREACH b IN ARRAY ARRAY['anon','authenticated','service_role'] LOOP
 IF has_function_privilege(b,'canone_learning.vigente_answer_key_ci(uuid)','EXECUTE') THEN RAISE EXCEPTION 'F1_68_KEY_ACL'; END IF;
 END LOOP;
END $audit$;
-- Reuse the known sample form and item, choose fixture-specific records.
DO $key_test$ DECLARE i uuid; f uuid; pos int; src uuid; pre uuid; def uuid; got record; BEGIN
 SELECT item_id,exam_form_id,ordinal INTO STRICT i,f,pos FROM canone_learning.exam_form_item WHERE exam_form_id='00000000-0000-4000-8000-000000000004' AND ordinal=1;
 SELECT source_id INTO STRICT src FROM canone_learning.answer_key WHERE exam_form_id=f AND status='definitivo';
 SELECT * INTO STRICT got FROM canone_learning.vigente_answer_key_ci(i);
 IF got.key_status<>'definitivo' OR got.correct_option<>'A' THEN RAISE EXCEPTION 'F1_68_DEFINITIVE'; END IF;
 IF EXISTS(SELECT 1 FROM canone_learning.vigente_answer_key_ci('ffffffff-ffff-4fff-8fff-ffffffffffff')) THEN RAISE EXCEPTION 'F1_68_UNKNOWN_ITEM'; END IF;
END $key_test$;
ROLLBACK;
