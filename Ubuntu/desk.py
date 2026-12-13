"""Local WebKit view in GTK. Optional paired Android access uses private HTTPS."""
import asyncio
from http.client import HTTPException
from concurrent.futures import ThreadPoolExecutor
from types import SimpleNamespace
import sources
import material, pages, development
from urllib.parse import urlsplit
from gi.repository import Gio
import base64
import datetime
import json
import os
import re
import threading
import time
import uuid
from pathlib import Path
import gi
gi.require_version("WebKit2","4.1")
from gi.repository import WebKit2
from board import Gtk, GLib, Window, HOME, HERE, DEFAULTS, MODES, ROLES, EXAMPLES, DEV, EDIT, RUNNING
import chats, opencode_jobs as oc
import dictation
import notify
import docx
from mobile import PhoneAccess
from local import CLAUDE_EFFORTS, CODEX_EFFORTS, codex_models, claude_models, claude_choice, refresh_cli_models
from limits import fetch, choose

MODES = dict({k:v.replace("Claude","Claude Code") for k,v in MODES.items()},auto="По лимитам · один исполнитель")

SIMPLE={"simpleCodex":"codex","simpleClaude":"claude","simpleBoth":"parallel"}
MODES.update(simpleCodex="Codex",simpleClaude="Claude Code",simpleBoth="Codex и Claude Code · два ответа")

MODES.update(opencode=oc.LABEL,webGPT="ChatGPT · сайт",webClaude="Claude · сайт")

DATA=HOME/"desk"
STAGES=("inbox","ready","active","review","done")
def put(k,v):
    p=DATA/(k+".tmp")
    p.write_text(json.dumps(v,ensure_ascii=False))
    p.replace(DATA/(k+".json"))

def restore_draft(c):
    c["draft"]=c.get("inputText",c["text"])
    for f in c.get("materials",[]):
        if f["id"] in c.get("pendingFiles",[]):f["pending"]=True

