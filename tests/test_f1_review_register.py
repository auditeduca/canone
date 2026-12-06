import copy
import importlib.util
from pathlib import Path
import unittest
S=importlib.util.spec_from_file_location("review",Path(__file__).resolve().parents[1]/"tools/f1_review_register.py")
M=importlib.util.module_from_spec(S);S.loader.exec_module(M)
class ReviewTests(unittest.TestCase):
    def setUp(self):
        self.q=M.read("CANONE_NS01_CLOSURE_QUEUE.json")
        self.o=M.read("F1_CI157_EVIDENCE_OVERLAY.json")
        self.r=M.read("F1_INDIVIDUAL_REVIEW_REGISTER.json")
    def test_baseline(self):
        self.assertEqual(M.verify(self.r,self.q,self.o)["formal_closed"],0)
    def test_fake_approval(self):
        self.r["entries"][0]["reviewer_signoff"]="fabricated"
        with self.assertRaises(ValueError):M.verify(self.r,self.q,self.o)
    def test_missing_row(self):
        self.r["entries"].pop()
        with self.assertRaises(ValueError):M.verify(self.r,self.q,self.o)
    def test_hash_drift(self):
        self.o["entries"][0]["source_sha256"]="0"*64
        with self.assertRaises(ValueError):M.verify(self.r,self.q,self.o)
    def test_duplicate(self):
        self.q["entries"][1]=copy.deepcopy(self.q["entries"][0])
        with self.assertRaises(ValueError):M.verify(self.r,self.q,self.o)
