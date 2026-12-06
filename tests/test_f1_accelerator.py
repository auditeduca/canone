"""C: exercise accelerator fail-closed behavior without remote IO."""
import contextlib
import importlib.util
import io
import json
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[1]
SPEC = importlib.util.spec_from_file_location("accelerator", ROOT/"scripts/canone_f1_accelerator.py")
M = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(M)

class AcceleratorTests(unittest.TestCase):
    def invoke(self, strict=False, hash_status="PASS", syntax_status="PASS", inventory_error=False):
        inv = {"closed_recorded":0,"runtime_blockers":[{"id":"review"}]}
        output = io.StringIO()
        with patch.object(M,"inventory",side_effect=ValueError("injected inventory mismatch") if inventory_error else None,return_value=inv), patch.object(M,"source_hashes",return_value={"status":hash_status}), patch.object(M,"shell_syntax",return_value={"status":syntax_status}), patch("sys.argv",["accelerator"]+(["--strict"] if strict else [])), contextlib.redirect_stdout(output):
            code = M.main()
        return code,json.loads(output.getvalue())

    def test_baseline_hold_is_not_release(self):
        code, report = self.invoke()
        self.assertEqual(code,0)
        self.assertEqual(report["f1_gate"],"HOLD")
        self.assertEqual(report["deployment"],"NO_GO")

    def test_strict_hold_fails(self):
        self.assertEqual(self.invoke(strict=True)[0],1)

    def test_hash_drift_fails_even_non_strict(self):
        self.assertEqual(self.invoke(hash_status="HOLD")[0],1)

    def test_shell_failure_fails_even_non_strict(self):
        self.assertEqual(self.invoke(syntax_status="FAIL")[0],1)

    def test_inventory_exception_fails(self):
        code,report=self.invoke(inventory_error=True)
        self.assertEqual(code,1)
        self.assertIn("inventory",report["errors"])

    def test_real_candidate_hash_mutation_detected(self):
        with tempfile.TemporaryDirectory() as d:
            root=Path(d); base=root/"inventories"; base.mkdir()
            target=root/"sample.sql"; target.write_text("tampered")
            (base/"CANONE_NS01_CLOSURE_QUEUE.json").write_text(json.dumps({"entries":[{"candidate_targets":[{"source":"sample.sql","sha256":"0"*64}]}]}))
            with patch.object(M,"ROOT",root),patch.object(M,"BASE",base):
                self.assertEqual(M.source_hashes()["mismatches"],["sample.sql"])

if __name__=="__main__":
    unittest.main()
