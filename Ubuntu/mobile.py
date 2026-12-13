"""Private Android access to this running desk. All mutations run on its GTK thread."""
import ctypes
import datetime as dt
import hashlib
import hmac
import ipaddress
import json
import os
import re
import secrets
import ssl
import subprocess
import threading
import time
import uuid
from concurrent.futures import Future
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

import opencode_jobs as oc
import development as dev
import notify
from local import DEFAULTS, DEV

PORT=47861
STAGES={"active":("В работе","#52dfea"),"ready":("Очередь","#bdb1ff"),"review":("На проверке","#ffc274"),
        "inbox":("Разобрать","#a4b4c5"),"done":("Готово","#60d9ad")}
LAN=[ipaddress.ip_network(x) for x in ("10.0.0.0/8","172.16.0.0/12","192.168.0.0/16")]
TAIL=ipaddress.ip_network("100.64.0.0/10")

def addresses():
    rows=json.loads(subprocess.check_output(["/usr/sbin/ip","-j","-4","addr","show","up"],timeout=3))
    found={}
    for row in rows:
        name=row["ifname"]
        for item in row["addr_info"]:
            ip=ipaddress.ip_address(item["local"])
            if name=="tailscale0" and ip in TAIL:found["Tailscale"]=str(ip)
            elif name.startswith(("wl","wlan")) and any(ip in net for net in LAN):
                found["Домашний Wi-Fi"]=str(ip)
    return found

def iso(value):
    return dt.datetime.fromtimestamp(value).astimezone().isoformat() if value else ""

def progress(c):
    active=c.get("oc")
    if active:
        params=active["body"]["parameters"]
        return dict(id=active.get("id",""),state=active["state"],model=params["codex_model"],qa=active["qa"],
                    project=params["codex_project"],sessions=active.get("sessions",[]),error=active.get("error",""),
                    jev=active.get("jev",""),since=active.get("since"),live=True)
    if c.get("ocFailures") and c.get("status")==c["ocFailures"][-1].get("reason"):
        return dict(c["ocFailures"][-1],live=False)
    return next((dict(e["ocProof"],live=False) for e in reversed(c["events"]) if e.get("ocProof")),None)

def phone_alert(c):
    """Fingerprint a pending action, never a draft, title, prompt, report or credential."""
    job=c.get("oc") or {}
    if job.get("state")=="waiting_confirmation":
        kind="confirm"
        run=job.get("id") or job.get("since")
    elif not job and c.get("stage")=="review":
        status=c.get("status","")
        last=(c.get("ocFailures") or [{}])[-1]
        failed=last.get("reason")==status
        kind="stopped" if failed or notify.stopped(status) else "review"
        event=(c.get("events") or [{}])[-1]
        run=(last.get("id") or last.get("key")) if failed else event.get("task") or event.get("at")
    else:
        return None
    # A second run can finish in the same stage between polls. Editing a title
    # also updates the card date, so don't use that date as the event identity.
    stamp=hashlib.sha256(str((run,c.get("started"),c.get("elapsed"))).encode()).hexdigest()[:32]
    return kind+"-"+stamp


def summary(d,k,c):
    o=c.get("oc") or {}
    running=k in d.busy or bool(o)
    status=oc.STATES.get(o.get("state"),c.get("status",""))
    preview=next((e["answer"] for e in reversed(c["events"]) if e.get("answer")),"")
    rows=o.get("sessions",[])
    start=o.get("since") or c.get("started")
    return dict(id=k,project=c["project"],title=c.get("title") or c.get("text","")[:80] or "Новая задача",
                stage=STAGES[c["stage"]][0],agent="OpenCode" if o else c.get("mode",""),area=c["area"],
                photo="development.jpg" if c["area"]==DEV else "marketing.jpg",reference=c.get("ref",""),
                color="#52dfea",running=running,progress=status,updated=c["date"].replace(" ","T"),
                preview=(status if running else preview or status)[:165],started=iso(start) if running else "",
                approvals=0,starred=bool(c.get("star")),liveRoles=len(rows),doneRoles=sum(s["state"]=="completed" for s in rows))

