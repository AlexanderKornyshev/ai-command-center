import unittest
import notify


class NotifyMessage(unittest.TestCase):
    def test_review_after_work(self):
        h,b=notify.message(("active","В работе"),("review","Готово"),"Отчёт")
        self.assertEqual(h,"Готово к проверке")
        self.assertIn("Отчёт",b)

    def test_failure_is_named(self):
        h,_=notify.message(("active","В работе"),("review","Ошибка: лимит"),"X")
        self.assertEqual(h,"Задача остановилась")

    def test_confirmation(self):
        h,_=notify.message(("ready","OpenCode · В очереди Job Manager"),("ready","OpenCode · Нужно подтверждение"),"X")
        self.assertEqual(h,"Нужно ваше подтверждение")

    def test_quiet_cases(self):
        self.assertIsNone(notify.message(None,("review","Готово"),"X"))
        self.assertIsNone(notify.message(("review","A"),("review","B"),"X"))
        self.assertIsNone(notify.message(("inbox","Черновик"),("ready","В очереди"),"X"))


if __name__=="__main__":
    unittest.main()
