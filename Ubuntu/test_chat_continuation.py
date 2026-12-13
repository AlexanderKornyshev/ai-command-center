import unittest
from unittest.mock import Mock
from desk import Desk, continuation_parts, shorten, compose
from development import excerpt
from opencode_jobs import REPORT_GUIDE

class ChatContinuation(unittest.TestCase):
    def test_role_language_only_in_preview_and_when_it_fits(self):
        source="Добавь строку «Open the file»"
        request,packet=compose(self.card,source,[])
        self.assertIn(REPORT_GUIDE,packet)
        self.assertTrue(packet.endswith(source))
        self.assertEqual(request["raw"],source)
        self.assertNotIn(REPORT_GUIDE,str(request))
        self.assertNotIn(REPORT_GUIDE,compose(dict(self.card,mode="auto"),source,[])[1])
        full="ю"*3000
        self.assertEqual(compose(dict(mode="opencode",events=[]),full,[])[1],full)

    def test_pinned_plan_and_selected_lines_survive_history_compaction(self):
        base=dict(project='example',repo='owner/example',base='main',sha='a'*40,after='')
        c=dict(self.card,workPlan=dict(text='Согласованное требование',scope=base),
               materials=[excerpt(base,'note.md','first\nsecond\nthird',2,2)],
               original='о'*30000)
        req,prompt=compose(c,'Доработай',[])
        self.assertIn('Согласованное требование',prompt)
        self.assertIn('second',prompt)
        self.assertNotIn('third',prompt)
        self.assertGreater(req['omitted'],0)
        self.assertLessEqual(len(prompt.encode()),6000)
        Desk.record(None,c,**req)
        self.assertFalse(c['materials'][0]['pending'])
        self.assertIn('Согласованное требование',c['text'])

    def test_history_expands_only_when_supported(self):
        c=dict(self.card,original="ю"*20000,events=[dict(engine="Claude Code",answer="я"*18000)],turns=[])
        _,small=compose(c,"Проверить",[])
        _,large=compose(c,"Проверить",[],16000)
        self.assertLessEqual(len(small.encode()),6000)
        self.assertGreater(len(large.encode()),6000)
        self.assertLessEqual(len(large.encode()),16000)
        self.assertTrue(large.endswith("Проверить"))

    def test_large_source_excerpt_is_referred_by_lines_for_opencode(self):
        base=dict(project='example',repo='owner/example',base='main',sha='a'*40,after='')
        big='\n'.join('строка %d'%i for i in range(900))
        c=dict(self.card,materials=[excerpt(base,'big.md',big,1,900)])
        req,prompt=compose(c,'Проверь файл',[])
        self.assertEqual(req['referred'],1)
        self.assertIn('big.md · строки 1–900',prompt)
        self.assertNotIn('строка 500',prompt)
        Desk.record(None,c,**req)
        for mode in ('codex',):
            c2=dict(self.card,mode=mode,materials=[excerpt(base,'big.md',big,1,900)])
            req2,prompt2=compose(c2,'Проверь файл',[])
            self.assertNotIn('referred',req2)
            self.assertIn('строка 500',prompt2)

    def setUp(self):
        self.card = dict(original="Исходная задача", mode="opencode", title="Учебная карточка",
                         stage="review", draft="Доработай файл", text="Проверь",
                         events=[dict(engine="Claude Code", answer="Сверь даты")],
                         turns=[dict(text="Напиши", events=[dict(engine="Codex", answer="Готов текст",
                                                             content="Версия документа")])])

    def test_preview_through_card_dispatch(self):
        host = Mock()
        host.oc.limits = {"taskBytes":6000,"maxCalls":None}
        host.sites.pending = None
        host.busy = {}
        host.reading_files = set()
        host.cards = {"card":self.card}
        Desk.dispatch(host, dict(action="start",key="card"))
        packet = host.oc.prepare.call_args.args[-1]
        for expected in ["Исходная задача","Версия документа","Сверь даты","Доработай файл"]:
            self.assertIn(expected,packet)
        self.assertEqual(self.card["draft"],"Доработай файл")

    def test_site_answer_and_feedback_survive_shortening(self):
        self.card["turns"][0]["events"] = [dict(engine="ChatGPT · сайт",answer="План " + "я"*9000)]
        parts = continuation_parts(self.card)
        shorten(parts,200)
        joined = "".join(label+text+"\n" for label,text,_ in parts)
        self.assertLessEqual(len(joined.encode())+200,6000)
        self.assertIn("План",joined)
        self.assertIn("Сверь даты",joined)