def phone_write_summary(proof,notes=None):
    """Render saved writes on the phone without changing the saved chat or the next prompt."""
    verdict=proof["verdict"]
    lines=[oc.VERDICTS[verdict]+". Правки сохранены отдельно."]
    labels={"chief-reviewer":"Ведущий","project-scout":"Анализ проекта","code-builder":"Разработчик",
            "independent-qa":"Независимая проверка","research-analyst":"Исследование",
            "fact-checker":"Проверка фактов","release-auditor":"Проверка выпуска"}
    rows=[r for r in proof.get("sessions",[]) if r.get("state")=="completed" and r.get("report")]
    covered={r["role"] for r in rows}
    rows.extend(dict(role=role,report=text) for role,text in proof.get("reports",{}).items() if role not in covered)
    for r in rows:
        report=r["report"].strip()
        if not report:continue
        if report in (notes or {}):
            report=notes[report]
        elif r["role"]=="independent-qa" and r.get("id") and r["id"]==proof.get("reviewer"):
            if verdict=="ACCEPT" and re.fullmatch(r"ACCEPT\s+Diff matches the request\.(?:\s+Diff lines: [\d ,–-]+)?",report):
                report="Изменения соответствуют заданию."
            else:report=report.removeprefix(verdict+"\n").strip() or report
        first=" ".join(report.split("\n\n",1)[0].split())
        lines.append(labels.get(r["role"],r["role"])+" · "+first[:200]+("…" if len(first)>200 or "\n\n" in report else ""))
    return "\n\n".join(lines)

def accepted_step(d,c):
    """Offer the current accepted edit only. Job Manager owns chain eligibility."""
    if not getattr(d.oc,"chains",False) or c.get("originJob"):return None
    p=progress(c)
    if (not p or p.get("live") or p.get("state")!="completed" or p.get("verdict")!="ACCEPT"
            or not all(p.get(k) for k in ("project","id","commit","tree","reviewer"))):return None
    return dict(job=p["id"],project=p["project"],commit=p["commit"],tree=p["tree"])

def detail(d,k,c):
    data=summary(d,k,c)
    messages=[]
    def add(author,text,kind,at=None):
        messages.append(dict(author=author,text=text,kind=kind,time=iso(at),files=[],details="",photo="",question=False))
    if c.get("mac"):add("С Mac",c["mac"],"agent")
    latest=progress(c)
    notes=getattr(d,"report_notes",{})
    if latest and notes:
        # Android 0.8.5 shows the first paragraph, then the original in details.
        def display(text):
            note=notes.get(text.strip())
            return note+"\n\nОригинал\n"+text if note else text
        latest["sessions"]=[dict(r,report=display(r["report"])) if r.get("report") else r
                            for r in latest.get("sessions",[])]
        latest["reports"]={k:display(v) for k,v in latest.get("reports",{}).items()}
        # Older failures are outside the current receipt and its verdict.
        earlier=[]
        for failure in reversed(c.get("ocFailures",[])):
            if failure.get("id")==latest.get("id"):continue
            for r in failure.get("sessions",[]):
                note=notes.get((r.get("report") or "").strip())
                if r.get("state")=="completed" and note:
                    earlier.append(dict(role=r["role"],text=note))
        if earlier:data["earlierNotes"]=earlier[:8]
    for turn in [*c.get("turns",[]),c]:
        if turn.get("text"):add("Вы",turn["text"],"user")
        for event in turn["events"]:
            if not event.get("answer"):continue
            answer=event["answer"]
            proof=event.get("ocProof") or {}
            if proof.get("commit") and proof.get("verdict") in oc.VERDICTS:
                answer=phone_write_summary(proof,notes)
                if latest and latest.get("id")==proof.get("id") and latest.get("commit")==proof["commit"]:
                    latest["inChat"]=True
            add(event.get("engine","Ответ"),answer,"agent",event.get("at"))
    if c.get("oc"):add("Вы",c["oc"]["request"]["raw"],"user")
    # Keep the most recent complete messages inside the Android bridge size limit.
    budget=200000
    chosen=[]
    for msg in reversed(messages):
        size=len(msg["text"])
        if size>budget:
            chosen.append(dict(kind="system",author="История",text="Вся переписка доступна на Ubuntu.",files=[],details="",time=""))
            break
        budget-=size
        chosen.append(msg)
    draft=bool(c.get("draft","").strip()) or any(f.get("pending") for f in c.get("materials",[]))
    data.update(workPlan=c.get("workPlan"),after=c.get("originJob",""),continueFrom=accepted_step(d,c),development=True,
                revisions=dev.revisions(c))
    data.update(messages=chosen[::-1],queued=[],approvals=[],mode="OpenCode",model=c.get("ocModel",""),
                engine="Ubuntu",access="",proof=latest,status=c["status"],canStart=not draft and k not in d.protected(),
                defaultProject=c.get("ocProject") or d.settings["projects"].get(c["project"],""),
                limits=d.oc.limits,projects=oc.projects(),models=d.oc.models,catalog=d.oc.catalog,reviewer=c.get("ocReviewer",""),specialists=d.oc.specialists,hasDraft=draft)
    return data

