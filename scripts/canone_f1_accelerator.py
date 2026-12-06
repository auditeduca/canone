#!/usr/bin/env python3
"""Cânone F1 read-only evidence accelerator. No network, deploy, DB or write-back."""
import argparse
import concurrent.futures
import hashlib
import json
import re
import subprocess
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
BASE = ROOT / "inventories/s22"
EXPECTED = {"functions": 58, "triggers": 26, "views": 18, "policies": 80}

def require(ok, message):
    if not ok:
        raise ValueError(message)

def inventory():
    queue = json.loads((BASE / "CANONE_NS01_CLOSURE_QUEUE.json").read_text())["entries"]
    overlay = json.loads((BASE / "F1_CI157_EVIDENCE_OVERLAY.json").read_text())
    rows = overlay["entries"]
    q = {x["id"]: x for x in queue}
    o = {x["id"]: x for x in rows}
    require(len(q) == len(queue) == len(o) == len(rows) == 182 and q.keys() == o.keys(), "inventory identity mismatch")
    result = {}
    for category, total in EXPECTED.items():
        subset = [x for x in rows if x["category"] == category]
        require(len(subset) == total, "category count: " + category)
        linked = 0
        closed = 0
        for x in subset:
            y = q[x["id"]]
            require(x["category"] == y["category"] and x["source_sha256"] == y["source_sha256"] and re.fullmatch("[0-9a-f]{64}", x["source_sha256"]), "source identity: " + x["id"])
            ev = x.get("experimental_evidence")
            if ev:
                require(ev.get("marker") and ev.get("limitations"), "incomplete evidence: " + x["id"])
                linked += 1
            if y.get("closed_at"):
                require(y.get("reviewer_signoff") and y.get("ci_evidence_url") and y.get("decision"), "unsupported closure: " + x["id"])
                closed += 1
        result[category] = {"total": total, "linked": linked, "closed_recorded": closed}
    linked = sum(x["linked"] for x in result.values())
    require(linked == overlay["counts"]["explicit_experimental_links"], "overlay count mismatch")
    return {"categories": result, "linked": linked, "total": 182, "coverage_pct": round(100*linked/182, 2), "closed_recorded": sum(x["closed_recorded"] for x in result.values()), "pending": [x["id"] for x in rows if not x.get("experimental_evidence")], "runtime_blockers": overlay.get("open_runtime_blockers", [])}

def source_hashes():
    queue = json.loads((BASE / "CANONE_NS01_CLOSURE_QUEUE.json").read_text())["entries"]
    paths = {}
    for x in queue:
        for target in x.get("candidate_targets", []):
            path = (ROOT / target["source"]).resolve()
            require(path.is_relative_to(ROOT), "path escapes repository")
            paths.setdefault(path, set()).add(target["sha256"])
    mismatches = []
    for path, hashes in sorted(paths.items()):
        actual = hashlib.sha256(path.read_bytes()).hexdigest() if path.is_file() else None
        if hashes != {actual}:
            mismatches.append(str(path.relative_to(ROOT)))
    return {"checked": len(paths), "mismatches": mismatches, "status": "HOLD" if mismatches else "PASS"}

def shell_syntax():
    results = {}
    for name in ("pg17_f1_ns01_due.sh", "pg17_f1_a_integrated.sh", "pg17_f1_ab_integrated.sh", "pg17_ns03_http_real_pg.sh", "f1_cd_integrated.sh"):
        path = ROOT / "tests" / name
        p = subprocess.run(["bash", "-n", str(path)], capture_output=True, text=True, timeout=30)
        results[name] = {"status": "PASS" if p.returncode == 0 else "FAIL", "stderr": p.stderr[:4000]}
    return {"status": "PASS" if all(x["status"] == "PASS" for x in results.values()) else "FAIL", "scripts": results}

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--strict", action="store_true", help="fail on open gates; never authorizes deployment")
    args = parser.parse_args()
    jobs = {"inventory": inventory, "candidate_hashes": source_hashes, "shell_syntax": shell_syntax}
    started = time.monotonic()
    report = {"mode": "READ_ONLY_NO_GO", "checks": {}, "errors": {}}
    with concurrent.futures.ThreadPoolExecutor(max_workers=3) as pool:
        futures = {name: pool.submit(fn) for name, fn in jobs.items()}
        for name, future in futures.items():
            try:
                report["checks"][name] = future.result()
            except Exception as exc:
                report["errors"][name] = str(exc)
    inv = report["checks"].get("inventory", {})
    blocked = bool(report["errors"] or inv.get("closed_recorded") != 182 or inv.get("runtime_blockers") or any(v.get("status") in ("FAIL","HOLD") for v in report["checks"].values()))
    report["f1_gate"] = "HOLD" if blocked else "REVIEW_REQUIRED"
    report["deployment"] = "NO_GO"
    report["duration_seconds"] = round(time.monotonic()-started, 3)
    print(json.dumps(report, ensure_ascii=False, indent=2))
    return 1 if report["errors"] or any(v.get("status") in ("FAIL","HOLD") for v in report["checks"].values()) or (args.strict and blocked) else 0

if __name__ == "__main__":
    raise SystemExit(main())
