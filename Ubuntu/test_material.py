from pathlib import Path
import tempfile
import unittest
from zipfile import ZipFile
from material import attachment, prompt, MAX_TEXT

class Materials(unittest.TestCase):
    def setUp(self):
        folder=tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.root=Path(folder.name)

    def test_local_binary(self):
        f=self.root/"фильм.mp4"
        f.write_bytes(b"\0\xff")
        a=attachment(f)
        self.assertEqual(a["path"],str(f))
        self.assertEqual(prompt("проверка",[a]),"проверка")

    def test_text(self):
        f=self.root/"данные.csv"
        f.write_bytes("цена,год".encode("cp1251"))
        a=attachment(f)
        self.assertIn("цена,год",prompt("проверка",[a]))
        self.assertNotIn(str(f),prompt("",[a]))
        a["pending"]=False
        self.assertEqual(prompt("",[a]),"")

    def test_large(self):
        f=self.root/"книга.txt"
        f.write_text("я"*MAX_TEXT)
        a=attachment(f)
        self.assertTrue(a["partial"])
        self.assertEqual(len(a["text"].encode()),MAX_TEXT)

    def test_document(self):
        f=self.root/"статья.DOCX"
        with ZipFile(f,'w') as z:
            z.writestr("word/document.xml",'<document xmlns="http://schemas.openxmlformats.org/wordprocessingml/2006/main"><body><p><r><t>первый</t></r></p><del><r><t>удалено</t></r></del><tbl><tr><tc><p><r><t>итог</t></r></p></tc><tc><p><r><t>90</t></r></p></tc></tr></tbl></body></document>')
        self.assertEqual(attachment(f)["text"],"первый\nитог\t90")
        f.write_bytes(b"bad")
        self.assertFalse(attachment(f)["text"])