class PhoneAPI:
    def __init__(self,desk,compose):
        self.d,self.compose=desk,compose
        self.pending=None

    def request(self,method,path,body):
        d=self.d
        visible={k:c for k,c in d.cards.items() if not c.get("archive") and c["project"] in d.settings["projects"]}
        if method=="GET" and path=="/api/alerts":
            # PhoneAccess authenticates this snapshot on the GTK thread. Return
            # only actionable IDs and opaque event stamps for client-side deltas.
            return dict(alerts={k:a for k,c in visible.items() if (a:=phone_alert(c))})
        if method=="GET" and path=="/api/board":
            cards=[summary(d,k,c) for k,c in visible.items()]
            return dict(app=dict(theme=d.settings.get("theme","dark")),cards=sorted(cards,key=lambda x:x["updated"],reverse=True),
                        projects=[dict(id=k,name=v) for k,v in d.settings["projects"].items()],
                        stages=[dict(name=t,color=color) for t,color in STAGES.values()])
        if method=="POST" and path=="/api/cards":
            uid=uuid.UUID(body["requestID"])
            if uid.version!=4:raise ValueError("Неверный номер карточки.")
            k="card-"+uid.hex
            pid=body["project"]
            title=body["title"].strip()
            area=body["area"]
            if pid not in d.settings["projects"] or not 1<=len(title)<=100 or area not in DEFAULTS:
                raise ValueError("Проверьте проект, название и направление.")
            if k in d.cards or "c"+uid.hex in d.removed:
                if k in visible and visible[k].get("phoneRequest")==str(uid):return {"id":k}
                raise ValueError("Этот номер уже занят.")
            now=dt.datetime.now().isoformat(" ",timespec="seconds")
            if body.get("fromCard"):
                if body["fromCard"] not in visible or type(body.get("write")) is not bool:
                    raise ValueError("Проверьте исходную карточку и режим продолжения.")
                p=dev.receipt(visible[body["fromCard"]],body["job"])
                if (d.settings["projects"][pid]!=p["project"] or p["commit"]!=body["commit"] or
                        (body["write"] and p["verdict"]!="ACCEPT")):
                    raise ValueError("Проверьте проект и исходную версию.")
                d.cards[k]=dev.continuation(p,pid,body["write"] is True,now)
                d.cards[k].update(draft="",phoneRequest=str(uid))
            else:
                d.cards[k]=dict(project=pid,title=title,text="",draft="",stage="inbox",area=area,roles=DEFAULTS[area],
                                mode="opencode",events=[],date=now,status="Черновик с Android",phoneRequest=str(uid))
            d.update(k)
            return {"id":k}
        match=re.fullmatch(r"/api/cards/(card-[a-zA-Z0-9_-]+)(?:/(preview|start|development|plan))?",path)
        if not match or match[1] not in visible:raise ValueError("Задача не найдена или убрана с доски.")
        k,action=match.groups()
        c=visible[k]
        if method=="GET" and not action:return detail(d,k,c)
        if method!="POST" or not action:raise ValueError("Команда недоступна с телефона.")
        if action=="development":
            # Snapshot on GTK. Slow, read-only work runs on the authenticated TLS handler.
            snapshot=dict(events=list(c["events"]),turns=list(c.get("turns",[])))
            return lambda:dev.remote(body,snapshot)
        if k in d.protected():raise ValueError("Задача занята. Дождитесь окончания работы.")
        if c.get("draft","").strip() or any(f.get("pending") for f in c.get("materials",[])):
            raise ValueError("На Ubuntu есть неотправленный черновик или вложение. Сначала завершите его на компьютере.")
        if action=="plan":
            if body.get("previous")!=c.get("workPlan"):raise ValueError("План изменён на Ubuntu. Откройте его заново.")
            text=body["text"].strip()
            if len(text.encode())>4500:raise ValueError("Сократите план до 4 500 байт.")
            s=body.get("scope")
            if s is not None:
                if not isinstance(s,dict) or body["project"] not in oc.projects():
                    raise ValueError("Выберите проект Ubuntu.")
                dest=oc.destination(body["project"])
                after=c.get("originJob","")
                prior=accepted_step(d,c)
                if prior and s.get("after")==prior["job"] and prior["project"]==body["project"] and s.get("sha")==prior["commit"]:
                    after=prior["job"]
                if s!=dict(project=body["project"],repo=dest["repo"],base=dest["base"],sha=s["sha"],after=after):
                    raise ValueError("Версия плана изменилась.")
                dev.remote_binding(body["project"],True,s["after"],s)
            if text:c["workPlan"]=dict(text=text,scope=s)
            else:c.pop("workPlan",None)
            d.update(k)
            return dict(card=detail(d,k,c))
        if action=="preview":
            after=c.get("originJob","") if body["write"] else ""
            prior=body.get("continueFrom")
            if prior is not None:
                if (body["write"] is not True or prior!=accepted_step(d,c) or prior["project"]!=body["project"]):
                    raise ValueError("Исходная правка изменилась. Снова откройте карточку.")
                after=prior["job"]
                dev.receipt(c,after)
            pinned=dev.binding(c,body["project"],body["write"],after)
            source=dev.remote_binding(body["project"],body["write"],after,body.get("source"),pinned)
            text=body["text"].strip()
            if not text or type(body["write"]) is not bool:raise ValueError("Введите поручение и выберите режим.")
            request,prompt=self.compose(dict(c,mode="opencode"),text,[],d.oc.limits["taskBytes"])
            job=oc.envelope(body["project"],prompt,"",body["write"],body["model"],d.oc.models,after,selected=body.get("reviewer",""),catalog=d.oc.catalog,limits=d.oc.limits)
            dest=oc.destination(body["project"]) if body["write"] else None
            qa=job["parameters"].get("opencode_reviewer") or d.oc.models[body["model"]]
            if prior:
                # The worker rechecks this exact scope before submission and confirmation.
                base=dict(project=prior["project"],repo=dest["repo"],base=dest["base"],sha=prior["commit"],after=after)
                if source is not None and source!=base:raise ValueError("Фрагмент или план относится к другой версии.")
                source=base
            self.pending=(time.monotonic()+300,(k,oc.stamp(c),request,job,dest,qa,d.oc.specialists),source,prior)
            return dict(limits=d.oc.limits,token=job["idempotency_key"],task=prompt,model=body["model"],qa=qa,project=body["project"],
                        repo=dest["repo"] if dest else "",base=(prior["commit"] if prior else "ACCEPT "+after if after else dest["base"]) if dest else "",
                        continueFrom=prior,specialists=d.oc.specialists)
        if not self.pending or self.pending[0]<time.monotonic() or body.get("paid") is not True:
            raise ValueError("Откройте предпросмотр и подтвердите возможные расходы.")
        prepared=self.pending[1]
        if prepared[0]!=k or body.get("token")!=prepared[3]["idempotency_key"]:
            raise ValueError("Предпросмотр устарел.")
        if self.compose(dict(c,mode="opencode"),prepared[2]["raw"],[],d.oc.limits["taskBytes"])[1]!=prepared[3]["parameters"]["codex_task"]:
            raise ValueError("Изменился контекст. Проверьте задание заново.")
        source,prior=self.pending[2:]
        if prior and prior!=accepted_step(d,c):
            raise ValueError("Предыдущая правка изменилась. Откройте предпросмотр заново.")
        self.pending=None
        d.oc.begin(k,prepared,body["token"],body.get("publish"),body.get("jev",False),mobile=True,source=source,max_calls=body.get("maxCalls"))
        return dict(card=detail(d,k,c))

