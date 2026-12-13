"""Extract editable draft text locally. Never open relationships or embedded objects."""
from zipfile import ZipFile, BadZipFile, ZIP_DEFLATED, ZIP_STORED
from xml.etree import ElementTree as ET
import zlib

MAX_TEXT = 100_000
INVALID = "Не удалось прочитать DOCX. Сохраните копию в формате DOCX без пароля или вставьте нужный текст вручную."

class SafeTree(ET.TreeBuilder):
    def doctype(self, *_):
        raise ValueError(INVALID)

def word_text(path):
    try:
        with ZipFile(path) as doc:
            part = doc.getinfo("word/document.xml")
            if part.compress_type not in (ZIP_STORED, ZIP_DEFLATED):
                raise ValueError(INVALID)
            if part.file_size > 5_000_000:
                raise ValueError("Документ слишком сложный или большой. Скопируйте нужный фрагмент в поле поручения.")
            root = ET.fromstring(doc.read(part), parser=ET.XMLParser(target=SafeTree()))
            targets={}
            rel="word/_rels/document.xml.rels"
            if rel in doc.namelist() and doc.getinfo(rel).file_size<=1_000_000:
                for r in ET.fromstring(doc.read(rel),parser=ET.XMLParser(target=SafeTree())):
                    v=r.get("Target","")
                    if r.get("Type","").endswith("/hyperlink") and v.lower().startswith(("https://","http://")) and len(v)<=8192:
                        targets[r.get("Id")]=v
        ns = root.tag.removesuffix("document")
        if ns not in ("{http://schemas.openxmlformats.org/wordprocessingml/2006/main}",
                      "{http://purl.oclc.org/ooxml/wordprocessingml/main}"):
            raise ValueError(INVALID)
        body = root.find(ns+"body")
        if body is None:
            raise ValueError(INVALID)

        link_budget=1_000_000
        def render(node):
            nonlocal link_budget
            tag = node.tag.removeprefix(ns)
            if tag == "t":
                return node.text or ""
            if tag in ("br", "cr", "tab"):
                return "\t" if tag == "tab" else "\n"
            if tag == "r" and node.find(ns+"rPr/"+ns+"vanish") is not None:
                return ""
            if tag not in ("body", "p", "r", "tbl", "tr", "tc", "hyperlink", "sdt",
                           "sdtContent", "ins", "moveTo", "smartTag", "customXml", "fldSimple"):
                return ""
            s = "".join(render(child) for child in node)
            if tag == "hyperlink" and s and link_budget>0:
                rid=next((v for k,v in node.attrib.items() if k.endswith("}id")),None)
                url=targets.get(rid)
                if url and s.strip()!=url:
                    link_budget-=len(url)
                    return s+" ("+url+")"
            if tag == "tc":
                return s.rstrip("\n") + "\t"
            if tag == "tr":
                return s.removesuffix("\t") + "\n"
            return s + "\n" if tag == "p" else s
        return render(body).strip("\n")
    except (BadZipFile, KeyError, ET.ParseError, RuntimeError, EOFError, zlib.error, LookupError) as e:
        raise ValueError(INVALID) from e

def office_text(path, ext):
    import re
    with ZipFile(path) as archive:
        budget = 8_000_000
        def xml(name):
            nonlocal budget
            part = archive.getinfo(name)
            budget -= part.file_size
            if budget < 0 or part.compress_type not in (ZIP_STORED, ZIP_DEFLATED):
                raise ValueError()
            root = ET.fromstring(archive.read(part), parser=ET.XMLParser(target=SafeTree()))
            for e in root.iter():
                e.tag = e.tag.split("}")[-1]
            return root

        def strings(e):
            return "".join(n.text or "" for n in e.iter("t"))

        if ext == ".pptx":
            files = sorted((int(m[1]),name) for name in archive.namelist()
                           if (m:=re.fullmatch(r"ppt/slides/slide(\d+)\.xml",name)))
            for i,name in files:
                slide = xml(name)
                if slide.get("show") in ("0","false"):continue
                for p in slide.iter("p"):
                    if strings(p): yield f"Слайд {i} · {strings(p)}"
        elif ext == ".xlsx":
            shared = [strings(n) for n in xml("xl/sharedStrings.xml").iter("si")] if "xl/sharedStrings.xml" in archive.namelist() else []
            refs = {n.get("Id"):n.get("Target","") for n in xml("xl/_rels/workbook.xml.rels") if n.get("TargetMode")!="External"}
            for sheet in xml("xl/workbook.xml").iter("sheet"):
                if sheet.get("state","visible")!="visible":continue
                target = refs[next(v for k,v in sheet.attrib.items() if k.endswith("}id"))]
                root = xml(target.lstrip("/") if target.startswith("/") else "xl/"+target)
                if root.tag!="worksheet":continue
                yield "Лист · "+sheet.get("name","")
                for row in root.iter("row"):
                    if row.get("hidden") in ("1","true"):continue
                    for cell in row.findall("c"):
                        v = cell.findtext("v","")
                        if cell.get("t")=="s" and v:v = shared[int(v)]
                        if cell.get("t")=="inlineStr":v = strings(cell)
                        if not v and cell.find("f") is not None:v = "[нет сохранённого значения]"
                        if v:yield cell.get("r","")+" = "+v
        else:
            for e in xml("content.xml").find("body").iter():
                if e.tag in ("h","p"):yield "".join(e.itertext())

