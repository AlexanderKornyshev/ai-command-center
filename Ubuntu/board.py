#!/usr/bin/python3
import asyncio
import datetime
import json
import os
from pathlib import Path
import threading
import uuid

import gi
gi.require_version("Gtk","3.0")
from gi.repository import Gtk, Gdk, GLib, Pango
from local import ROLES, DEFAULTS, DEV, EDIT, MODES, HERE, execute

HOME = Path(os.environ.get("XDG_DATA_HOME",Path.home()/".local/share"))/"acc-ru"
EXAMPLES = {
    DEV:"Исправь функцию, которая должна удваивать целое число. Дай минимальную правку и примеры проверок.\n\ndef twice(n): return n + 2",
    EDIT:"Проверь текст по источнику. Укажи ошибку и предложи точную формулировку.\n\nТекст — «Число заявок выросло на 50%».\nИсточник — в мае было 80 заявок, в июне 100."
}
RUNNING="Выполняется"
def store(key,record):
    temp=HOME/(key+".tmp")
    temp.write_text(json.dumps(record,ensure_ascii=False))
    temp.replace(HOME/(key+".json"))

def box(vertical=False,spacing=10):
    return Gtk.Box(orientation=Gtk.Orientation.VERTICAL if vertical else Gtk.Orientation.HORIZONTAL,spacing=spacing)

def add(parent,child,fill=False):
    parent.pack_start(child,fill,fill,0)
    return child

def label(parent,text,style=None):
    l=add(parent,Gtk.Label(label=text,xalign=0))
    if style:l.get_style_context().add_class(style)
    return l

def button(parent,title,action,fill=False):
    b=add(parent,Gtk.Button(label=title),fill)
    b.connect("clicked",lambda *_:action())
    return b

def get(view):
    b=view.get_buffer()
    return b.get_text(*b.get_bounds(),True)

def page(notebook,title,edit=False):
    s=Gtk.ScrolledWindow()
    view=Gtk.TextView(editable=edit,cursor_visible=edit,wrap_mode=Gtk.WrapMode.WORD_CHAR,
                      left_margin=18,right_margin=18,top_margin=14,bottom_margin=14)
    s.add(view)
    notebook.append_page(s,Gtk.Label(label=title))
    return view

def describe(card):
    answers,children,log=[],[],[]
    for e in card["events"]:
        if "answer" in e: answers.append(e["engine"]+"\n"+e["answer"])
        rec=e.get("receipt")
        if rec:
            for tid,role in rec["roles"].items():
                children.append(ROLES[role][0]+" · "+tid+"\n"+rec["results"][tid])
        when=datetime.datetime.fromtimestamp(e["at"]).strftime("%H:%M:%S") if "at" in e else ""
        role=ROLES.get(e.get("role"),[""])[0]
        status={"completed":"завершено","failed":"ошибка","stopped":"остановлено"}.get(e.get("status"),"")
        log.append(" · ".join(filter(None,[when,e["engine"],e["kind"],role,status,e.get("task") or e.get("session")])))
    return ["\n\n".join(a) for a in (answers,children,log)]+[next((e["content"] for e in card["events"] if "content" in e),"")]