def qr_pixels(text):
    # Ubuntu ships libqrencode with the desktop. Keep the one-time link in memory.
    class QR(ctypes.Structure):
        _fields_=[("version",ctypes.c_int),("width",ctypes.c_int),("data",ctypes.POINTER(ctypes.c_ubyte))]
    lib=ctypes.CDLL("libqrencode.so.4")
    lib.QRcode_encodeString8bit.argtypes=[ctypes.c_char_p,ctypes.c_int,ctypes.c_int]
    lib.QRcode_encodeString8bit.restype=ctypes.POINTER(QR)
    lib.QRcode_free.argtypes=[ctypes.POINTER(QR)]
    code=lib.QRcode_encodeString8bit(text.encode("ascii"),0,1)
    if not code:raise ValueError("Не удалось создать QR-код.")
    try:
        n=code.contents.width
        raw=bytes(code.contents.data[:n*n])
    finally:lib.QRcode_free(code)
    from PIL import Image
    image=Image.new("RGB",(n+8,n+8),"white")
    image.paste(Image.frombytes("L",(n,n),bytes(0 if b&1 else 255 for b in raw)),(4,4))
    side=(n+8)*5
    return side,image.resize((side,side),Image.Resampling.NEAREST).tobytes()

def certificate(root,hosts):
    from cryptography import x509
    from cryptography.hazmat.primitives import hashes,serialization
    from cryptography.hazmat.primitives.asymmetric import ec
    key=ec.generate_private_key(ec.SECP256R1())
    name=x509.Name([x509.NameAttribute(x509.NameOID.COMMON_NAME,"ACC Ubuntu")])
    now=dt.datetime.now(dt.timezone.utc)
    cert=(x509.CertificateBuilder().subject_name(name).issuer_name(name).public_key(key.public_key())
        .serial_number(x509.random_serial_number()).not_valid_before(now-dt.timedelta(minutes=5))
        .not_valid_after(now+dt.timedelta(days=365))
        .add_extension(x509.SubjectAlternativeName([x509.IPAddress(ipaddress.ip_address(h)) for h in hosts]),False)
        .add_extension(x509.BasicConstraints(ca=False,path_length=None),True).sign(key,hashes.SHA256()))
    pem=serialization.Encoding.PEM
    save(root/"phone.pem",key.private_bytes(pem,serialization.PrivateFormat.PKCS8,serialization.NoEncryption())+cert.public_bytes(pem))
    return cert.fingerprint(hashes.SHA256()).hex()

