#!/usr/bin/env python3
"""F1 D/E: verify the initial individual review register; never grant closure."""
import json
from pathlib import Path
ROOT=Path(__file__).resolve().parents[1]
BASE=ROOT/"inventories/s22"
NULL_FIELDS=("semantic_decision","individual_positive_evidence","individual_negative_evidence","rollback_evidence","reviewer_signoff","reviewed_commit","closed_at")
def read(name):
    return json.loads((BASE/name).read_text(encoding="utf-8"))
def require(ok,msg):
    if not ok:
        raise ValueError(msg)
def build(queue,overlay):
    q=queue["entries"]; e=overlay["entries"]; byid={x["id"]:x for x in e}
    require(len(q)==len(e)==len(byid)==len({x["id"] for x in q})==182,"inventory identity")
    require(set(byid)=={x["id"] for x in q},"identity set")
    rows=[]
    for x in q:
        y=byid[x["id"]]
        require(x["source_sha256"]==y["source_sha256"] and x["category"]==y["category"],"source mismatch: "+x["id"])
        require(bool(y.get("experimental_evidence")),"missing experimental link: "+x["id"])
        row={k:x[k] for k in ("id","category","source","line","source_sha256","priority","workstream","risk_tags","inventory_status","candidate_targets","required_evidence","allowed_closure_decisions")}
        row.update(experimental_evidence=y["experimental_evidence"],review_route="REVIEW_EXISTING_TARGET" if x["candidate_targets"] else "IDENTIFY_TARGET_OR_JUSTIFY_EXCLUSION",state="HOLD_INDEPENDENT_REVIEW")
        row.update({k:None for k in NULL_FIELDS})
        rows.append(row)
    n=sum(bool(x["candidate_targets"]) for x in rows)
    return {"schema_version":1,"project":"auditeduca/canone","production":"NO_GO","baseline":"OPEN_REVIEW_REGISTER","counts":{"total":182,"with_candidate_targets":n,"without_candidate_targets":182-n,"experimental_links":182,"formal_closed":0},"entries":rows}
def verify(register,queue,overlay):
    expected=build(queue,overlay)
    require(register==expected,"review register drift or unsupported closure")
    return expected["counts"]
def main():
    counts=verify(read("F1_INDIVIDUAL_REVIEW_REGISTER.json"),read("CANONE_NS01_CLOSURE_QUEUE.json"),read("F1_CI157_EVIDENCE_OVERLAY.json"))
    print("PASS_F1_INDIVIDUAL_REVIEW_REGISTER",json.dumps(counts,sort_keys=True))
if __name__=="__main__":
    main()
