import unittest
from local import core, CLAUDE, ROLES

class Policy(unittest.TestCase):
    def test_order(self):
        self.assertEqual(core(mode='peerReview',codex=True)['steps'],[['Codex'],[CLAUDE]])
        self.assertEqual(core(mode='parallel')['steps'],[[CLAUDE,'Codex']])
        self.assertEqual(core(mode='sequence')['steps'],[[CLAUDE],['Codex']])
        self.assertEqual(len(core(mode='rounds')['steps']),4)

    def test_empty(self):
        with self.assertRaises(ValueError):
            core(events=[],roles=list(ROLES))

    def test_disagreement(self):
        with self.assertRaises(ValueError):
            core(decision='{"agreement":true,"answer":"Да","difference":"Нет"}')

if __name__=='__main__':
    unittest.main()