def save(path,data):
    temp=path.with_suffix(".tmp")
    with open(temp,"wb") as file:
        os.fchmod(file.fileno(),0o600)
        file.write(data)
    temp.replace(path)

class PrivateServer(ThreadingHTTPServer):
    daemon_threads=True
    allow_reuse_address=True
    def __init__(self,host,context,owner,port=PORT):
        self.context,self.owner=context,owner
        self.slots=threading.BoundedSemaphore(6)
        super().__init__((host,port),PhoneHandler)

    def verify_request(self,request,client_address):
        peer=ipaddress.ip_address(client_address[0])
        return peer in TAIL if ipaddress.ip_address(self.server_address[0]) in TAIL else any(peer in net for net in LAN)

    def process_request(self,request,address):
        if not self.slots.acquire(False):
            self.shutdown_request(request)
            return
        super().process_request(request,address)

    def process_request_thread(self,request,address):
        try:
            request.settimeout(8)
            with self.context.wrap_socket(request,server_side=True) as secure:
                self.finish_request(secure,address)
        except (OSError,ValueError):pass
        finally:
            request.close()
            self.slots.release()

    def handle_error(self,*_):pass

class PhoneHandler(BaseHTTPRequestHandler):
    server_version="ACC"
    sys_version=""
    def log_message(self,*_):pass
    def do_GET(self):self.handle_phone()
    def do_POST(self):self.handle_phone()

    def handle_phone(self):
        try:
            if self.headers.get("Origin") or self.headers.get("Transfer-Encoding"):
                raise PermissionError()
            size=int(self.headers.get("Content-Length","0"))
            # Escaped UTF-8 is allowed only for a task preview. Keep the smaller
            # limit for pairing, status and all other card operations.
            preview=self.command=="POST" and re.fullmatch(r"/api/cards/card-[a-zA-Z0-9_-]+/preview",self.path)
            if not 0<=size<=(oc.MAX_CARD_BYTES if preview else 32768):raise ValueError()
            data=json.loads(self.rfile.read(size).decode()) if size else {}
            if not isinstance(data,dict):raise ValueError()
            status,result=self.server.owner.call(self.server,self.command,self.path,self.headers.get("Authorization",""),data)
        except (ValueError,TypeError):status,result=400,{"error":"Проверьте запрос."}
        except PermissionError:status,result=401,{"error":"Нужно снова подключить телефон."}
        except Exception:status,result=503,{"error":"Нет подтверждения Ubuntu. Проверьте карточку."}
        payload=json.dumps(result,ensure_ascii=False).encode()
        self.send_response(status)
        self.send_header("Content-Type","application/json; charset=utf-8")
        # A handler owns a single TLS exchange. Never let Android pool the
        # socket for the next update or for a non-repeatable confirmation.
        self.send_header("Connection","close")
        self.send_header("Cache-Control","no-store")
        self.send_header("Content-Length",str(len(payload)))
        self.end_headers()
        self.wfile.write(payload)

