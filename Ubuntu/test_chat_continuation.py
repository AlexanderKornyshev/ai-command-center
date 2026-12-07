import unittest
from unittest.mock import Mock
from desk import Desk, continuation_parts, shorten

class ChatContinuation(unittest.TestCase):
    def setUp(self):
        self.card = dict(original="Исходная задача", mode="opencode", title="Учебная карточка",
                         stage="review", draft="Доработай файл", text="Проверь",
                         events=[dict(engine="Claude Code", answer="Сверь даты")],
                         turns=[dict(text="Напиши", events=[dict(engine="Codex", answer="Готов текст",
                                                             content="Версия документа")])])

    def test_preview_through_card_dispatch(self):
        host = Mock()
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
