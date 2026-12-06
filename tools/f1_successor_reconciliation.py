#!/usr/bin/env python3
"""Verify provisional successor links; no semantic equivalence or closure implied."""
import json
from pathlib import Path
ROOT=Path(__file__).resolve().parents[1]
BASE=ROOT/"inventories/s22"
def read(name): return json.loads((BASE/name).read_text(encoding="utf-8"))
def verify():
    source={x["id"]:x for x in read("F1_INDIVIDUAL_REVIEW_REGISTER.json")["entries"] if not x["candidate_targets"]}
    reg=read("F1_126_SUCCESSOR_RECONCILIATION.json")
    rows=reg["entries"]
    assert len(rows)==len(source)==len({x["id"] for x in rows})==126
    assert {x["id"] for x in rows}==set(source)
    assert reg["production"]=="NO_GO"
    counts={}
    for row in rows:
        orig=source[row["id"]]
        assert row["source_sha256"]==orig["source_sha256"] and row["category"]==orig["category"]
        assert row["semantic_equivalence"]=="NOT_ASSERTED" and row["formal_closure"]=="HOLD"
        assert row["evidence"]["marker"]==orig["experimental_evidence"]["marker"]
        route=row["route"]; counts[route]=counts.get(route,0)+1
        assert route in ("CONCRETE_EXPERIMENTAL_SUCCESSOR","BOUNDARY_EVIDENCE_ONLY","SEMANTIC_TARGET_UNRESOLVED")
        assert bool(row["candidate"])==(route=="CONCRETE_EXPERIMENTAL_SUCCESSOR")
        for ref in (row["candidate"],row["evidence"]):
            if ref is None: continue
            path=(ROOT/ref["path"]).resolve()
            assert path.is_relative_to(ROOT)
            assert ref["anchor"] in [s.strip() for s in path.read_text(encoding="utf-8").splitlines()],row["id"]
    assert counts==reg["counts"]
    print("PASS_F1_126_SUCCESSOR_RECONCILIATION",json.dumps(counts,sort_keys=True))
if __name__=="__main__": verify()