class PhoneAccess:
    def __init__(self,desk,home,compose,glib):
        self.d,self.glib=desk,glib
        self.api=PhoneAPI(desk,compose)
        self.root=home/"android"
        self.path=self.root/"access.json"
        self.servers=[]
        self.pair=None
        self.config={}
        self.dialog=None

    def call(self,server,method,path,auth,data):
        answer=Future()
        def run():
            if not answer.set_running_or_notify_cancel():return False
            try:
                if server not in self.servers:raise PermissionError()
                if path=="/api/pair" and method=="POST":
                    if (not self.pair or self.pair[1]<time.monotonic() or
                            not hmac.compare_digest(str(data.get("code","")),self.pair[0])):
                        raise PermissionError()
                    self.pair=None
                    token=secrets.token_hex(32)
                    self.config["digest"]=hashlib.sha256(("Bearer "+token).encode()).hexdigest()
                    save(self.path,json.dumps(self.config).encode())
                    if self.dialog:self.dialog.response(10)
                    self.d.send("notice",text="Android подключён. Доступ можно отключить в меню телефона.")
                    result={"token":token}
                else:
                    if not hmac.compare_digest(hashlib.sha256(auth.encode()).hexdigest(),self.config.get("digest","")):
                        raise PermissionError()
                    result=self.api.request(method,path,data)
                answer.set_result((200,result))
            except PermissionError:answer.set_exception(PermissionError())
            except ValueError as e:answer.set_result((409,{"error":str(e)[:250]}))
            except (TypeError,KeyError,AttributeError):answer.set_result((400,{"error":"Некорректный запрос."}))
            except Exception:answer.set_result((503,{"error":"Проверьте состояние задачи на Ubuntu."}))
            return False
        self.glib.idle_add(run)
        try:
            status,result=answer.result(timeout=12)
            if callable(result):
                try:result=result()
                except ValueError as ex:status,result=409,{"error":str(ex)[:250]}
                except (KeyError,AttributeError,TypeError):status,result=400,{"error":"Некорректный запрос."}
                if server not in self.servers:raise PermissionError()
                if not hmac.compare_digest(hashlib.sha256(auth.encode()).hexdigest(),self.config.get("digest","")):
                    raise PermissionError()
            return status,result
        except TimeoutError:
            answer.cancel()
            raise

    def stop(self):
        self.pair=None
        self.api.pending=None
        servers,self.servers=self.servers,[]
        for srv in servers:
            srv.shutdown()
            srv.server_close()

    def revoke(self):
        self.stop()
        self.config={}
        self.path.unlink(missing_ok=True)
        (self.root/"phone.pem").unlink(missing_ok=True)

    def listen(self,hosts):
        context=ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
        context.minimum_version=ssl.TLSVersion.TLSv1_2
        context.load_cert_chain(self.root/"phone.pem")
        try:
            for host in hosts:
                srv=PrivateServer(host,context,self)
                self.servers.append(srv)
                threading.Thread(target=srv.serve_forever,args=(.1,),daemon=True).start()
        except Exception:
            self.stop()
            raise

    def restore(self):
        if not self.path.exists():return False
        try:
            self.config=json.loads(self.path.read_text())
            available=addresses()
            hosts=[v for k,v in self.config["hosts"].items() if available.get(k)==v]
            if not hosts:raise ValueError()
            self.listen(hosts)
        except Exception:self.d.send("notice",text="Android · проверьте сеть и обновите QR-код в «Доступ с телефона».")
        return False

    def invite(self,hosts):
        self.revoke()
        self.root.mkdir(mode=0o700,parents=True,exist_ok=True)
        pin=certificate(self.root,hosts.values())
        self.config=dict(hosts=hosts)
        self.listen(hosts.values())
        self.pair=(secrets.token_hex(32),time.monotonic()+180)
        return json.dumps(dict(acc=1,hosts=list(hosts.values()),pin=pin,code=self.pair[0]),separators=(",",":"))

    def panel(self):
        from gi.repository import Gtk,GdkPixbuf
        if self.dialog:return
        dialog=Gtk.Dialog(title="Доступ с телефона",transient_for=self.d,modal=True)
        self.dialog=dialog
        box=dialog.get_content_area()
        box.set_border_width(18)
        box.set_spacing(12)
        def label(text):
            v=Gtk.Label(label=text,xalign=0)
            v.set_line_wrap(True)
            v.set_max_width_chars(52)
            box.pack_start(v,False,False,0)
            return v
        try:
            available=addresses()
            connected=bool(self.config.get("digest"))
            label("Центр задач ИИ · Android")
            if connected:
                label("Телефон привязан. Доступ включён через "+", ".join(k for k,v in self.config["hosts"].items()
                      if any(s.server_address[0]==v for s in self.servers))+"." if self.servers else "Телефон привязан, сеть недоступна.")
                dialog.add_button("Отключить и отвязать",2)
            label("Выберите доверенную сеть. Телефон увидит доски и переписку и сможет подтверждать задания OpenCode. Оставьте Центр задач на Ubuntu открытым.")
            boxes={}
            for name in ("Tailscale","Домашний Wi-Fi"):
                check=Gtk.CheckButton(label=name+("" if name in available else " · нет подключения"))
                check.set_sensitive(name in available)
                check.set_active(name in available and (name=="Tailscale" or "Tailscale" not in available))
                box.pack_start(check,False,False,0)
                boxes[name]=check
            if "Tailscale" not in available:label("Для работы вне дома подключите Ubuntu и телефон к одной сети Tailscale и откройте это окно снова.")
            dialog.add_button("Закрыть",0)
            show=dialog.add_button("Заменить привязку…" if connected else "Показать QR-код",1)
            show.set_sensitive(bool(available))
            dialog.show_all()
            choice=dialog.run()
            if choice==2:self.revoke()
            if choice!=1:return
            hosts={k:available[k] for k,v in boxes.items() if v.get_active()}
            if not hosts:raise ValueError("Выберите сеть.")
            if connected and not self.d.confirm("Отключить прежний телефон и создать новый код?"):return
            side,pixels=qr_pixels(self.invite(hosts))
            pixbuf=GdkPixbuf.Pixbuf.new_from_bytes(self.glib.Bytes.new(pixels),GdkPixbuf.Colorspace.RGB,False,8,side,side,side*3)
            for item in box.get_children():item.hide()
            show.hide()
            if connected:dialog.get_widget_for_response(2).hide()
            label("Откройте «Центр задач ИИ» на Android и отсканируйте код. Срок действия — 3 минуты. Никому его не пересылайте.").show()
            image=Gtk.Image.new_from_pixbuf(pixbuf)
            box.pack_start(image,False,False,0)
            image.show()
            def expire():
                self.pair=None
                dialog.response(0)
                return True
            timer=self.glib.timeout_add_seconds(180,expire)
            dialog.run()
            self.glib.source_remove(timer)
        except Exception:
            self.d.send("notice",text="Не удалось включить доступ. Проверьте сеть и доступность порта 47861.")
        finally:
            if not self.config.get("digest"):self.stop()
            dialog.destroy()
            self.dialog=None
