#!/usr/bin/env python3
"""Verify the immutable A17 evidence handoff; never impersonate independent review."""
import hashlib,json,subprocess
from pathlib import Path
ROOT=Path(__file__).resolve().parents[1]
def main():
    m=json.loads((ROOT/"inventories/s22/F1_A17_REVIEW_HANDOFF.json").read_text())
    assert m["technical_evidence"]=="PASS" and m["independent_review"]=="HOLD" and m["production"]=="NO_GO"
    assert all(v is None for v in m["decision"].values())
    assert len(m["artifacts"])==9 and len({x["path"] for x in m["artifacts"]})==9
    for a in m["artifacts"]:
        p=(ROOT/a["path"]).resolve()
        assert p.is_relative_to(ROOT)
        b=p.read_bytes()
        oid=hashlib.sha1(b"blob "+str(len(b)).encode()+b"\0"+b).hexdigest()
        assert oid==a["git_blob"],"A17 evidence drift: "+a["path"]
    print("PASS_F1_A17_EVIDENCE_HANDOFF artifacts=9 independent_review=HOLD")
if __name__=="__main__": main()
