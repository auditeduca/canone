import json
from pathlib import Path
ROOT=Path(__file__).resolve().parents[1]
BASE=ROOT/"inventories/s22"
def read(n): return json.loads((BASE/n).read_text())
def main():
    prev={x["id"]:x for x in read("F1_126_SUCCESSOR_RECONCILIATION.json")["entries"] if not x["candidate"]}
    reg=read("F1_68_REMAINING_CONTRACTS.json")
    rows=reg["entries"]
    assert len(rows)==len(prev)==len({x["id"] for x in rows})==68
    assert {x["id"] for x in rows}==set(prev)
    assert reg["production"]=="NO_GO" and reg["formal_closure"]=="HOLD"
    counts={}
    for x in rows:
        assert x["source_sha256"]==prev[x["id"]]["source_sha256"] and x["limitations"]
        counts[x["route"]]=counts.get(x["route"],0)+1
        p=(ROOT/x["candidate"]["path"]).resolve()
        assert p.is_relative_to(ROOT)
        assert x["candidate"]["anchor"] in [s.strip() for s in p.read_text().splitlines()],x["id"]
    assert counts=={"EXISTING_OWNER_POLICY":2,"RESTRICTIVE_LEGACY_BOUNDARY_CANDIDATE":65,"PRIVATE_CURRENT_KEY_CANDIDATE":1}
    print("PASS_F1_68_RECONCILIATION_REGISTER",counts)
if __name__=="__main__":main()