def extract(path):
    import subprocess, tempfile
    ext = path.suffix.lower()
    if path.stat().st_size > 24_000_000:
        return "", "Файл больше 24 МБ. Вставьте нужную выдержку или описание."
    if ext == ".docx":
        text = word_text(path)
        hint = "Основной текст и таблицы. Рисунки, сноски и оформление не перенесены."
    elif ext == ".pdf":
        with tempfile.TemporaryFile() as out:
            subprocess.run(["/usr/bin/prlimit","--as=536870912","--fsize=8000000","--",
                            "/usr/bin/pdftotext","-enc","UTF-8","-nopgbrk",str(path.absolute()),"-"],
                           stdout=out,stderr=subprocess.DEVNULL,timeout=8,check=True)
            out.seek(0)
            text=out.read(MAX_TEXT+8).decode("utf-8",errors="ignore")
        hint="Текстовый слой PDF. Сверьте таблицы и порядок строк. Сканы и рисунки не распознаются."
    elif ext in (".xlsx",".pptx",".odt",".ods",".odp"):
        lines=[]
        size=0
        for line in office_text(path,ext):
            lines.append(line)
            size+=len(line.encode())+1
            if size>MAX_TEXT+1:break
        text="\n".join(lines)
        hint="Текст без оформления. Проверьте порядок, скрытые данные, даты и числа. Формулы не пересчитываются."
    else:
        import codecs
        with path.open('rb') as f:
            raw=f.read(MAX_TEXT*2+8)
        enc="utf-16" if raw.startswith((b"\xff\xfe",b"\xfe\xff")) else "utf-8-sig"
        try:
            text=codecs.getincrementaldecoder(enc)().decode(raw,final=len(raw)<MAX_TEXT*2+8)
        except UnicodeError:
            if ext not in (".txt",".csv",".tsv",".md"):raise
            text=raw.decode("cp1251")
        if any(ord(c)<32 and c not in "\t\r\n" for c in text):
            return "", "Нет доступного текста. Добавьте описание, выдержку или расшифровку."
        hint="Проверьте текст перед отправкой."
    if not text.strip() or "\0" in text:
        return "", "Текст не найден. Для скана или фотографии добавьте описание или распознанный текст."
    return text,hint

def attachment(path):
    import uuid
    try:
        text,hint=extract(path)
    except PermissionError:
        text,hint="","Нет разрешения прочитать содержимое файла."
    except Exception:
        text,hint="","Текст не извлечён. Добавьте описание или выдержку. Если документ защищён паролем, можно выбрать копию без пароля."
    raw=text.encode()
    partial=len(raw)>MAX_TEXT
    if partial:
        text=raw[:MAX_TEXT].decode("utf-8","ignore")
        hint="Показано только начало (100 КБ). "+hint
    return dict(id=uuid.uuid4().hex,path=str(path),name=path.name,text=text,hint=hint,partial=partial,pending=True)

REFERRED="[Фрагмент не вставлен: не помещается в лимит OpenCode. Прочитай эти строки в репозитории на указанном коммите.]"

def prompt(draft,files,refer_sources=False):
    return draft+"".join("\n\nМатериал · "+f["name"]+"\n"+(REFERRED if refer_sources and f.get("source") else f["text"])
                         for f in files if f["pending"] and f["text"].strip())
