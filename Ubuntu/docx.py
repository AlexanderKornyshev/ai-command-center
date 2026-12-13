"""Minimal Word document from plain text. Standard library only; one paragraph per line."""
import zipfile
from xml.sax.saxutils import escape

CONTENT_TYPES=('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
 '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
 '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
 '<Default Extension="xml" ContentType="application/xml"/>'
 '<Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>'
 '</Types>')
RELS=('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
 '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
 '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/>'
 '</Relationships>')
# Characters XML 1.0 forbids. Removed rather than escaped.
BAD=dict.fromkeys(c for c in range(32) if c not in (9,10,13))


def paragraph(line):
    text=escape(line.translate(BAD))
    heading=len(line)-len(line.lstrip("#"))
    if 1<=heading<=3 and line[heading:heading+1]==" ":
        text=escape(line[heading+1:].translate(BAD))
        size={1:36,2:30,3:26}[heading]
        return f'<w:p><w:r><w:rPr><w:b/><w:sz w:val="{size}"/></w:rPr><w:t xml:space="preserve">{text}</w:t></w:r></w:p>'
    return f'<w:p><w:r><w:t xml:space="preserve">{text}</w:t></w:r></w:p>'


def write(path,text):
    body="".join(paragraph(l) for l in text.replace("\r\n","\n").split("\n"))
    doc=('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
         '<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"><w:body>'
         +body+'<w:sectPr/></w:body></w:document>')
    with open(path,"xb") as f, zipfile.ZipFile(f,"w",zipfile.ZIP_DEFLATED) as z:
        z.writestr("[Content_Types].xml",CONTENT_TYPES)
        z.writestr("_rels/.rels",RELS)
        z.writestr("word/document.xml",doc)
