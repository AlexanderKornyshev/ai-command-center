import unittest
from limits import *

class Reports(unittest.TestCase):
    def test_report(self):
        data=dict(usage=dict(input_tokens=0,output_tokens=0),subtype="success",
                  result="Current session: 17% used · resets Dec 4, 1:19pm (UTC)")
        row=claude(data)[0]
        self.assertEqual(row["remaining"],83)
        self.assertEqual(row["reset"],reset_date("Dec 4 at 1:19pm (UTC)"))
        self.assertIsNotNone(row["reset"])
        data["usage"]["input_tokens"]=10
        self.assertEqual(claude(data),[])

    def test_codex(self):
        data={"rateLimitsByLimitId":{"codex":{"primary":dict(usedPercent=42,windowDurationMins=10080)}}}
        self.assertEqual(codex(data)[0]["remaining"],58)
        self.assertEqual(codex({}),[])

    def test_guard(self):
        with self.assertRaises(ValueError):window("Неделя",-1,None)
        with self.assertRaises(ValueError):choose({"Codex":[window("Сессия",100,900)]},10)
        with self.assertRaises(ValueError):choose({"Codex":[window("Неделя",0,1)]},10)
        self.assertEqual(choose({"Codex":[window("Неделя",99,11)],CLAUDE:[window("Неделя",30,2000)]},10),CLAUDE)

if __name__=='__main__':unittest.main()
