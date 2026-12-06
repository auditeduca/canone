import copy,sys,unittest
from pathlib import Path
sys.path.insert(0,str(Path(__file__).resolve().parents[1]/"tools"))
from f4_original_question_bank import check,load
class OriginalBankTests(unittest.TestCase):
    def setUp(self): self.bank,self.obj=load()
    def test_baseline(self): self.assertEqual(check(self.bank,self.obj),20)
    def test_release_block(self):
        self.bank["publication"]="GO"
        with self.assertRaises(AssertionError):check(self.bank,self.obj)
    def test_wrong_key(self):
        q=self.bank["questoes"][0];q["gabarito"]="B" if q["gabarito"]=="A" else "A"
        with self.assertRaises(AssertionError):check(self.bank,self.obj)
    def test_unknown_objective(self):
        self.bank["questoes"][0]["objective_id"]="UNKNOWN"
        with self.assertRaises(AssertionError):check(self.bank,self.obj)
    def test_duplicate(self):
        self.bank["questoes"][1]=copy.deepcopy(self.bank["questoes"][0])
        with self.assertRaises(AssertionError):check(self.bank,self.obj)

    def test_expanded_bank(self):
        import json
        from f4_original_question_bank import ROOT
        expanded=json.loads((ROOT/'content/cfc/p0_original_question_bank_v2.json').read_text(encoding='utf8'))
        self.assertEqual(expanded['questoes'][:20],self.bank['questoes'])
        self.assertEqual(check(expanded,self.obj,40),40)
