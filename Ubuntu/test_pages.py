import unittest
from unittest.mock import patch
import pages

class References(unittest.TestCase):
    def test_local(self):
        for url in ('http://127.0.0.1','http://10.2.1.2','http://user@example.org','file:///tmp/article'):
            with self.assertRaises(ValueError):
                pages.address(url)

    def test_specific_tab(self):
        def paragraph(s):return {"paragraph":{"elements":[{"textRun":{"content":s}}]}}
        def tab(i,s):return dict(tabId=i,title=i,body=dict(content=[paragraph(s)]))
        doc=dict(tabs=[tab("a","один"),tab("b","два")])
        self.assertEqual(pages.docs_body(doc,"b"),"два")
        self.assertIn("один",pages.docs_body(doc,None))
        with self.assertRaises(ValueError):pages.docs_body(doc,"missing")

    def test_no_silent_truncation(self):
        with patch('pages.read',return_value={"text":"я"*90000}):
            with self.assertRaises(ValueError):pages.extract("https://example.org")

    def test_doc_scope(self):
        url="https://docs.google.com/document/u/0/d/example-doc-id/edit?tab=t.0"
        with patch('pages.google_doc',return_value=dict(text="Образец",title="Тема",url=url)) as fetch:
            req=pages.prompt("Напиши текст",[pages.extract(url)])
            fetch.assert_called_once_with(url,"example-doc-id","t.0")
            self.assertTrue(req.startswith("Напиши текст"))
            self.assertIn("Образец",req)
