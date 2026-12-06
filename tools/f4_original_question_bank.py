#!/usr/bin/env python3
"""Original educational pilot; validation is not expert or normative approval."""
import json,hashlib
from pathlib import Path
ROOT=Path(__file__).resolve().parents[1]
BANK=ROOT/"content/cfc/p0_original_question_bank_v1.json"
def check(bank,objectives,expected=20):
    assert bank["publication"]=="NO_GO" and bank["scope"]=="synthetic_ci"
    assert bank["source_type"]=="ORIGINAL_GENERATED_FICTITIOUS_CASES"
    rows=bank["questoes"]
    assert len(rows)==expected and len({x["id"] for x in rows})==expected and len({x["enunciado"] for x in rows})==expected
    for i,x in enumerate(rows,1):
        assert x["numero"]==i and x["objective_id"] in objectives
        assert x["editorial_review"]=="HOLD_EXPERT" and x["rights"]=="ORIGINAL_GENERATED_TEST_ONLY"
        opts=x["alternativas"]
        assert set(opts)==set("ABCD") and len(set(opts.values()))==4
        assert x["gabarito"] in opts and x["explicacao"].strip()
        correct=int(opts[x["gabarito"]].removeprefix("R$ ").replace(".","").split(",")[0])
        assert correct==x["expected_value_brl"]
    return len(rows)
def load():
    b=json.loads(BANK.read_text(encoding="utf8"))
    p=json.loads((ROOT/"governance/f4_learning_objectives_pilot_v1.json").read_text())
    return b,{o["id"] for g in p["groups"] for o in g["objectives"]}
def main():
    b,o=load()
    print("PASS_F4_ORIGINAL_BANK",check(b,o),"sha256="+hashlib.sha256(BANK.read_bytes()).hexdigest(),"publication=NO_GO")
    v2=ROOT/"content/cfc/p0_original_question_bank_v2.json"
    expanded=json.loads(v2.read_text(encoding="utf8"))
    assert expanded["questoes"][:20]==b["questoes"]
    print("PASS_I04_EXPANDED_BANK",check(expanded,o,40),"sha256="+hashlib.sha256(v2.read_bytes()).hexdigest(),"publication=NO_GO")
if __name__=="__main__":main()
