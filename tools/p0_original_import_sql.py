#!/usr/bin/env python3
"""Generate a rollback-only import probe using the existing guarded corpus importer."""
import json,hashlib,sys
from pathlib import Path
ROOT=Path(__file__).resolve().parents[1]
bank=json.loads((ROOT/"content/cfc/p0_original_question_bank_v1.json").read_text())
assert bank["scope"]=="synthetic_ci" and bank["publication"]=="NO_GO"
payload={"schema_version":1,"scope":"synthetic_ci","id":"p0-original-v1","ano":2026,"edicao":1,"tipo_prova":"T01","exam_type":"Suf","banca":"Original synthetic pilot","gabarito_type":"preliminary","rights_status":"synthetic_only","questoes":bank["questoes"]}
raw=json.dumps(payload,ensure_ascii=False,separators=(",",":")).encode()
digest=hashlib.sha256(raw).hexdigest()
print("DO $pilot$ DECLARE p jsonb;b uuid;fm uuid; BEGIN")
print("p:=convert_from(decode('%s','hex'),'UTF8')::jsonb||jsonb_build_object('source_sha256','%s');"%(raw.hex(),digest))
print("""b:=canone_ops.stage_corpus_ci(p);
fm:=canone_ops.import_corpus_v1_ci(b);
IF fm IS DISTINCT FROM canone_ops.import_corpus_v1_ci(b) THEN RAISE EXCEPTION 'P0_REPLAY'; END IF;
IF (SELECT count(*) FROM canone_learning.exam_form_item WHERE exam_form_id=fm)<>20 THEN RAISE EXCEPTION 'P0_IMPORT_COUNT'; END IF;
IF (SELECT count(*) FROM canone_learning.exam_form_item fi JOIN canone_learning.item_option o ON o.item_id=fi.item_id WHERE fi.exam_form_id=fm)<>80 THEN RAISE EXCEPTION 'P0_OPTION_COUNT'; END IF;
IF (SELECT count(*) FROM canone_learning.answer_key_entry e JOIN canone_learning.answer_key k ON k.id=e.answer_key_id WHERE k.exam_form_id=fm AND k.status='preliminar')<>20 THEN RAISE EXCEPTION 'P0_KEY_COUNT'; END IF;
IF EXISTS(SELECT 1 FROM canone_learning.exam_form_item fi JOIN canone_learning.item i ON i.id=fi.item_id JOIN canone_editorial.content_item c ON c.id=i.content_item_id WHERE fi.exam_form_id=fm AND c.state<>'rascunho') THEN RAISE EXCEPTION 'P0_PUBLICATION'; END IF;
END $pilot$;
""")
if sys.argv[1:]==["--commit-ephemeral"]: print("COMMIT;")
elif not sys.argv[1:]: print("ROLLBACK;")
else: raise SystemExit("INVALID_MODE")
