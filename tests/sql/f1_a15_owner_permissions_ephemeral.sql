-- A15: exhaustive effective column ACL check for seven owners on all Cânone domain tables.
-- Run only after the guarded A11 install, before A12 reversal.
BEGIN;
SET LOCAL search_path=pg_catalog;
CREATE TEMP TABLE expected_a15(role_name text,relation_name text,privilege text,columns text[]) ON COMMIT DROP;
INSERT INTO expected_a15 VALUES
('canone_entitlement_owner_ci','canone_commerce.entitlement','SELECT',ARRAY['user_id','feature_key','source','revoked_at','expires_at']::text[]),
('canone_entitlement_owner_ci','canone_commerce.subscription','SELECT',ARRAY['user_id','plan_id','status','current_period_start','current_period_end','trial_ends_at']::text[]),
('canone_entitlement_owner_ci','canone_commerce.plan','SELECT',ARRAY['id','is_active']::text[]),
('canone_entitlement_owner_ci','canone_commerce.plan_feature','SELECT',ARRAY['plan_id','feature_key','enabled']::text[]),
('canone_srs_owner_ci','canone_learning.user_item_state','SELECT',ARRAY['user_id','item_id','due_at','state','stability_days','is_fragile','last_grade']::text[]),
('canone_srs_owner_ci','canone_learning.item_subject','SELECT',ARRAY['item_id','subject_id']::text[]),
('canone_exam_start_owner_ci','canone_learning.exam_form','SELECT',ARRAY['id','exam_track_id']::text[]),
('canone_exam_start_owner_ci','canone_taxonomy.exam_track','SELECT',ARRAY['id','exam_edition_id']::text[]),
('canone_exam_start_owner_ci','canone_taxonomy.exam_edition','SELECT',ARRAY['id','status']::text[]),
('canone_exam_start_owner_ci','canone_learning.answer_key','SELECT',ARRAY['exam_form_id','status']::text[]),
('canone_exam_start_owner_ci','canone_learning.exam_attempt','INSERT',ARRAY['user_id','exam_form_id']::text[]),
('canone_exam_start_owner_ci','canone_learning.exam_attempt','SELECT',ARRAY['id','user_id']::text[]),
('canone_exam_finish_owner_ci','canone_learning.exam_attempt','SELECT',NULL::text[]),
('canone_exam_finish_owner_ci','canone_learning.exam_attempt','UPDATE',ARRAY['status','finished_at']::text[]),
('canone_exam_answer_owner_ci','canone_learning.exam_attempt','SELECT',NULL::text[]),
('canone_exam_answer_owner_ci','canone_learning.exam_attempt','UPDATE',ARRAY['answered_count','correct_count','wrong_count','annulled_count']::text[]),
('canone_exam_answer_owner_ci','canone_learning.exam_form_item','SELECT',ARRAY['exam_form_id','ordinal','item_id']::text[]),
('canone_exam_answer_owner_ci','canone_learning.answer_key','SELECT',ARRAY['id','exam_form_id','status']::text[]),
('canone_exam_answer_owner_ci','canone_learning.answer_key_entry','SELECT',ARRAY['answer_key_id','ordinal','correct_option','is_annulled']::text[]),
('canone_exam_answer_owner_ci','canone_learning.exam_attempt_answer','SELECT',ARRAY['attempt_id','ordinal','item_id','chosen_option','verdict','answered_at']::text[]),
('canone_exam_answer_owner_ci','canone_learning.exam_attempt_answer','INSERT',ARRAY['attempt_id','ordinal','item_id','chosen_option','verdict']::text[]),
('canone_exam_answer_owner_ci','canone_learning.exam_attempt_answer','UPDATE',ARRAY['chosen_option','verdict','answered_at']::text[]),
('canone_exam_reveal_owner_ci','canone_learning.exam_attempt','SELECT',NULL::text[]),
('canone_exam_reveal_owner_ci','canone_learning.exam_attempt_answer','SELECT',ARRAY['attempt_id','ordinal','chosen_option','verdict']::text[]),
('canone_exam_reveal_owner_ci','canone_learning.answer_key','SELECT',ARRAY['id','exam_form_id','status']::text[]),
('canone_exam_reveal_owner_ci','canone_learning.answer_key_entry','SELECT',ARRAY['answer_key_id','ordinal','correct_option','is_annulled']::text[]),
('canone_exam_srs_owner_ci','canone_learning.exam_attempt','SELECT',NULL::text[]),
('canone_exam_srs_owner_ci','canone_learning.exam_attempt','UPDATE',ARRAY['id']::text[]),
('canone_exam_srs_owner_ci','canone_learning.exam_attempt_answer','SELECT',ARRAY['attempt_id','ordinal','item_id','verdict']::text[]),
('canone_exam_srs_owner_ci','canone_learning.exam_review_receipt','SELECT',ARRAY['attempt_id','ordinal','review_event_id','user_id']::text[]),
('canone_exam_srs_owner_ci','canone_learning.exam_review_receipt','INSERT',ARRAY['attempt_id','ordinal','review_event_id','user_id']::text[]),
('canone_exam_srs_owner_ci','canone_learning.review_event','SELECT',ARRAY['id','user_id']::text[]),
('canone_exam_srs_owner_ci','canone_learning.review_event','INSERT',ARRAY['user_id','item_id','grade','basis','correct','algorithm_version']::text[]),
('canone_exam_srs_owner_ci','canone_learning.user_item_state','SELECT',ARRAY['user_id','item_id','state','stability_days','difficulty','due_at','last_review_at','last_grade','last_interval_days','repetitions','lapses','fragile_streak','algorithm_version']::text[]),
('canone_exam_srs_owner_ci','canone_learning.user_item_state','INSERT',ARRAY['user_id','item_id','state','stability_days','difficulty','due_at','last_review_at','last_grade','last_interval_days','repetitions','lapses','algorithm_version']::text[]),
('canone_exam_srs_owner_ci','canone_learning.user_item_state','UPDATE',ARRAY['state','stability_days','difficulty','due_at','last_review_at','last_grade','last_interval_days','repetitions','lapses','fragile_streak','algorithm_version']::text[]);
DO $a15$
DECLARE r text; col record; op text; expected boolean; actual boolean; rel record;
BEGIN
 FOREACH r IN ARRAY ARRAY['canone_srs_owner_ci','canone_entitlement_owner_ci','canone_exam_start_owner_ci','canone_exam_finish_owner_ci','canone_exam_answer_owner_ci','canone_exam_reveal_owner_ci','canone_exam_srs_owner_ci'] LOOP
 FOR col IN SELECT c.oid,a.attnum,a.attname::text AS column_name,n.nspname||'.'||c.relname AS relation_name FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace JOIN pg_attribute a ON a.attrelid=c.oid WHERE n.nspname LIKE 'canone!_%' ESCAPE '!' AND c.relkind IN ('r','p') AND a.attnum>0 AND NOT a.attisdropped LOOP
 FOREACH op IN ARRAY ARRAY['SELECT','INSERT','UPDATE','REFERENCES'] LOOP
 SELECT EXISTS(SELECT 1 FROM pg_temp.expected_a15 e WHERE e.role_name=r AND e.relation_name=col.relation_name AND e.privilege=op AND (e.columns IS NULL OR col.column_name=ANY(e.columns))) INTO expected;
 actual:=has_column_privilege(r,col.oid,col.attnum,op);
 IF actual IS DISTINCT FROM expected THEN RAISE EXCEPTION 'A15_COLUMN_ACL % %.% % expected=% actual=%',r,col.relation_name,col.column_name,op,expected,actual; END IF;
 END LOOP;
 END LOOP;
 FOR rel IN SELECT c.oid,n.nspname||'.'||c.relname AS relation_name FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace WHERE n.nspname LIKE 'canone!_%' ESCAPE '!' AND c.relkind IN ('r','p') LOOP
 IF has_table_privilege(r,rel.oid,'DELETE,TRUNCATE,TRIGGER') THEN RAISE EXCEPTION 'A15_EXCESS_TABLE_ACL % %',r,rel.relation_name; END IF;
 END LOOP;
 END LOOP;
END $a15$;
ROLLBACK;