class Window(Gtk.ApplicationWindow):
    def __init__(self,app):
        super().__init__(application=app,title="Центр задач ИИ")
        self.set_default_size(1160,760)
        self.set_icon_from_file(str(HERE.parent/"Resources/Mobile/icon-192.png"))
        self.busy=False
        self.card=None
        self.area=None
        self.cancelled=threading.Event()
        self.cards={}
        for file in HOME.glob("card-*.json"):
            c=json.loads(file.read_text())
            if c["status"]==RUNNING:
                c["status"]="Прервано при закрытии"
                store(file.stem,c)
            self.cards[file.stem]=c
        self.drafts=json.loads((HOME/"drafts.json").read_text()) if (HOME/"drafts.json").exists() else {}
        css=Gtk.CssProvider()
        css.load_from_data(b"""
        .side {background:#162b39;color:#f2f6f8;padding:22px 14px;}
        .side button {background:#264151;color:white;border:0;box-shadow:none;text-shadow:none;padding:12px;}
        .side button:hover,.side button:checked {background:#126d70;}
        .heading {font-size:21px;font-weight:bold;}
        .minor {font-size:13px;opacity:0.8;}
        .body {padding:22px;}
        .action {background:#086a65;color:white;font-weight:bold;text-shadow:none;padding:10px 22px;}
        .action:disabled {background:#869b9a;}
        textview {font-size:15px;}
        """)
        Gtk.StyleContext.add_provider_for_screen(Gdk.Screen.get_default(),css,Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION)
        root=box(spacing=0)
        self.add(root)
        self.side=add(root,box(True,12))
        self.side.get_style_context().add_class("side")
        self.side.set_size_request(270,-1)
        label(self.side,"Центр задач ИИ","heading")
        label(self.side,"Ubuntu  ·  Личная доска","minor")
        self.areas={}
        for area in DEFAULTS:
            b=add(self.side,Gtk.ToggleButton(label=area))
            b.connect("clicked",self.choose,area)
            self.areas[area]=b
        button(self.side,"＋  Новое задание",lambda:self.open_card(None))
        label(self.side,"ИСТОРИЯ РАЗДЕЛА","minor")
        scroll=add(self.side,Gtk.ScrolledWindow(),True)
        scroll.set_policy(Gtk.PolicyType.NEVER,Gtk.PolicyType.AUTOMATIC)
        self.history=box(True,6)
        scroll.add(self.history)
        main=add(root,box(True,13),True)
        main.get_style_context().add_class("body")
        self.heading=label(main,"","heading")
        self.hint=label(main,"","minor")
        self.hint.set_line_wrap(True)
        self.controls=add(main,box(True,8))
        row=add(self.controls,box())
        self.mode=add(row,Gtk.ComboBoxText(),True)
        for k,v in MODES.items():self.mode.append(k,v)
        button(row,"Добавить текст файла",self.attach)
        button(row,"Пример",self.example)
        self.roles=add(self.controls,Gtk.Grid(column_spacing=16,row_spacing=3))
        self.toggles={}
        for i,(k,(name,desc)) in enumerate(ROLES.items()):
            b=Gtk.CheckButton(label=name)
            b.set_tooltip_text(k+" · "+desc)
            self.toggles[k]=b
            self.roles.attach(b,i%3,i//3,1,1)
        self.mode.connect("changed",self.mode_changed)
        self.pages=add(main,Gtk.Notebook(),True)
        self.views=[page(self.pages,t,i==0) for i,t in enumerate(("Задание","Ответы","Работа ролей","События","Версия файла"))]
        self.status=label(main,"")
        self.status.set_line_wrap(True)
        row=add(main,box())
        self.start=button(row,"Запустить",self.start_clicked)
        self.start.get_style_context().add_class("action")
        self.stop=button(row,"Остановить",self.stop_clicked)
        self.save=button(row,"Сохранить текст…",self.export)
        self.save.set_tooltip_text("Сохранить выделенный текст или всю открытую вкладку в новый файл")
        self.remove=button(row,"Удалить карточку",self.delete)
        l=label(main,"При запуске текст уйдёт выбранным провайдерам. Файлы проекта остаются без изменений.","minor")
        l.set_line_wrap(True)
        self.connect("delete-event",self.closing)
        self.switching=False
        self.choose(None,self.drafts.get("last",DEV))
        GLib.timeout_add_seconds(3,self.autosave)

    def mode_changed(self,b):
        mode=b.get_active_id()
        self.roles.set_sensitive(mode!="codex")
        if mode=="peerReview":
            if not self.card:
                for k,t in self.toggles.items():
                    t.set_active(k==("independent-qa" if self.area==DEV else "fact-checker"))
            self.hint.set_text("Передайте один текстовый файл и опишите правку. Новая версия появится отдельно. Прочитайте рецензию перед сохранением.")
        elif self.area:
            if not self.card and getattr(self,"last_mode",None)=="peerReview":
                for k,t in self.toggles.items():t.set_active(k in DEFAULTS[self.area])
            self.hint.set_text("Добавьте исходник и условия проверки. Результат можно сохранить отдельно." if self.area==DEV else
                               "Добавьте текст и выдержки из источников. Ссылки автоматически не открываются.")

        self.last_mode=mode

    def choose(self,widget,area):
        if self.switching:return
        self.autosave()
        self.switching=True
        for k,b in self.areas.items():b.set_active(k==area)
        self.switching=False
        self.area=area
        self.card=None
        self.open_card(None,save=False)

    def draft(self):
        return dict(text=get(self.views[0]),mode=self.mode.get_active_id(),
                    roles=[k for k,b in self.toggles.items() if b.get_active()])

    def autosave(self):
        if self.area and not self.card:
            d=self.draft()
            if d!=self.drafts.get(self.area) or self.drafts.get("last")!=self.area:
                self.drafts.update({self.area:d,"last":self.area})
                store("drafts",self.drafts)
        return True

    def open_card(self,key,save=True):
        if save:self.autosave()
        self.key=key
        self.card=self.cards.get(key)
        c=self.card or self.drafts.get(self.area,{})
        self.heading.set_text(self.area+"   /   "+("Карточка" if key else "Новое задание"))
        self.hint.set_text("Добавьте исходник и условия проверки. Результат можно сохранить отдельно." if self.area==DEV else
                           "Добавьте текст и выдержки из источников. Ссылки автоматически не открываются.")
        self.mode.set_active_id(c.get("mode","sequence"))
        self.mode_changed(self.mode)
        for k,b in self.toggles.items():b.set_active(k in c.get("roles",DEFAULTS[self.area]))
        self.controls.set_sensitive(not key)
        self.views[0].set_editable(not key)
        self.views[0].get_buffer().set_text(c.get("text",""))
        self.render()
        self.pages.set_current_page(1 if key and get(self.views[1]) else 0)
        for child in self.history.get_children():self.history.remove(child)
        for k,item in sorted(self.cards.items(),key=lambda kv:kv[1]["date"],reverse=True):
            if item["area"]!=self.area:continue
            title=item.get("title") or item["text"].splitlines()[0]
            b=button(self.history,"",lambda k=k:self.open_card(k))
            l=b.get_child()
            l.set_text(title+"\n"+item["date"][:16]+" · "+item["status"])
            l.set_ellipsize(Pango.EllipsizeMode.END)
            l.set_max_width_chars(27)
            l.set_xalign(0)
            b.set_tooltip_text(title[:140])
        self.history.show_all()

    def render(self):
        self.side.set_sensitive(not self.busy)
        self.stop.set_sensitive(self.busy and not self.cancelled.is_set())
        self.start.set_sensitive(not self.busy)
        self.remove.set_sensitive(bool(self.card) and not self.busy)
        self.start.set_label("Повторить с правками" if self.card and not self.busy else "Запустить")
        self.status.set_text((self.card["status"]+(" · Откройте «Версия файла» для сохранения." if self.card["mode"]=="peerReview" and self.card["status"]=="Ответы получены" else "")) if self.card else "Выберите роли Claude и введите задание. Можно снять все отметки.")
        for view,text in zip(self.views[1:],describe(self.card) if self.card else [""]*4):
            view.get_buffer().set_text(text)

    def confirm(self,text):
        dialog=Gtk.MessageDialog(transient_for=self,modal=True,text=text)
        dialog.add_buttons("Отмена",Gtk.ResponseType.CANCEL,"Да",Gtk.ResponseType.YES)
        ok=dialog.run()==Gtk.ResponseType.YES
        dialog.destroy()
        return ok

    def example(self):
        if not get(self.views[0]) or self.confirm("Заменить черновик учебным примером?"):
            self.views[0].get_buffer().set_text(EXAMPLES[self.area])
            self.pages.set_current_page(0)

    def file(self,saving):
        d=Gtk.FileChooserDialog(title="Новый файл" if saving else "Текстовый файл UTF-8",transient_for=self,
            action=Gtk.FileChooserAction.SAVE if saving else Gtk.FileChooserAction.OPEN)
        d.add_buttons("Отмена",Gtk.ResponseType.CANCEL,"Сохранить" if saving else "Добавить",Gtk.ResponseType.OK)
        if saving:
            d.set_current_name("Результат.txt")
            for name,pattern in (("Текст (.txt)","*.txt"),("Markdown (.md)","*.md"),("Word (.docx)","*.docx")):
                f=Gtk.FileFilter();f.set_name(name);f.add_pattern(pattern);d.add_filter(f)
            # Picking a format renames the file to match, so .docx is one click away.
            def renamed(dialog,_):
                ext=(dialog.get_filter().get_name().split("(")[-1].rstrip(")")) if dialog.get_filter() else ""
                current=dialog.get_current_name() or "Результат"
                dialog.set_current_name(current.rsplit(".",1)[0]+ext)
            d.connect("notify::filter",renamed)
        name=d.get_filename() if d.run()==Gtk.ResponseType.OK else None
        d.destroy()
        return Path(name) if name else None

    def attach(self):
        p=self.file(False)
        if not p:return
        try:
            if not p.is_file() or p.stat().st_size>100000:raise ValueError()
            text=p.read_text(encoding="utf-8")
            if "\0" in text:raise ValueError()
            b=self.views[0].get_buffer()
            b.insert(b.get_end_iter(),"\n\nМатериал · "+p.name+"\n"+text+"\n")
            self.pages.set_current_page(0)
            self.status.set_text("Проверьте добавленный текст перед отправкой. Удалите чувствительные данные.")
        except (OSError,ValueError):self.status.set_text("Нужен доступный текстовый файл UTF-8 до 100 КБ.")

    def export(self):
        v=self.views[self.pages.get_current_page()]
        b=v.get_buffer()
        selection=b.get_selection_bounds()
        text=b.get_text(*selection,True) if selection else get(v)
        if not text:
            self.status.set_text("На этой вкладке пока нет текста.")
            return
        path=self.file(True)
        if not path:return
        try:
            with path.open("x",encoding="utf-8") as f:f.write(text)
            self.status.set_text("Сохранено в "+path.name)
        except OSError:self.status.set_text("Не удалось сохранить. Выберите новое имя в доступной папке.")

    def delete(self):
        if self.confirm("Удалить эту карточку из локальной истории Ubuntu?"):
            (HOME/(self.key+".json")).unlink()
            del self.cards[self.key]
            self.open_card(None)

    def start_clicked(self):
        if self.card:
            if self.drafts.get(self.area,{}).get("text") and not self.confirm("Заменить черновик выбранным заданием?"):return
            self.drafts[self.area]={k:self.card[k] for k in ("text","roles","mode")}
            store("drafts",self.drafts)
            self.open_card(None)
            return
        c=self.draft()
        c["text"]=c["text"].strip()
        if not c["text"] or len(c["text"].encode())>180000:
            self.status.set_text("Введите задание размером до 180 КБ.")
            return
        if c["mode"]=="codex":c["roles"]=[]
        c.update(area=self.area,date=datetime.datetime.now().isoformat(" ",timespec="seconds"),events=[],status=RUNNING)
        key="card-"+uuid.uuid4().hex
        store(key,c)
        self.cards[key]=c
        self.drafts[self.area]=dict(text="",roles=c["roles"],mode=c["mode"])
        store("drafts",self.drafts)
        self.busy=True
        self.cancelled.clear()
        self.open_card(key,save=False)
        self.pages.set_current_page(3)
        threading.Thread(target=self.run,args=(c,),daemon=True).start()

    def run(self,c):
        async def task():
            job=asyncio.create_task(execute(c,lambda event:GLib.idle_add(self.event,event)))
            try:
                while not job.done():
                    if self.cancelled.is_set():raise asyncio.CancelledError()
                    await asyncio.sleep(.15)
                return job.result()
            finally:
                if not job.done():job.cancel()
                await asyncio.gather(job,return_exceptions=True)
        try:result=asyncio.run(asyncio.wait_for(task(),600))
        except asyncio.CancelledError:result="Остановлено"
        except TimeoutError:result="Истекло время ожидания"
        except ValueError as e:result="Ошибка · "+str(e)[:200]
        except Exception:result="Ошибка запуска. Проверьте наличие CLI и вход по подписке."
        GLib.idle_add(self.finished,result)

    def event(self,e):
        self.card["events"].append(e)
        store(self.key,self.card)
        self.render()
        self.status.set_text(e["engine"]+" · "+e["kind"]+"   "+ROLES.get(e.get("role"),[""])[0])

    def finished(self,result):
        self.busy=False
        self.card["status"]="Остановлено" if self.cancelled.is_set() else result
        store(self.key,self.card)
        self.open_card(self.key)

    def stop_clicked(self):
        self.cancelled.set()
        self.stop.set_sensitive(False)
        self.status.set_text("Останавливаю исполнителей…")

    def closing(self,*_):
        if self.busy:
            self.status.set_text("Перед закрытием остановите задание или дождитесь ответа.")
            return True
        self.autosave()
        return False

def activate(app):
    w=next(iter(app.get_windows()),None) or Window(app)
    w.show_all()
    w.present()

if __name__=="__main__":
    os.umask(0o077)
    HOME.mkdir(parents=True,exist_ok=True,mode=0o700)
    app=Gtk.Application(application_id="app.aicommandcenter.ubuntu")
    app.connect("activate",activate)
    app.run(None)
