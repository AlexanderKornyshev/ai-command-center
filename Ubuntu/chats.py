"""Isolated website views. No board scripts, message bridge, or credential import."""
import json
import re
from urllib.parse import urlsplit
from gi.repository import Gio, Gtk, WebKit2, GLib, Gdk

SERVICES = {"webGPT":("ChatGPT","https://chatgpt.com/","c/"),
            "webClaude":("Claude","https://claude.ai/","chat/")}

def conversation(field,url):
    _,root,path=SERVICES[field]
    return bool(re.fullmatch(re.escape(root+path)+r'[0-9a-fA-F-]{36}',url or ''))

def allowed(url):
    try:
        u=urlsplit(url)
        return u.scheme=="https" and u.hostname and u.username is None
    except ValueError:
        return False

def browser_uri(field,uri):
    # Never hand off login redirects or authentication parameters.
    root=SERVICES[field][1]
    uri=(uri or "").split("?")[0].split("#")[0]
    return uri if conversation(field,uri) else root

class Sites:
    def __init__(self,desk,home):
        self.desk,self.home=desk,home
        self.stack=Gtk.Stack()
        self.pages={}
        self.root=Gtk.Paned(orientation=Gtk.Orientation.HORIZONTAL)
        self.stack.set_no_show_all(True)
        self.root.pack1(self.stack,True,True)
        self.root.pack2(desk.view,True,True)
        self.pending=None

    def policy(self,v,d,kind):
        if kind in (WebKit2.PolicyDecisionType.NAVIGATION_ACTION,WebKit2.PolicyDecisionType.NEW_WINDOW_ACTION):
            uri=d.get_navigation_action().get_request().get_uri() or ""
            if uri!="about:blank" and not allowed(uri) and not uri.startswith("blob:https://"):
                d.ignore()
                return True
        if kind==WebKit2.PolicyDecisionType.RESPONSE and not d.is_mime_type_supported():
            d.download()
            return True
        return False

    def popup(self,parent,action):
        v=WebKit2.WebView.new_with_related_view(parent)
        win=Gtk.Window(transient_for=self.desk,destroy_with_parent=True)
        win.set_default_size(700,760)
        win.add(v)
        v.connect("decide-policy",self.policy)
        v.connect("notify::uri",lambda view,_:win.set_title((urlsplit(view.get_uri() or "").netloc or "Новое окно")))
        v.connect("close",lambda _v:win.destroy())
        win.show_all()
        return v

    def download(self,ctx,d):
        from pathlib import Path
        def choose(download,name):
            box=Gtk.FileChooserDialog(title="Сохранить файл из чата",transient_for=self.desk,action=Gtk.FileChooserAction.SAVE)
            box.add_buttons("Отмена",Gtk.ResponseType.CANCEL,"Сохранить",Gtk.ResponseType.OK)
            box.set_current_name(Path(name or "Файл").name)
            target=box.get_filename() if box.run()==Gtk.ResponseType.OK else None
            box.destroy()
            if target and not Path(target).exists():
                download.set_allow_overwrite(False)
                download.set_destination(Path(target).as_uri())
            else:
                download.cancel()
                if target:self.desk.send("notice",text="Файл существует. Выберите другое имя.")
            return True
        d.connect("decide-destination",choose)

    def build(self,field):
        title,root,_=SERVICES[field]
        folder=self.home/"websites"/field
        folder.mkdir(mode=0o700,parents=True,exist_ok=True)
        manager=WebKit2.WebsiteDataManager(base_data_directory=str(folder/"data"),base_cache_directory=str(folder/"cache"))
        ctx=WebKit2.WebContext.new_with_website_data_manager(manager)
        ctx.set_preferred_languages(["ru-RU","ru","en"])
        ctx.get_cookie_manager().set_persistent_storage(str(folder/"cookies.db"),WebKit2.CookiePersistentStorage.SQLITE)
        ctx.connect("download-started",self.download)
        v=WebKit2.WebView.new_with_context(ctx)
        v.connect("decide-policy",self.policy)
        v.connect("create",self.popup)
        box=Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
        toolbar=Gtk.Box(spacing=6,margin=6)
        box.pack_start(toolbar,False,False,0)
        box.pack_start(v,True,True,0)
        def button(label,action,hint):
            b=Gtk.Button(label=label)
            b.set_tooltip_text(hint)
            b.connect("clicked",lambda _:action())
            toolbar.pack_start(b,False,False,0)
            return b
        button("‹",v.go_back,"Назад")
        button("↻",v.reload,"Обновить страницу")
        button("Главная",lambda:v.load_uri(root),"Открыть главную страницу "+title)
        address=Gtk.Entry(editable=False)
        toolbar.pack_start(address,True,True,0)
        def update(*_):
            u=urlsplit(v.get_uri() or "")
            address.set_text(u.scheme+"://"+u.netloc+u.path if u.netloc else "")
            address.set_position(0)
        v.connect("notify::uri",update)
        def external():
            try:Gio.AppInfo.launch_default_for_uri(browser_uri(field,v.get_uri()),None)
            except GLib.Error:self.desk.send("notice",text="Браузер недоступен.")
        button("В браузере ↗",external,"Если сайт ограничивает вход или функции, откройте его в браузере")
        def failed(*_):
            if self.stack.get_visible_child_name()==field:self.desk.send("notice",text="Страница недоступна. Нажмите «В браузере ↗».")
            return False
        v.connect("load-failed",failed)
        v.connect("web-process-terminated",failed)
        self.stack.add_named(box,field)
        box.show_all()
        self.pages[field]=v
        return v

    def show(self,k,field,prompt,request):
        if self.pending:raise ValueError("Завершите или отмените предыдущий вопрос.")
        v=self.pages.get(field) or self.build(field)
        c=self.desk.cards[k]
        target=browser_uri(field,c.get(field))
        if getattr(v,"acc_key",None)!=k:
            v.load_uri(target)
            v.acc_key=k
        self.stack.show()
        self.stack.set_visible_child_name(field)
        self.root.set_position(int(self.root.get_allocated_width()*.53))
        self.pending=(k,field,prompt,request,c.get("draft"))
        self.desk.send("webReady",key=k,field=field,prompt=prompt)

    def close(self):
        self.pending=None
        self.stack.hide()
        self.desk.send("webClosed")

    def insert(self):
        # User-initiated insertion only, strictly scoped to an empty message editor.
        _,field,prompt,_,_=self.pending
        v=self.pages[field]
        root=SERVICES[field][1]
        uri=(v.get_uri() or "").split("?")[0].split("#")[0]
        if uri not in (root,root+"new") and not conversation(field,uri):
            raise ValueError("Сначала войдите на сайт и выберите поле сообщения.")
        v.grab_focus()
        script="""((expected, message)=>{
            if(location.href!==expected)return false;
            const fields=[...document.querySelectorAll('#prompt-textarea,#mobile-composer-prompt,.ProseMirror[contenteditable=true],textarea[data-testid="chat-input"]')]
                .filter(e=>e.getBoundingClientRect().height>0 && (e.isContentEditable || e.tagName==='TEXTAREA'));
            if(fields.length!==1)return false;
            const field=fields[0];
            if((field.value || field.innerText || '').trim())return false;
            field.focus();
            return document.execCommand('insertText',false,message);
        })("""+json.dumps(v.get_uri())+","+json.dumps(prompt)+")"
        def inserted(view,result,_):
            try:ok=view.evaluate_javascript_finish(result).to_boolean()
            except GLib.Error:ok=False
            if not ok:self.desk.send("notice",text="Нужно пустое поле чата. Можно нажать «Скопировать вопрос» и Ctrl + V.")
        v.evaluate_javascript(script,-1,"acc.editor",None,None,inserted,None)

    # Last finished assistant message. Read-only, isolated world; refuses while the answer is still streaming.
    LAST_ANSWER="""(()=>{
        if(document.querySelector('[data-testid="stop-button"],[data-is-streaming="true"]'))return 'acc:busy';
        const found=[...document.querySelectorAll('[data-message-author-role="assistant"],.font-claude-response,[data-testid="assistant-message"]')]
            .filter(e=>e.innerText&&e.innerText.trim());
        return found.length?found.at(-1).innerText:'';
    })()"""

    def take_selection(self,last=False):
        # User-directed import of highlighted text only. Isolated JS world, no page bridge.
        pending=self.pending
        k,field,*_=pending
        v=self.pages[field]
        root=SERVICES[field][1]
        current=v.get_uri() or ""
        uri=current.split("?")[0].split("#")[0]
        if uri not in (root,root+"new") and not conversation(field,uri):
            raise ValueError("Выберите ответ в разговоре на сайте.")
        def done(view,result,_):
            if self.pending is not pending or view.get_uri()!=current:return
            try:
                text=view.evaluate_javascript_finish(result).to_string().strip()
                if text=="acc:busy":raise ValueError("Сайт ещё пишет ответ. Дождитесь окончания.")
                if not text:raise ValueError("Ответ не найден. Выделите его слева и нажмите «Добавить выделенное»." if last else "Сначала выделите текст ответа слева.")
                self.desk.dispatch(dict(action="webSave",key=k,response=text))
            except (ValueError,GLib.Error,OSError) as e:
                self.desk.send("notice",text=str(e) if type(e)==ValueError else "Скопируйте ответ вручную.")
        script=self.LAST_ANSWER if last else "window.getSelection().toString()"
        v.evaluate_javascript(script, -1, "acc.selection", None, None, done, None)
