import tempfile
import unittest
import zipfile
from pathlib import Path
import docx


class Docx(unittest.TestCase):
    def test_writes_valid_package_with_escaped_text(self):
        with tempfile.TemporaryDirectory() as d:
            p=Path(d)/"r.docx"
            docx.write(p,"# Заголовок\nТекст <b> & \x01 ещё")
            with zipfile.ZipFile(p) as z:
                self.assertEqual(sorted(z.namelist()),["[Content_Types].xml","_rels/.rels","word/document.xml"])
                doc=z.read("word/document.xml").decode()
            self.assertIn("Заголовок",doc)
            self.assertIn("&lt;b&gt; &amp;",doc)
            self.assertNotIn("\x01",doc)
            import xml.dom.minidom
            xml.dom.minidom.parseString(doc)
            with self.assertRaises(FileExistsError):docx.write(p,"x")


if __name__=="__main__":
    unittest.main()
