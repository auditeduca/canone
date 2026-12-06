-- F1-B integrated probes; requires 014 setup in same session.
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