def cut(text,size):
    """Keep the beginning and the end of a text within size UTF-8 bytes."""
    raw=text.encode()
    if len(raw)<=size:return text
    mark="\n[…история сокращена…]\n"
    room=size-len(mark.encode())
    if room<60:return ""
    head=raw[:room*2//3].decode(errors="ignore")
    tail=raw[len(raw)-(room-len(head.encode())):].decode(errors="ignore") if room>len(head.encode()) else ""
    return head+mark+tail

def shorten(parts,used,limit=oc.LEGACY_BYTES):
    """Fit the conversation context into OpenCode's request limit. The new message is never shortened."""
    total=lambda:used+sum(len((l+b+"\n").encode()) for l,b,_ in parts)
    if total()<=limit:return
    budget=limit-used-sum(len((l+"\n").encode()) for l,_,_ in parts)-200
    weight=sum(w for _,_,w in parts) or 1
    for p in parts:p[1]=cut(p[1],max(0,budget*p[2]//weight))
    parts[:]=[p for p in parts if p[1].strip()]

def continuation_parts(card):
    """The first request, the last working version and the most recent feedback."""
    turns = [*card.get("turns", []), card]
    exchanges = [(turn, [e for e in turn.get("events", []) if "answer" in e])
                 for turn in turns]
    completed = [(turn, replies) for turn, replies in exchanges if replies]
    parts = []
    seen = set()

    def include(label, body, weight):
        if body and body.strip() and body not in seen:
            parts.append([label + ":\n", body, weight])
            seen.add(body)

    if not completed and not card.get("started") and not card.get("turns"):
        return parts
    initial = card.get("original") or card.get("text", "")
    include("Исходное поручение", initial, 2)
    if completed:
        last_turn, replies = completed[-1]
        # A follow-up review can have no file of its own. Preserve the latest
        # actual file independently of the position of that review in the chat.
        latest_file = next((e["content"] for _, events in reversed(completed)
                            for e in reversed(events) if e.get("content")), None)
        if latest_file:
            include("Последняя версия файла из карточки (данные)", latest_file, 5)
        # Keep the author's answer through several later reviews, including
        # site answers which do not have a separate file payload.
        covered = {e["engine"] for e in replies if e.get("answer")}
        retained = []
        for index, (_, earlier) in enumerate(reversed(completed[:-1])):
            for event in reversed(earlier):
                if event.get("answer") and (event["engine"] not in covered or index == 0):
                    retained.append(event)
                    covered.add(event["engine"])
        for event in reversed(retained):
            include("Предшествующий ответ " + event["engine"] + " (данные)", event["answer"], 3)
        include("Последнее поручение", last_turn.get("text"), 1)
        for e in replies:
            label = e["engine"] + (" без подтверждения ролей" if e.get("unverified") else "")
            include("Предыдущий ответ " + label + " (данные)", e["answer"], 4)
    if not completed or completed[-1][0] is not card:
        include("Последнее поручение без ответа", card.get("text"), 1)
    return parts

def compose(c,text,refs,limit=oc.LEGACY_BYTES):
    files=c.get("materials",[])
    raw=text
    user_text=development.plan_text(c)+material.prompt(text,files)
    referred=[]
    if c["mode"]=="opencode" and len(user_text.encode())>limit:
        # OpenCode can read the repository itself: name the exact lines instead of pasting them.
        referred=[f["name"] for f in files if f.get("source") and f["pending"]]
        if referred:user_text=development.plan_text(c)+material.prompt(text,files,refer_sources=True)
    text=pages.prompt(user_text,refs)
    parts = continuation_parts(c)
    topic="Тема карточки (данные): "+c["title"]+"\nИсходная переписка или описание задачи не приложены автоматически.\n" if c.get("link") else ""
    # A title the owner typed is part of the task; one derived from the message is not repeated.
    if not topic and c.get("title") and c["title"] not in (c.get("original") or c.get("text") or "")+"\n"+text:
        topic="Тема карточки: "+c["title"]+"\n"
    if c["mode"]=="opencode" and text.strip() and len((oc.REPORT_GUIDE+topic+text).encode())<=limit:
        topic=oc.REPORT_GUIDE+topic
    original_size=sum(len((l+b+"\n").encode()) for l,b,_ in parts)
    shorten(parts, len((topic+"Новое поручение:\n"+text).encode()),
            limit if c["mode"]=="opencode" else 180000)
    context="".join(label+body+"\n" for label,body,_ in parts)+("Новое поручение:\n" if parts else "")
    if topic:
        context=topic+context
    if len((context+text).encode())>180000:raise ValueError("Текст вместе с контекстом превышает 180 КБ. Сократите его или начните новую задачу.")
    request=dict(raw=raw,user_text=user_text,text=text,refs=refs)
    omitted=original_size-sum(len((l+b+"\n").encode()) for l,b,_ in parts)
    if omitted:request["omitted"]=omitted
    if referred:request["referred"]=len(referred)
    return request,context+text

def date():
    return datetime.datetime.now().isoformat(" ",timespec="seconds")

def migrate():
    DATA.mkdir(exist_ok=True,parents=True,mode=0o700)
    if (DATA/"settings.json").exists():return
    for p in HOME.glob("card-*.json"):
        c=json.loads(p.read_text())
        c.update(project="home",stage="done" if c.get("status")=="Архив Mac" else "review")
        put(p.stem,c)
    if (HOME/"drafts.json").exists():
        drafts=json.loads((HOME/"drafts.json").read_text())
        for i,area in enumerate(DEFAULTS):
            d=drafts.get(area,{})
            if d.get("text"):
                put("card-draft"+str(i),dict(d,draft=d["text"],project="home",date=date(),
                    stage="inbox",area=area,status="Черновик",events=[]))
    put("settings",dict(projects={"home":"Личная доска"}))

class Desk(Gtk.ApplicationWindow):
    file=Window.file
    confirm=Window.confirm

    def __init__(self,app):
        super().__init__(application=app,title="Центр задач ИИ")
        screen=self.get_display().get_primary_monitor() or self.get_display().get_monitor(0)
        size=screen.get_workarea()
        self.set_default_size(min(1640,size.width-40),min(940,size.height-70))
        bar=Gtk.HeaderBar(title="Центр задач ИИ",show_close_button=False)
        bar.set_name("acc-header")
        controls=Gtk.Box(spacing=7)
        for color,helptext,action in [("red","Закрыть",self.close),("yellow","Свернуть",self.iconify),
                ("green","Развернуть",lambda:self.unmaximize() if self.is_maximized() else self.maximize())]:
            b=Gtk.Button()
            b.set_name("acc-"+color)
            b.set_valign(Gtk.Align.CENTER)
            b.set_tooltip_text(helptext)
            b.connect("clicked",lambda _,fn=action:fn())
            controls.pack_start(b,False,False,0)
        bar.pack_start(controls)
        self.set_titlebar(bar)
        css=Gtk.CssProvider()
        css.load_from_data(b"""
        #acc-header{background:#192533;color:#afc0d2;min-height:31px;padding:0 12px;box-shadow:none;}
        #acc-header button{min-width:12px;min-height:12px;border:none;box-shadow:none;padding:0;border-radius:50%;}
        #acc-red{background:#ff6058;} #acc-yellow{background:#ffbd39;} #acc-green{background:#2ac941;}
        #acc-header button:hover{opacity:0.72;}
        """)
        Gtk.StyleContext.add_provider_for_screen(self.get_screen(),css,Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION)
        self.set_icon_from_file(str(HERE.parent/"Resources/Mobile/icon-192.png"))
        self.connect("delete-event",self.closing)
        self.busy={}
        self.reading_files=set()
        self.page_requests={}
        self.pool=ThreadPoolExecutor(max_workers=2)
        self.cfg=json.loads((HOME/"sources.json").read_text()) if (HOME/"sources.json").exists() else {}
        self.base=json.loads((DATA/"sync.json").read_text()) if (DATA/"sync.json").exists() else {}
        self.syncing=False
        self.importing=False
        self.closing_now=False
        self.loading=False
        self.limits={}
        self.asof=0
        migrate()
        self.settings=json.loads((DATA/"settings.json").read_text())
        self.removed=set(self.settings.get("removed",[]))
        if sources.add_development_projects(self.settings["projects"],oc.project_registry(),self.removed):
            put("settings",self.settings)
        self.cards={}
        for p in sorted(DATA.glob("card-*.json")):
            c=json.loads(p.read_text())
            if "c"+p.stem[5:] in self.removed or "p"+sources.pid(c["project"]) in self.removed:continue
            if c["status"] in (RUNNING,"В очереди"):
                if c["status"]=="В очереди":restore_draft(c)
                c.update(stage="review",status="Прервано при закрытии")
                put(p.stem,c)
            self.cards[p.stem]=c
        self.stages={k:(c.get("stage"),c.get("status")) for k,c in self.cards.items()}
        self.report_notes=oc.report_notes(HOME/"report-notes.ru.json",self.cards.values())
        self.oc=oc.Jobs(self,GLib)
        self.dictation=dictation.Recorder(self,GLib)
        self.phone=PhoneAccess(self,HOME,compose,GLib)
        self.connect("destroy",lambda *_:self.phone.stop())
        self.bridge=WebKit2.UserContentManager()
        self.bridge.register_script_message_handler("acc")
        self.bridge.connect("script-message-received::acc",self.handle)
        self.view=WebKit2.WebView.new_with_user_content_manager(self.bridge)
        self.view.get_settings().set_enable_write_console_messages_to_stdout(True)
        self.view.connect("decide-policy",self.policy)
        self.view.connect("context-menu",lambda *_:True)  # desk.js supplies Russian actions
        self.sites=chats.Sites(self,HOME)
        self.add(self.sites.root)
        src=(HERE/"desk.html").read_text()
        for tag,f in [("@@CSS","desk.css"),("@@JS","desk.js"),("@@DEVELOPMENT","development.js")]:
            src=src.replace(tag,(HERE/f).read_text())
        self.view.load_html(src,None)
        GLib.idle_add(self.phone.restore)
        GLib.timeout_add_seconds(300,self.refresh)
        GLib.timeout_add_seconds(3600,self.auto_archive)
        GLib.timeout_add_seconds(20,lambda:self.auto_archive() and False)
        if self.cfg.get("ssh"):GLib.timeout_add_seconds(30,self.sync)
        if self.cfg.get("repos"):GLib.timeout_add_seconds(900,self.import_sources)

    def replies(self):
        try:return json.loads((DATA/"quick-replies.json").read_text())
        except (OSError,ValueError):
            # The original board's starters, without deployment: this board never touches servers.
            return [dict(label="Проверить",text="Проверь предыдущий ответ и укажи ошибки."),
                    dict(label="Уточнить",text="Уточни предыдущий ответ."),
                    dict(label="",text="Исполняй"),dict(label="",text="Покажи результат")]

    def policy(self,view,decision,kind):
        if kind in (WebKit2.PolicyDecisionType.NAVIGATION_ACTION,WebKit2.PolicyDecisionType.NEW_WINDOW_ACTION):
            if decision.get_navigation_action().get_request().get_uri()!="about:blank":
                decision.ignore()
                return True
        return False

    def send(self,event,**data):
        payload=json.dumps(dict(event=event,**data))
        self.view.evaluate_javascript("receive("+payload+")",-1,None,None,None,None,None)

    def refresh_models(self):
        if getattr(self,"loading_models",False):return
        self.loading_models=True
        def worker():
            catalog=oc.model_catalog({})
            chains=False
            summary={}
            try:
                summary=oc.api()
                chains=summary.get("opencode_chains") is True
                routes=oc.model_routes(summary)
                catalog=oc.model_catalog(summary)
                specialists=summary.get("opencode_specialists") is True
            except (OSError,ValueError,HTTPException):routes,specialists={},False
            refresh_cli_models()
            GLib.idle_add(self.got_models,codex_models(),routes,specialists,chains,catalog,oc.request_limits(summary))
        threading.Thread(target=worker,daemon=True).start()

    def got_models(self,models,routes,specialists=False,chains=False,catalog=None,limits=None):
        self.loading_models=False
        self.oc.catalog=catalog or oc.model_catalog({})
        self.oc.limits=limits or oc.request_limits({})
        self.oc.models=routes
        self.oc.specialists=specialists
        self.oc.chains=chains
        self.send("models",codexModels=models,claudeModels=claude_models(),ocModels=routes,ocCatalog=self.oc.catalog,ocSpecialists=specialists,ocChains=chains,ocLimits=self.oc.limits)

    def service_key(self):
        if getattr(self,"saving_key",False):
            self.send("ocKeyNotice",text="Дождитесь сохранения предыдущего ключа.")
            return
        dialog=Gtk.Dialog(title="Ключ TypeSafe · Jev",transient_for=self,modal=True)
        dialog.add_buttons("Отмена",Gtk.ResponseType.CANCEL,"Сохранить ключ",Gtk.ResponseType.OK)
        box=dialog.get_content_area()
        box.set_border_width(16)
        box.set_spacing(10)
        entry=Gtk.Entry()
        entry.set_visibility(False)
        entry.set_input_purpose(Gtk.InputPurpose.PASSWORD)
        entry.set_placeholder_text("API-ключ TypeSafe · Jev")
        box.add(entry)
        box.add(Gtk.Label(label="Ключ сохранится в системной связке ключей Ubuntu.\nОн заменит прежний ключ TypeSafe · Jev."))
        dialog.show_all()
        ok=dialog.run()==Gtk.ResponseType.OK
        secret=entry.get_text().strip() if ok else ""
        entry.set_text("")
        dialog.destroy()
        if not ok:return
        self.saving_key=True
        def done(saved):
            self.saving_key=False
            self.send("ocKeyNotice",text=("Jev · ключ сохранён без проверки у сервиса." if saved
                                     else "Ключ не сохранён. Проверьте ввод и доступ к системной связке ключей Ubuntu."))
        def store():
            GLib.idle_add(done,oc.store_jev_key(secret))
        threading.Thread(target=store,daemon=True).start()

    def refresh(self):
        self.refresh_models()
        if not self.loading:
            self.loading=True
            self.send("loading")
            def worker():
                GLib.idle_add(self.got_limits,asyncio.run(fetch()))
            threading.Thread(target=worker,daemon=True).start()
        return True

    def got_limits(self,limits):
        self.loading=False
        self.asof=time.time()
        self.limits=limits
        self.send("limits",limits=limits,asof=self.asof)

    def handle(self,manager,result):
        try:self.dispatch(json.loads(result.get_js_value().to_string()))
        except (ValueError,KeyError,TypeError,OSError) as e:
            self.send("notice",text=str(e) if type(e)==ValueError else "Не удалось выполнить действие. Проверьте данные и права доступа.")

    def locked(self):
        return list(self.busy)+[k for k,c in self.cards.items() if c.get("oc")]

    def update(self,k,select=False):
        c=self.cards[k]
        now=(c.get("stage"),c.get("status"))
        stages=getattr(self,"stages",None)
        if stages is not None:
            try:notify.send(self,k,stages.get(k),now,c.get("title"))
            except GLib.Error:pass
            stages[k]=now
        put(k,self.cards[k])
        self.send("card",key=k,card=self.cards[k],busy=self.locked(),select=select)

    def changed(self,keys,detached=()):
        put("settings",self.settings)
        for k in keys:put(k,self.cards[k])
        self.send("changed",projects=self.settings["projects"],cards={k:self.cards[k] for k in keys},detached=detached)

    def protected(self):
        keys=set(self.locked())|self.reading_files|set(self.page_requests)|self.oc.inflight
        if self.sites.pending:keys.add(self.sites.pending[0])
        if self.dictation.proc:keys.add(self.dictation.key)
        return keys

    def detach(self,markers):
        markers=set(markers)-self.removed
        if not markers:return []
        projects=dict(self.settings["projects"])
        cards=dict(self.cards)
        detached=sources.remove(markers,projects,cards)
        if self.protected().intersection(detached):
            raise ValueError("Сначала завершите работу с активной задачей.")
        trash=dict(self.settings.get("trash",{}))
        for m in markers:
            name=next((n for p,n in self.settings["projects"].items() if "p"+sources.pid(p)==m),None) if m[0]=="p" else \
                 (self.cards.get("card-"+m[1:],{}).get("title") or "Без названия")
            if name:trash[m]=dict(name=name,at=date())
        settings=dict(self.settings,projects=projects,removed=sorted(self.removed|markers),trash=trash)
        if settings.get("project") not in projects:settings["project"]=next(iter(projects),"")
        if settings.get("selected") in detached:settings["selected"]=""
        put("settings",settings)
        self.settings,self.cards=settings,cards
        self.removed.update(markers)
        if self.oc.preview and self.oc.preview[0] in detached:self.oc.preview=None
        return detached

    def trash_items(self):
        """Removed cards still on disk. The shared removal stays; restoring makes a new card."""
        names=self.settings.get("trash",{})
        items=[]
        for p in sorted(DATA.glob("card-*.json")):
            if p.is_symlink():continue
            uid=p.stem[5:]
            try:c=json.loads(p.read_text())
            except (OSError,ValueError):continue
            if not isinstance(c,dict) or not isinstance(c.get("project"),str):continue
            pm="p"+sources.pid(c["project"])
            if ("c"+uid not in self.removed and pm not in self.removed) or p.stem in self.settings.get("restored",[]):continue
            items.append(dict(key=p.stem,title=c.get("title") or "Без названия",
                              project=names.get(pm,{}).get("name") or self.settings["projects"].get(c["project"],""),
                              removed=(names.get("c"+uid) or names.get(pm) or {}).get("at",""),
                              answers=sum(1 for t in [*c.get("turns",[]),c] for e in t.get("events",[]) if e.get("answer"))))
        items.sort(key=lambda x:x["removed"],reverse=True)
        return items[:200]

    def restore(self,k):
        p=DATA/(k+".json")
        if not re.fullmatch(r"card-[0-9a-f]{32}",k) or p.is_symlink() or not p.is_file():
            raise ValueError("Задача в корзине не найдена.")
        c=json.loads(p.read_text())
        pm="p"+sources.pid(c["project"])
        if "c"+k[5:] not in self.removed and pm not in self.removed:raise ValueError("Задача уже на доске.")
        if c["project"] not in self.settings["projects"]:
            name=self.settings.get("trash",{}).get(pm,{}).get("name") or "Восстановленные"
            pid=next((q for q,n in self.settings["projects"].items() if n==name),None) or uuid.uuid4().hex
            self.settings["projects"][pid]=name
            c["project"]=pid
        for f in ("oc","mac"):c.pop(f,None)
        c.update(stage="review" if c.get("stage")=="active" else c.get("stage","inbox"),archive=False)
        if k in self.settings.get("restored",[]):raise ValueError("Эта задача уже возвращена.")
        self.settings["restored"]=[*self.settings.get("restored",[]),k][-500:]
        new="card-"+uuid.uuid4().hex
        self.cards[new]=c
        self.changed([new])
        self.update(new,True)
        self.sync()
        self.send("trash",items=self.trash_items())

    def auto_archive(self):
        """Move cards that stayed in «Готово» for N days to the archive. Never touches active work."""
        days=self.settings.get("autoArchive",0)
        if not days:return True
        cutoff=(datetime.datetime.now()-datetime.timedelta(days=days)).isoformat(" ",timespec="seconds")
        keys=[k for k,c in self.cards.items() if c.get("stage")=="done" and not c.get("archive")
              and (c.get("doneAt") or c.get("date",""))<cutoff and k not in self.protected()]
        for k in keys:self.cards[k]["archive"]=True
        if keys:
            self.changed(keys)
            self.sync()
        return True

    def remove_entry(self,m):
        project=m["action"]=="removeProject"
        def target():
            if project:
                p=m["pid"]
                keys={k for k,c in self.cards.items() if c["project"]==p}
                return "p"+sources.pid(p),self.settings["projects"][p],keys
            k=m["key"]
            return "c"+k[5:],self.cards[k].get("title") or "Без названия",{k}
        marker,name,keys=target()
        if keys.intersection(self.protected()):raise ValueError("Сначала завершите работу с активной задачей.")
        subject=(f"проект «{name}» вместе с задачами (включая архив, всего {len(keys)})"
                 if project else f"задачу «{name}» вместе с перепиской")
        scope=" на Ubuntu и Mac" if self.cfg.get("ssh") else ""
        if not self.confirm(f"Убрать {subject} из Центра задач{scope}?\n\nПапки, файлы, репозитории и исходные чаты сохранятся. Переписку можно вернуть из «Корзины» на этом компьютере."):return
        if target()!=(marker,name,keys):raise ValueError("Состав доски изменился. Проверьте выбор ещё раз.")
        detached=self.detach({marker})
        self.send("changed",projects=self.settings["projects"],cards={},detached=detached)
        self.sync()

    def sync(self):
        if not self.cfg.get("ssh") or self.syncing:return True
        if self.protected():
            self.send("sync",state="Mac · после заданий")
            return True
        self.syncing=True
        now=sources.snapshot(self.settings["projects"],self.cards,self.removed)
        def worker():
            try:result=sources.exchange(self.cfg,self.base,now)
            except Exception:result=None
            GLib.idle_add(self.synced,result,now)
        threading.Thread(target=worker,daemon=True).start()
        return True

    def synced(self,response,sent):
        self.syncing=False
        if response is None:
            self.send("sync",state="Mac · нет связи")
            return
        if self.protected():
            self.send("sync",state="Mac · после заданий")
            return
        rows=response["rows"]
        markers={k for k,r in rows.items() if r.get("removed")=="1"}
        new=markers-self.removed
        detached=self.detach(new)
        projects=self.settings["projects"]
        # Rebase edits made during the request without replacing any live job or draft.
        current=sources.snapshot(projects,self.cards,self.removed)
        applied={}
        for k,r in rows.items():
            merged=dict(r)
            for f,v in current.get(k,{}).items():
                if v!=sent.get(k,{}).get(f):merged[f]=v
            applied[k]=merged
        names=dict(projects)
        keys=sources.apply(applied,projects,self.cards,date(),self.removed)
        self.base=rows
        if keys or projects!=names or new:self.changed(keys,detached)
        put("sync",rows)
        if response["conflicts"]:
            items=[dict(key="card-"+x["id"][1:],title=self.cards.get("card-"+x["id"][1:],{}).get("title","") or "Задача",
                        field=x["field"],local=x["local"],shared=x["shared"])
                   for x in response["conflicts"] if x.get("field") in ("title","stage","star","archive")
                   and "card-"+x["id"][1:] in self.cards]
            if items:self.send("conflicts",items=items[:20])
            else:self.send("notice",text="Одновременные правки. Сохранена первая версия поля. Другой вариант записан на Mac в журнал обмена.")
        self.send("sync",state="Mac · "+date()[11:16])

    def import_sources(self):
        if self.importing or not self.cfg.get("repos"):return True
        self.importing=True
        self.send("sources",state="Обновляем GitHub…")
        repos=[repo for repo in self.cfg["repos"] if "p"+sources.ident("https://github.com/"+repo) not in self.removed]
        def worker():
            try:result=sources.github(dict(self.cfg,repos=repos))
            except Exception:result=None
            GLib.idle_add(self.imported,result)
        threading.Thread(target=worker,daemon=True).start()
        return True

    def imported(self,items):
        self.importing=False
        if items is None:
            self.send("sources",state="GitHub · нет связи")
            return
        keys=sources.attach(items,self.settings["projects"],self.cards,date(),self.removed)
        if keys:self.changed(keys)
        self.send("sources",state="GitHub · "+date()[11:16])
        self.sync()

    def dispatch(self,m):
        action=m["action"]
        if action=="init":
            images={}
            for k,name in [(DEV,"development"),(EDIT,"marketing")]:
                images[k]="data:image/jpeg;base64,"+base64.b64encode((HERE.parent/"Resources/Portraits"/(name+".jpg")).read_bytes()).decode()
            self.send("init",settings=self.settings,cards=self.cards,images=images,defaults=DEFAULTS,reportNotes=self.report_notes,
                      roles=ROLES,modes=MODES,ocProjects=oc.projects(),projectLabels=self.cfg.get("project_labels",{}),
                      examples=EXAMPLES,busy=self.locked(),
                      codexModels=codex_models(),claudeModels=claude_models(),replies=self.replies(),dictation=dictation.available())
            self.refresh()
            self.sync()
            self.import_sources()
            return
        if action=="sync":self.sync();self.import_sources();return
        if action=="phone":return self.phone.panel()
        if action in ("removeProject","delete"):return self.remove_entry(m)
        if action=="trash":return self.send("trash",items=self.trash_items())
        if action=="restore":return self.restore(m["card"])
        if action=="clipboard":
            if m["command"] in ("Cut","Copy","Paste","SelectAll","Undo","Redo"):
                self.view.execute_editing_command(m["command"])
            return
        if action=="chat":
            link=m["link"].strip()
            if not sources.valid(link) or not link.startswith(("https://chatgpt.com/c/","codex://threads/")):
                raise ValueError("Укажите прямую ссылку на чат ChatGPT или Codex.")
            keys=sources.attach([dict(title=m["title"].strip() or "Чат",url=link)],self.settings["projects"],self.cards,date(),self.removed)
            if "card-"+sources.ident(link) not in self.cards:
                raise ValueError("Этот чат или его проект уже убрали из Центра задач.")
            self.changed(keys)
            self.update("card-"+sources.ident(link),True)
            self.sync()
            return
        if action=="ocKeys":self.service_key();return
        if action=="models":self.refresh_models();return
        if action=="limits":self.refresh();return
        if action=="replies":
            items=[dict(label=str(r.get("label",""))[:30].strip(),text=str(r.get("text","")).strip()[:2000]) for r in m["items"]][:40]
            put("quick-replies",[r for r in items if r["text"]])
            self.send("replies",items=self.replies())
            return
        if action=="dictate":
            self.dictation.start(m.get("key"))
            return
        if action=="dictateStop":
            self.dictation.stop()
            return
        if action=="closed":
            if not self.busy:self.destroy()
            return
        if action=="project":
            name=m["name"].strip()[:80]
            if not name:raise ValueError("Укажите название проекта.")
            pid=m.get("pid") or uuid.uuid4().hex
            if m.get("pid") and pid not in self.settings["projects"]:return
            self.settings["projects"][pid]=name
            put("settings",self.settings)
            self.send("projects",projects=self.settings["projects"],pid=pid)
            return
        if action=="prefs":
            for k in ("selected","project","theme","width"):
                if k in m:self.settings[k]=m[k]
            if isinstance(m.get("modePanel"),bool):
                self.settings["modePanel"]=m["modePanel"]
            if type(m.get("autoArchive")) is int and 0<=m["autoArchive"]<=365:
                self.settings["autoArchive"]=m["autoArchive"]
                put("settings",self.settings)
                self.auto_archive()
            if isinstance(m.get("ocTrust"),list):
                self.settings["ocTrust"]=[v for v in m["ocTrust"] if isinstance(v,str) and v in oc.projects()][:50]
            put("settings",self.settings)
            return
        if action=="new":
            if m["pid"] not in self.settings["projects"] or m["area"] not in DEFAULTS:return
            k="card-"+uuid.uuid4().hex
            self.cards[k]=dict(text="",draft="",date=date(),stage=m.get("stage") if m.get("stage") in ("ready","inbox") else "inbox",
                mode="webGPT",area=m["area"],roles=DEFAULTS[m["area"]],project=m["pid"],status="Черновик",events=[])
            self.update(k,True)
            return
        k=m["key"]
        c=self.cards[k]
        if action=="development":
            try:development.dispatch(self,k,m,GLib)
            except (ValueError,KeyError,TypeError,OSError) as exc:
                self.send("development",key=k,request=m["request"],error=str(exc) if type(exc)==ValueError else "Действие недоступно.")
            return
        if self.sites.pending:
            pk,field,prompt,request,draft=self.sites.pending
            if action=="webClose":self.sites.close();return
            if k!=pk:return
            if action=="webInsert":self.sites.insert();return
            if action=="webSelection":self.sites.take_selection();return
            if action=="webLast":self.sites.take_selection(last=True);return
            if action=="webCopy":
                Gtk.Clipboard.get(chats.Gdk.SELECTION_CLIPBOARD).set_text(prompt,-1)
                self.send("notice",text="Нажмите Ctrl + V в поле сообщения на сайте.")
                return
            if action=="webSave":
                response=m["response"].strip()
                if not response or len(response.encode())>180000:
                    raise ValueError("Добавьте ответ до 180 КБ.")
                if draft!=c.get("draft") or field!=c["mode"]:
                    raise ValueError("Карточка изменилась. Скопируйте ответ перед возвратом.")
                uri=chats.browser_uri(field,self.sites.pages[field].get_uri())
                if chats.conversation(field,uri):c[field]=uri
                self.record(c,**request)
                c.update(stage="review",status="Ответ добавлен вручную",events=[
                    dict(engine=chats.SERVICES[field][0]+" · сайт",kind="Добавлено вручную",answer=response,at=time.time())])
                self.update(k)
                self.sites.close()
                return
            if action not in ("web","origin"):return
        if action=="readPages":
            urls=m["urls"]
            req=m["request"]
            if k in self.page_requests:
                self.send("pageResult",key=k,request=req,error="Предыдущее чтение ещё идёт. Повторите через минуту.")
                return
            if not 1<=len(urls)<=5:raise ValueError("Допускается от одной до пяти ссылок.")
            self.page_requests[k]=req
            def finished_pages(results,error):
                self.page_requests.pop(k,None)
                self.send("pageResult",key=k,request=req,results=results,error=error)
            def read_pages():
                try:
                    with ThreadPoolExecutor(max_workers=3) as pool:
                        results=list(pool.map(lambda u:pages.fetch(u,sources.environment()),urls))
                    error="\n".join(u+"\n"+r["error"] for u,r in zip(urls,results) if "error" in r)
                    if not error and len(pages.prompt("",results).encode())>180000:
                        error="Суммарный объём источников превышает 180 КБ. Используйте выдержку или меньше ссылок."
                except Exception:results,error=[],"Не удалось прочитать источники."
                GLib.idle_add(finished_pages,[] if error else results,error)
            threading.Thread(target=read_pages,daemon=True).start()
            return
        if action=="web":
            url=m["url"]
            u=urlsplit(url)
            if (u.scheme not in ("https","http") or not u.hostname or u.username is not None
                    or len(url)>8192 or any(ord(v)<33 or v=="\\" for v in url)):
                raise ValueError("Нужна обычная веб-ссылка без логина и пароля.")
            try:Gio.AppInfo.launch_default_for_uri(url,None)
            except GLib.Error:raise ValueError("Не удалось открыть браузер.")
            return
        if action=="origin" and sources.valid(c.get("link","")):
            Gio.AppInfo.launch_default_for_uri(c["link"],None)
            return
        if action=="stop" and k in self.busy:
            task=self.busy[k]
            task.cancelled.set()
            if task.future.cancel():
                restore_draft(c)
                self.finished(k,"Снято с очереди")
            return
        if action=="save":
            text=m["text"]
            if not text:raise ValueError("Нет текста для сохранения.")
            p=self.file(True)
            if p:
                try:
                    if p.suffix.lower()==".docx":docx.write(p,text)
                    else:
                        with p.open("x",encoding="utf-8") as f:f.write(text)
                except FileExistsError:raise ValueError("Такой файл существует. Выберите новое имя.")
                self.send("notice",text="Сохранено в "+p.name)
            return
        if k in self.busy:return
        if c.get("oc"):
            o=c["oc"]
            if k in self.oc.inflight:
                self.send("notice",text="Идёт запрос к Job Manager. Повторите действие через несколько секунд.")
            elif action=="ocObserve":self.oc.act(k,"observe")
            elif action=="ocCancel" and self.confirm("Запросить отмену у Job Manager? Выполненные вызовы API могут быть платными."):
                self.oc.act(k,"cancel")
            elif action=="ocConfirm" and o["state"]=="waiting_confirmation" and m.get("token")==o["body"]["idempotency_key"]:
                if oc.writing(o["body"]) and (not o.get("dest") or m.get("publish")!=o["dest"]["repo"]):
                    raise ValueError("Нужно согласие на публикацию ветки.")
                o["jev_requested"]=oc.jev_opt_in(self.oc.specialists,m.get("jev",False))
                self.update(k)
                self.oc.act(k,"confirm")
            elif action=="ocMissing" and o.get("missing"):self.oc.finish(k,{},"Задание не найдено. Черновик сохранён.")
            return
        if action=="ocStart":
            self.oc.accept(k,m["token"],m.get("publish"),m.get("jev",False),m.get("maxCalls"))
            return
        if action=="body":
            url=c.get("link","")
            if not sources.valid(url) or not url.startswith("https://github.com/"):return
            repo="/".join(url.split("/")[3:5])
            if repo not in self.cfg.get("repos",[]):return
            def body():
                try:
                    import subprocess
                    p=subprocess.run(["gh","api","--hostname","github.com","repos/"+repo+"/issues/"+url.split("/")[-1],
                                      "--jq",".body // \"\""],capture_output=True,timeout=16,env=sources.environment(),check=True)
                    text=p.stdout.decode().strip()
                    if not text or len(text.encode())>100000:raise ValueError()
                    GLib.idle_add(lambda:self.send("attached",key=k,text="\nОписание из GitHub (материал)\n"+text+"\n"))
                except Exception:
                    GLib.idle_add(lambda:self.send("notice",text="Описание отсутствует, слишком велико или недоступно. Откройте оригинал."))
            threading.Thread(target=body,daemon=True).start()
            return
        if action in ("attach","start") and k in self.reading_files:
            raise ValueError("Дождитесь добавления файлов.")
        if action=="attach":
            d=Gtk.FileChooserDialog(title="Добавить файлы в карточку",transient_for=self,action=Gtk.FileChooserAction.OPEN)
            d.set_select_multiple(True)
            d.set_local_only(True)
            d.add_buttons("Отмена",Gtk.ResponseType.CANCEL,"Добавить",Gtk.ResponseType.OK)
            paths=d.get_filenames() if d.run()==Gtk.ResponseType.OK else []
            d.destroy()
            if paths:
                self.reading_files.add(k)
                self.send("notice",text="Добавляем файлы…")
                def finish(files):
                    self.reading_files.discard(k)
                    card=self.cards[k]
                    card.setdefault("materials",[]).extend(files)
                    put(k,card)
                    self.send("materials",key=k,files=card["materials"])
                    self.send("notice",text="Добавлено файлов — "+str(len(files))+". Нажмите на имя, чтобы проверить текст." if files else "Файлы недоступны.")
                def load():
                    files=[]
                    try:
                        for path in paths:
                            if os.path.isfile(path):files.append(material.attachment(Path(path)))
                    finally:GLib.idle_add(finish,files)
                threading.Thread(target=load,daemon=True).start()
            return
        if action in ("removeMaterial","editMaterial","folder"):
            files=c.get("materials",[])
            f=next((f for f in files if f["id"]==m["id"]),None)
            if not f:return
            if f.get("source") and action!="removeMaterial":
                raise ValueError("Для другого фрагмента заново выберите строки через @.")
            if action=="folder":
                p=Path(f["path"])
                if not p.is_file():raise ValueError("Файл перемещён или недоступен. Выберите его заново.")
                Gio.AppInfo.launch_default_for_uri(p.parent.as_uri(),None)
                return
            if action=="removeMaterial":files.remove(f)
            else:
                if len(m["text"].encode())>material.MAX_TEXT:raise ValueError("Сократите текст до 100 КБ.")
                f.update(text=m["text"],pending=True)
            put(k,c)
            self.send("materials",key=k,files=files)
            return
        if action=="edit":
            for field in ("title","draft","mode","ocProject","ocWrite","ocModel","ocReviewer","ocAfter","model","effort","claudeEffort","codexModel","codexSpeed","roles","star","archive","stage","area","project"):
                if field not in m:continue
                v=m[field]
                if field=="ocWrite" and type(v) is not bool:continue
                if field=="ocAfter" and (not isinstance(v,str) or len(v)>32):continue
                if field in ("ocModel","ocReviewer") and (not isinstance(v,str) or len(v)>128):continue
                if field=="ocProject" and v and v not in oc.projects():continue
                if field=="stage" and (v not in STAGES or v=="active"):continue
                if field=="mode" and v not in MODES:continue
                if field=="area" and v not in DEFAULTS:continue
                if field=="project" and v not in self.settings["projects"]:continue
                if field=="roles" and any(t not in ROLES for t in v):continue
                if field=="model" and (not isinstance(v,str) or (v and not claude_choice(v))):continue
                if field=="claudeEffort" and v not in ("",)+CLAUDE_EFFORTS:continue
                if field=="effort" and v not in ("",)+CODEX_EFFORTS:continue
                if field=="codexModel" and not isinstance(v,str):continue
                if field=="codexSpeed" and v not in ("","fast"):continue
                if field=="stage" and v=="done" and c.get("stage")!="done":c["doneAt"]=date()
                c[field]=v
            put(k,c)
            return
        if action!="start":return
        if c.get("archive"):raise ValueError("Верните карточку из архива.")
        text=c.get("draft","").strip()
        if not text:raise ValueError("Введите поручение.")
        files=c.get("materials",[])
        if any(f["pending"] and (not f["text"].strip() or f["partial"]) for f in files):
            if not self.confirm("Есть файлы без текста или с выдержкой. ИИ получит только доступный текст. Продолжить?"):return
        if c.get("originJob") or c.get("workPlan") or any(f.get("source") and f.get("pending") for f in files):
            development.binding(c,development.target(self.settings,c),c["mode"]=="opencode" and c.get("ocWrite"),c.get("ocAfter",""))
        request,prompt=compose(c,text,m.get("pages",[]),self.oc.limits["taskBytes"] if c["mode"]=="opencode" else oc.LEGACY_BYTES)
        if c["mode"]=="opencode":
            if k in self.reading_files:raise ValueError("Дождитесь добавления файлов.")
            self.oc.prepare(k,request,prompt)
            return
        if c["mode"] in chats.SERVICES:
            self.sites.show(k,c["mode"],prompt,request)
            return
        mode=SIMPLE.get(c["mode"],c["mode"])
        picked="Выбран по лимитам"
        if mode=="auto":
            # Stale limits no longer block the start: use the last known figures, else Codex.
            if time.time()-self.asof>=300:self.refresh()
            try:mode="codex" if choose(self.limits,time.time())=="Codex" else "claude"
            except ValueError:
                mode="codex";picked="Выбран Codex · лимиты неизвестны"
        engines={"codex":["Codex"],"claude":["Claude Code"]}.get(mode,["Codex","Claude Code"])
        for engine in engines:
            if time.time()-self.asof<300 and any(r["general"] and r["remaining"]==0 and (not r["reset"] or r["reset"]>time.time()) for r in self.limits.get(engine,[])):
                raise ValueError(engine+" исчерпал лимит. Обновите показатели или смените режим.")
        self.record(c,**request)
        task=SimpleNamespace(cancelled=threading.Event(),event=lambda e:self.event(k,e),
                             finished=lambda result:self.finished(k,result))
        self.busy[k]=task
        self.update(k)
        job=dict(c,text=prompt,mode=mode)
        job.pop("materials",None)
        if c["mode"] in SIMPLE:job["roles"]=[]
        if c["mode"]=="auto":
            job["roles"]=[]
            self.event(k,dict(engine=engines[0],kind=picked,at=time.time()))
        def work():
            GLib.idle_add(self.started,k)
            Window.run(task,job)
        task.future=self.pool.submit(work)

    def record(self,c,raw,user_text,text,refs,omitted=0,referred=0):
        files=c.get("materials",[])
        if c["events"] or c.get("started"):
            c.setdefault("original",c["text"])
            c.setdefault("turns",[]).append({f:c[f] for f in ("text","sourceInfo","events","date","status","elapsed","replyMode") if f in c})
        c["pendingFiles"]=[f["id"] for f in files if f["pending"]]
        c["inputText"]=raw
        c["sourceInfo"]=dict(offset=len(user_text.encode("utf-16-le"))//2,items=[
            dict(title=r["title"],size=len(r["text"])) for r in refs]) if refs else None
        for f in files:f["pending"]=False
        c.update(replyMode=c["mode"],text=text,draft="",stage="ready",events=[],status="В очереди",date=date(),started=time.time(),elapsed=None)
        if not c.get("title"):c["title"]=(c.get("original") or text).splitlines()[0][:120]

    def started(self,k):
        self.cards[k].update(status=RUNNING,stage="active",started=time.time())
        self.update(k)

    def event(self,k,e):
        self.cards[k]["events"].append(e)
        self.update(k)

    def finished(self,k,result):
        c=self.cards[k]
        task=self.busy.pop(k)
        cancelled=task.cancelled.is_set()
        c.update(status=("Остановлено" if cancelled and result!="Снято с очереди" else result),
                 stage="review",elapsed=time.time()-c["started"])
        self.update(k)
        if not self.busy:self.refresh();self.sync()

    def closing(self,*_):
        self.dictation.cancel()
        if self.sites.pending:self.send("notice",text="Сохраните ответ или нажмите «Назад» в карточке.")
        elif self.reading_files:self.send("notice",text="Дождитесь добавления файлов.")
        elif self.busy:self.send("notice",text="Сначала остановите задание или дождитесь ответа.")
        elif not self.closing_now:
            self.closing_now=True
            self.send("close")
        else:return False
        return True

def open_card(app,k):
    w=next(iter(app.get_windows()),None)
    if not w:return
    w.present()
    if k in w.cards:w.update(k,True)

def activate(app):
    notify.install(app,lambda k:open_card(app,k))
    w=next(iter(app.get_windows()),None) or Desk(app)
    w.show_all()
    w.present()

if __name__=="__main__":
    os.umask(0o077)
    app=Gtk.Application(application_id="app.aicommandcenter.ubuntu")
    app.connect("activate",activate)
    app.run(None)
