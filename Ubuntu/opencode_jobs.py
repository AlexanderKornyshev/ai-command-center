"""Client for the local Computer Together Job Manager. No worker or queue."""
import http.client
import hashlib
import subprocess
import json
from pathlib import Path
import re
import threading
import time
import tomllib
import uuid

LABEL="OpenCode"
WRITE_MODEL="gpt-6.1-terra"  # Manager requires a local OpenCode SDK worker and bound review.
STATES={"waiting_confirmation":"Нужно подтверждение","waiting":"В очереди Job Manager",
        "assigned":"Назначено исполнителю","running":"В работе","retrying":"Ожидание Job Manager",
        "cancelling":"Запрошена отмена","completed":"Завершено","cancelled":"Отменено","failed":"Ошибка"}
END={"completed","failed","cancelled"}

READ_MODEL="gpt-6-luna"
SONNET="claude-sonnet-5-5"
LEGACY_PAIRS={WRITE_MODEL:SONNET,"gpt-6.2-sol":"claude-opus-5-5"}

def model_routes(summary):
    pairs=summary.get("opencode_models",LEGACY_PAIRS)
    if not isinstance(pairs,dict):raise ValueError("Не удалось прочитать модели контроллера.")
    return {READ_MODEL:SONNET,**{m:r for m,r in pairs.items()
            if re.fullmatch(r"gpt-[a-z0-9.-]{1,60}",m) and isinstance(r,str)
            and re.fullmatch(r"claude-[a-z0-9.-]{1,60}",r)}}

def model_catalog(summary):
    catalog=summary.get("opencode_catalog") or {}
    def ids(field,pattern):
        items=catalog.get(field) if isinstance(catalog,dict) else None
        return [v for v in items if isinstance(v,str) and re.fullmatch(pattern,v)] if isinstance(items,list) else []
    return dict(engineers=ids("engineers",r"[A-Za-z0-9][A-Za-z0-9._-]{0,127}"),
                reviewers=ids("reviewers",r"claude-[A-Za-z0-9._-]{1,121}"))

def reviewer(model,write,routes,selected="",catalog=None):
    if not isinstance(selected,str):raise ValueError("Неверная модель ревью.")
    if selected:
        if (not catalog or model not in catalog["engineers"] or selected not in catalog["reviewers"]
                or (write and model==READ_MODEL)):
            raise ValueError("Выбранная пара моделей недоступна на контроллере.")
        return selected
    if model not in routes or (write and model==READ_MODEL):
        raise ValueError("Выбранная модель недоступна для этого режима OpenCode. Обновите список моделей.")
    return routes[model]

def project_registry():
    """Use only registered GitHub worktrees. Local operations folders have no repo."""
    try:
        cfg=tomllib.loads((Path.home()/".config/dev-mcp/projects.toml").read_text())
    except (OSError,ValueError):return {}
    entries=cfg.get("projects")
    if not isinstance(entries,dict):return {}
    registered={}
    for name,item in entries.items():
        if not isinstance(item,dict) or not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9._-]{0,127}",name):continue
        repo,root,base=(item.get(field) for field in ("repo","path","default_branch"))
        if not isinstance(repo,str) or not re.fullmatch(r"[A-Za-z0-9_-]+/[A-Za-z0-9_-][A-Za-z0-9_.-]*",repo):continue
        if not isinstance(base,str) or not base.strip() or not isinstance(root,str) or not Path(root).is_absolute():continue
        try:
            if (Path(root)/".git").exists():registered[name]=item
        except (OSError,ValueError):continue
    return registered

def projects():
    return sorted(project_registry(),key=str.casefold)

class HTTPError(ValueError):
    def __init__(self,status):
        self.status=status
        super().__init__("Job Manager вернул HTTP "+str(status))

def api(path="",body=None):
    c=http.client.HTTPConnection("127.0.0.1",46831,timeout=8)
    try:
        c.request("GET" if body is None else "POST","/v1/jobs"+path,
                  body=None if body is None else json.dumps(body,ensure_ascii=False).encode(),
                  headers={"Content-Type":"application/json"})
        r=c.getresponse()
        if r.status not in (200,201,202):raise HTTPError(r.status)
        return json.loads(r.read(32_000_000))
    finally:c.close()

def local_node(d):
    nodes={v["node"] for v in d["capabilities"] if v["id"]=="development.acceptance.status"
           and v.get("permission")=="local_only" and v.get("platforms")==["linux"]}
    if len(nodes)!=1:raise ValueError("Не удалось однозначно определить локальную Ubuntu.")
    node=nodes.pop()
    if node not in d["node_resources"] or not any(
        v["id"]=="codex-ops" and v.get("node")==node and v.get("availability")=="available"
        and v.get("confirmation")=="explicit" and v.get("replay")=="durable_request_id_at_most_once"
        and v.get("simulated") is False for v in d["capabilities"]):
        raise ValueError("Маршрут Ubuntu с подтверждением недоступен.")
    return node

def destination(project):
    try:
        cfg=project_registry()[project]
        repo=cfg["repo"]
        root=str(Path(cfg["path"]).resolve(strict=True))
        allowed={prefix+repo+suffix for prefix in ("https://github.com/","git@github.com:","ssh://git@github.com/") for suffix in ("",".git")}
        for opts in ([],["--push"]):
            url=subprocess.check_output(["/usr/bin/git","-C",root,"remote","get-url",*opts,"--all","origin"],
                                        text=True,stderr=subprocess.DEVNULL,timeout=3).strip()
            if url not in allowed:raise ValueError()
        return dict(repo=repo,base=cfg["default_branch"],root=root)
    except (OSError,KeyError,ValueError,subprocess.SubprocessError):
        raise ValueError("Адрес GitHub для записи не подтверждён. Проверьте origin и регистрацию проекта.") from None

def branch(key):
    return "codex-ops/job-"+hashlib.sha256(key.encode()).hexdigest()

def writing(b):
    key=b["idempotency_key"]
    write=key.startswith("acc-write-")
    p=b["parameters"]
    after=b.get("opencode_after","")
    valid=(re.fullmatch("[a-f0-9]{32}",after) and key=="acc-write-after-"+after
           if after else re.fullmatch(r"acc-(read|write)-[a-f0-9]{32}",key))
    if (not valid or
        p.get("codex_read_only") is not (not write) or
        not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9._-]{0,127}" if p.get("opencode_reviewer") else r"gpt-[a-z0-9.-]{1,60}",p.get("codex_model") or "") or
        (write and p["codex_model"]==READ_MODEL) or
        p.get("codex_base_commit") or b["capability"]!="codex-ops" or b["target_selection"]!="explicit_nodes"):
        raise ValueError("Режим задания не подтверждён.")
    return write

LEGACY_BYTES=6000
MAX_TASK_BYTES=16000
# Worst case JSON escaping, plus the fixed project and approval envelope.
MAX_CARD_BYTES=6*MAX_TASK_BYTES+8192

# Visible in the preview only. Never rewrite a saved message or an approved job.
REPORT_GUIDE=("Ведущий, передай каждой роли и соблюдай сам: в начале отчёта кратко и простыми словами "
              "по-русски объясни, что выяснил или изменил, что проверил и что осталось. "
              "Сохрани обязательный формат вердикта, язык файлов и цитат.\n\n")

def report_notes(path,cards):
    """Local reader's notes for exact historical reports. These are never job data."""
    try:
        notes=json.loads(path.read_text(encoding="utf-8"))
    except (OSError,ValueError):
        return {}
    if not isinstance(notes,dict) or not notes:return {}
    out={}
    for c in cards:
        for turn in [*c.get("turns",[]),c]:
            proofs=[e["ocProof"] for e in turn.get("events",[]) if e.get("ocProof")]
            for p in [*proofs,*turn.get("ocFailures",[])]:
                texts=[r.get("report") for r in p.get("sessions",[]) if r.get("state")=="completed"]
                for text in [*texts,*p.get("reports",{}).values()]:
                    if not isinstance(text,str) or not text.strip():continue
                    text=text.strip()
                    note=notes.get(hashlib.sha256(text.encode()).hexdigest())
                    if isinstance(note,str) and 0<len(note)<=500:out[text]=note
    return out

def request_limits(summary):
    """Only controller-advertised limits apply. A legacy controller has no per-job cap."""
    size=summary.get("opencode_task_max_bytes")
    calls=summary.get("opencode_max_calls")
    return dict(taskBytes=min(MAX_TASK_BYTES,size) if type(size) is int and size>0 else LEGACY_BYTES,
                maxCalls=calls if type(calls) is int and 1<=calls<=48 else None)

def check_request(prompt,limits,max_calls=None):
    size=len(prompt.encode())
    if not 0<size<=limits["taskBytes"]:
        maximum=f'{limits["taskBytes"]:,}'.replace(","," ")
        raise ValueError(f"Задание с контекстом занимает {size} байт. Максимум {maximum}. Сократите текст или создайте новую карточку.")
    if max_calls is not None:
        cap=limits["maxCalls"]
        if cap is None:raise ValueError("Контроллер не поддерживает лимит вызовов. Обновите предпросмотр.")
        if type(max_calls) is not int or not 1<=max_calls<=cap:
            raise ValueError(f"Укажите целое число вызовов Anthropic от 1 до {cap} или оставьте поле пустым.")

def envelope(project,prompt,node,write=False,model="",routes=None,after="",selected="",catalog=None,*,limits=None,max_calls=None):
    if project not in projects():raise ValueError("Выберите зарегистрированный проект Ubuntu.")
    check_request(prompt,limits or request_limits({}),max_calls)
    model=model or (WRITE_MODEL if write else READ_MODEL)
    reviewer(model,write,model_routes({}) if routes is None else routes,selected,catalog)
    body=dict(idempotency_key=("acc-write-" if write else "acc-read-")+uuid.uuid4().hex,capability="codex-ops",
                parameters=dict(codex_project=project,codex_read_only=not write,codex_model=model,codex_task=prompt),
                target_selection="explicit_nodes",targets=[node],priority=1)
    if selected:body["parameters"]["opencode_reviewer"]=selected
    if max_calls is not None:body["parameters"]["opencode_max_calls"]=max_calls
    if after:
        if not write or not re.fullmatch("[a-f0-9]{32}",after):
            raise ValueError("Неверный номер предыдущего задания.")
        body.update(idempotency_key="acc-write-after-"+after,opencode_after=after)
    return body

def verify(j,b,known=None):
    if not isinstance(j,dict) or not isinstance(j.get("state"),str):
        raise ValueError("Job Manager не вернул состояние задания.")
    jid=j.get("job_id","")
    if not re.fullmatch("[a-f0-9]{32}",jid) or (known and known!=jid):
        raise ValueError("Номер задания не совпал.")
    if any(j.get(f)!=b[f] for f in ("capability","idempotency_key","targets","target_selection")):
        raise ValueError("Маршрут или ключ задания не совпал.")
    p=j.get("parameters",{})
    # The Manager omits false boolean values in JSON.
    if (p.get("codex_read_only",False) is not (not writing(b)) or p.get("codex_base_commit") or
        p.get("opencode_reviewer","") != b["parameters"].get("opencode_reviewer","") or
        p.get("opencode_max_calls") != b["parameters"].get("opencode_max_calls") or
        ("opencode_max_calls" in p and type(p["opencode_max_calls"]) is not int) or
        any(p.get(f)!=v for f,v in b["parameters"].items() if f!="codex_read_only")):
        raise ValueError("Параметры задания не совпали.")
    if b.get("opencode_after") and j["state"]=="waiting_confirmation" and p.get("confirmed") is True:
        j=dict(j,state="waiting")
    return j

# Display data only. A session or a role report cannot replace either proof below.
SESSION_ROLES=("chief-reviewer","project-scout","code-builder","independent-qa",
               "research-analyst","fact-checker","release-auditor")
SESSION_STATES=("running","completed","failed","interrupted","unknown")

JEV_RESULTS=("research-analyst","fact-checker","release-auditor","none","unavailable","missing_key")

def store_jev_key(key):
    # The GTK entry passes a key here directly. Do not print it, put it in argv,
    # persist it with a card, or return any secret-tool output to the web view.
    if not re.fullmatch(r"[!-~]{1,4096}",key):return False
    try:
        result=subprocess.run(["/usr/bin/secret-tool","store","--label=Computer Together · TypeSafe Jev",
                               "application","computer-together","provider","typesafe-jev"],
                               input=key.encode(),stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL,timeout=45)
        return result.returncode==0
    except (OSError,subprocess.SubprocessError):return False

def jev_opt_in(supported,requested):
    if type(requested) is not bool or (requested and supported is not True):
        raise ValueError("Jev недоступен. Обновите модели и проверьте задание ещё раз.")
    return requested

def jev_result(j,o):
    value=j.get("opencode_jev")
    return value if value in JEV_RESULTS else o.get("jev","")

def report_text(value):
    if not isinstance(value,str) or len(value)>4096:return ""
    try:
        if len(value.encode())<=4096:return value.strip()
    except UnicodeError:pass
    return ""

def sessions(j,previous):
    # Keep observations across reconnects. Repeated roles are distinct by session ID.
    rows={r["id"]:r for r in previous}
    current=j.get("opencode_sessions")
    if isinstance(current,list):
        for r in current[:48]:
            if not isinstance(r,dict):continue
            sid,role,model,state=(r.get(f) for f in ("id","role","model","state"))
            if (not isinstance(sid,str) or not re.fullmatch("[0-9a-f]{64}",sid) or
                role not in SESSION_ROLES or state not in SESSION_STATES or
                not isinstance(model,str) or not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9_.:/-]{0,127}",model)):
                continue
            old=rows.get(sid)
            if old and (role!=old["role"] or model!=old["model"]):continue
            if not old and len(rows)>=48:continue
            # A resumed session may withdraw its previous turn's report.
            rows[sid]=dict(id=sid,role=role,model=model,state=state)
            report=report_text(r.get("report")) if state=="completed" else ""
            if report:rows[sid]["report"]=report
    # A job ending gives no evidence about the outcome of a still-open session.
    if j.get("state","failed") in END:
        return [dict(r,state="unknown") if r["state"]=="running" else r for r in rows.values()]
    return list(rows.values())

def evidence(j):
    r=re.fullmatch(r"codex_subagents:v1;s=VERIFIED;p=opencode;sp=(\d+);n=(\d+);done=(\d+)",str(j.get("result") or ""))
    if r:
        spawn,n,done=map(int,r.groups())
        if 2<=n==done<=spawn and isinstance(j.get("codex_answer"),str) and j["codex_answer"].strip():
            return dict(children=n,completed=done,receipt=j["result"])
    return None

VERDICTS={"ACCEPT":"Проверяющий принял правки","REPAIR":"Нужна доработка","BLOCK":"Проверяющий отклонил правки"}

def write_proof(j):
    r=j.get("codex_review")
    if not isinstance(r,dict) or not isinstance(r.get("verdict"),str) or r["verdict"] not in VERDICTS:return None
    for field,n in (("commit_sha",40),("tree_sha",40),("child_thread_hash",64)):
        if not isinstance(r.get(field),str) or not re.fullmatch("[0-9a-f]{%d}"%n,r[field]):return None
    if r["commit_sha"]!=j.get("result"):return None
    return dict(commit=r["commit_sha"],tree=r["tree_sha"],reviewer=r["child_thread_hash"],verdict=r["verdict"])

CAUSES={"review_verdict_unavailable":"проверяющий не дал вердикт ACCEPT, REPAIR или BLOCK в нужном виде",
        "native_review_diff_unavailable":"проверяющему не передан diff правок",
        "quota_below_floor_or_unknown":"мало лимита или он неизвестен",
        "request_limit":"исчерпан предел вызовов модели",
        "manager_anthropic_call_limit_reached":"достигнут лимит вызовов Anthropic для задания. Проверьте уже выполненные шаги перед продолжением",
        "native_child_failed":"роль завершилась с ошибкой","native_child_interrupted":"роль прервана",
        "native_answer_unavailable":"нет итогового ответа ведущего","native_parent_failed":"ведущий завершился с ошибкой",
        "codex_commit_no_changes":"исполнитель не сохранил ни одного изменения. Уточните, какие файлы менять, и проверьте отчёт автора",
        "http_400":"провайдер отклонил запрос (HTTP 400). Не повторяйте его без изменений",
        "rate_limit":"исчерпан лимит провайдера. Дождитесь сброса"}

# What the owner should do next, shown with the plain-language verdict.
NEXT={"ACCEPT":"Обсуждение можно продолжить в этом чате. Перед переносом правок в основную версию проверьте файлы и тесты.",
      "REPAIR":"Что дальше: прочитайте отчёт проверяющего и поручите исправления. Ветку пока не сливайте.",
      "BLOCK":"Что дальше: прочитайте причину в отчёте проверяющего. Ветку не сливайте."}

def cause(j):
    if j.get("result")=="opencode_predecessor_not_accepted":
        return "Предыдущая правка не принята. Этот шаг не запускался."
    # Job Manager reports "error" and "diagnostic"; older builds used failure_code/error_code.
    code=str(j.get("failure_code") or j.get("error_code") or j.get("error") or
             (j.get("result") if j.get("result") in CAUSES else ""))
    diag=str(j.get("diagnostic") or "")
    found=re.search(r"cause=([a-z_]+)",diag) or re.match(r"([a-z_]+)",diag)
    key=found.group(1) if found else ""
    if "manager_anthropic_call_limit_reached" in diag:
        return CAUSES["manager_anthropic_call_limit_reached"]
    return (CAUSES.get(key) or CAUSES.get(code) or (diag or code or "причина не указана"))[:160]

def stamp(c):
    return json.dumps([c.get(f) for f in ("mode","area","project","title","ocProject","ocWrite","ocModel","ocReviewer","ocAfter","draft","materials","workPlan","archive","started")],sort_keys=True)

def transfer(o,action):
    b=o["body"]
    def checked_node():
        if o.get("binding"):
            from development import scope
            if scope(b["parameters"]["codex_project"],b.get("opencode_after",""))!=o["binding"]:
                raise ValueError("Основа правок изменилась. Обновите план и фрагменты проекта.")
        summary=api()
        check_request(b["parameters"]["codex_task"],request_limits(summary),b["parameters"].get("opencode_max_calls"))
        model=b["parameters"]["codex_model"]
        if b.get("opencode_after") and summary.get("opencode_chains") is not True:
            raise ValueError("Контроллер не поддерживает список заданий.")
        if o.get("jev_requested") and summary.get("opencode_specialists") is not True:
            raise ValueError("Контроллер больше не поддерживает Jev. Запуск остановлен.")
        expected=o.get("qa") or model_routes({}).get(model)
        if reviewer(model,writing(b),model_routes(summary),b["parameters"].get("opencode_reviewer",""),model_catalog(summary))!=expected:
            raise ValueError("Изменилась модель проверяющего. Подтверждение остановлено.")
        return local_node(summary)
    if writing(b) and action in ("prepare","create","confirm") and destination(b["parameters"]["codex_project"])!=o.get("dest"):
        raise ValueError("Изменился проект или адрес публикации. Отмените задание и проверьте его заново.")
    if action=="prepare":j=checked_node()
    elif action=="create":
        j=verify(api("",b),b)
    elif action=="observe" and o.get("id"):
        j=verify(api("?id="+o["id"]),b,o["id"])
    else:
        j=verify(api("?key="+b["idempotency_key"]),b,o.get("id"))
        if action=="confirm" and j["state"]=="waiting_confirmation":
            if b["targets"]!=[checked_node()] or b["parameters"]["codex_project"] not in projects():
                raise ValueError("Изменилась доступность узла или проекта.")
            extras={"jev_advice":True} if o.get("jev_requested") is True else {}
            if b.get("opencode_after"):extras["opencode_after"]=b["opencode_after"]
            j=verify(api("/confirm",dict(job_id=j["job_id"],**extras)),b,j["job_id"])
        if action=="cancel" and j["state"] not in END:
            api("/cancel",dict(job_id=j["job_id"]))
            j=verify(api("?key="+b["idempotency_key"]),b,j["job_id"])
    if (isinstance(j,dict) and j["state"] in END and
        not (action=="observe" and o.get("id"))):
        j=verify(api("?id="+j["job_id"]),b,j["job_id"])
    return j

class Jobs:
    def __init__(self,desk,glib):
        self.d=desk
        self.glib=glib
        self.preview=None
        self.specialists=False
        self.limits=request_limits({})
        self.models=model_routes({})
        self.catalog=model_catalog({})
        self.inflight=set()
        self.due={}
        glib.timeout_add_seconds(3,self.poll)

    def prepare(self,k,request,prompt):
        c=self.d.cards[k]
        b=envelope(c.get("ocProject") or self.d.settings["projects"].get(c["project"]),prompt,"",
                   c.get("ocWrite") is True,c.get("ocModel",""),self.models,c.get("ocAfter",""),c.get("ocReviewer",""),self.catalog,limits=self.limits)
        dest=destination(b["parameters"]["codex_project"]) if writing(b) else None
        self.due.pop(k,None)
        qa=b["parameters"].get("opencode_reviewer") or self.models[b["parameters"]["codex_model"]]
        self.preview=(k,stamp(c),request,b,dest,qa,self.specialists)
        self.d.send("ocPreview",limits=self.limits,key=k,token=b["idempotency_key"],p=b["parameters"],dest=dest,qa=qa,specialists=self.specialists,after=b.get("opencode_after",""),omitted=request.get("omitted",0),referred=request.get("referred",0))

    def accept(self,k,token,publish=None,jev=False,max_calls=None):
        c=self.d.cards[k]
        if not self.preview or k in self.d.busy or k in self.d.reading_files or c.get("oc"):return
        pk,expected,request,b,dest,qa,supported=self.preview
        self.preview=None
        self.begin(k,(pk,expected,request,b,dest,qa,supported),token,publish,jev,max_calls=max_calls)

    def begin(self,k,prepared,token,publish,jev,mobile=False,source=None,max_calls=None):
        pk,expected,request,b,dest,qa,supported=prepared
        c=self.d.cards[k]
        if pk!=k or stamp(c)!=expected or token!=b["idempotency_key"] or k in self.d.busy or c.get("oc"):
            raise ValueError("Карточка изменилась. Проверьте задание ещё раз.")
        if writing(b) and (not dest or publish!=dest["repo"]):
            raise ValueError("Разрешите публикацию отдельной ветки для этого задания.")
        check_request(b["parameters"]["codex_task"],self.limits,max_calls)
        if max_calls is not None:
            b=dict(b,parameters=dict(b["parameters"],opencode_max_calls=max_calls))
        requested=jev_opt_in(supported and self.specialists,jev)
        from development import binding,remote_binding
        pinned=binding(c,b["parameters"]["codex_project"],writing(b),b.get("opencode_after",""))
        pinned=remote_binding(b["parameters"]["codex_project"],writing(b),b.get("opencode_after",""),source,pinned)
        if mobile:
            c.update(mode="opencode",ocProject=b["parameters"]["codex_project"],ocModel=b["parameters"]["codex_model"],
                     ocReviewer=b["parameters"].get("opencode_reviewer",""),ocWrite=writing(b),ocAfter=b.get("opencode_after",""),draft=request["raw"])
        self.due.pop(k,None)
        c["oc"]=dict(jev_requested=requested,body=b,dest=dest,qa=qa,request=request,binding=pinned,state="preparing",since=time.time())
        c.update(status="OpenCode · проверка Ubuntu",stage="ready")
        self.d.update(k)
        self.act(k,"prepare")

    def act(self,k,action):
        c=self.d.cards[k]
        o=c.get("oc")
        if not o or k in self.inflight:return
        self.inflight.add(k)
        def work():
            j=None
            error=None
            try:
                j=transfer(o,action)
            except Exception as e:error=e
            self.glib.idle_add(self.done,k,action,j,error)
        threading.Thread(target=work,daemon=True).start()

    def done(self,k,action,j,error):
        self.inflight.discard(k)
        c=self.d.cards[k]
        o=c["oc"]
        if error:
            msg=str(error)[:180] if isinstance(error,ValueError) else "Нет связи с локальным Job Manager."
            if action=="prepare" or (action=="create" and isinstance(error,HTTPError) and error.status in (400,403,422)):
                self.finish(k,{},msg);return
            o["error"]=msg
            o["missing"]=isinstance(error,HTTPError) and error.status==404 and not o.get("id") and action=="observe"
            self.due[k]=time.time()+30
            self.d.update(k)
            return
        if action=="prepare":
            o["body"]["targets"]=[j]
            o["state"]="creating"
            self.d.update(k)  # durable key and exact target before the first POST
            self.act(k,"create")
            return
        state=j["state"]
        if state in END:
            self.finish(k,j)
            return
        observed=sessions(j,o.get("sessions",[]))
        jev=jev_result(j,o)
        if state!=o["state"] or o.get("error") or jev!=o.get("jev","") or observed!=o.get("sessions",[]) or not o.get("id"):
            o.update(state=state,id=j["job_id"],error="",missing=False,sessions=observed,jev=jev)
            c.update(status="OpenCode · "+STATES.get(state,state),stage="active" if state in ("assigned","running") else "ready")
            self.d.update(k)
        if action=="create" and state=="waiting_confirmation":
            self.act(k,"confirm")  # one-shot consent, never replayed by the observer

    def finish(self,k,j,error=""):
        c=self.d.cards[k]
        o=c.pop("oc")
        state=j.get("state","failed")
        write=writing(o["body"])
        proof=(write_proof(j) if write else evidence(j)) if state=="completed" else None
        meta=dict(id=j.get("job_id",o.get("id","")),project=o["body"]["parameters"]["codex_project"],
                  model=o["body"]["parameters"]["codex_model"],qa=o.get("qa"),
                  key=o["body"]["idempotency_key"],calls=j.get("anthropic_primary_calls"),state=state)
        meta.update(jev_requested=o.get("jev_requested",False),jev=jev_result(j,o))
        meta["sessions"]=sessions(j,o.get("sessions",[]))
        reports=j.get("codex_role_reports")
        if isinstance(reports,dict):
            # Legacy reports are keyed by role only. Never attach them to a guessed session.
            covered={r["role"] for r in meta["sessions"] if r.get("report")}
            meta["reports"]={role:text for role in SESSION_ROLES if role not in covered
                             and (text:=report_text(reports.get(role)))}
        if write:
            c["ocWrite"]=False
            c["ocAfter"]=""
            if proof:c.pop("originJob",None)
            meta.update(repo=o["dest"]["repo"],branch=branch(meta["key"]))
        if proof:
            meta.update(proof)
            self.d.record(c,**o["request"])
            c.update(status="OpenCode · результат подтверждён",elapsed=time.time()-o["since"])
            if write:
                verdict=VERDICTS[meta["verdict"]]
                c["status"]="OpenCode · "+verdict
                answer=(verdict+". Правки опубликованы в отдельной ветке. Слияние не выполнялось.\n"+NEXT[meta["verdict"]]+"\n"
                        "Посмотреть изменённые файлы на GitHub — https://github.com/"+meta["repo"]+"/commit/"+meta["commit"])
            else:answer=j["codex_answer"]
            c["events"].append(dict(engine="OpenCode",kind="Завершено",answer=answer,
                task=meta["id"],at=time.time(),ocProof=meta))
        else:
            reason=error or ("Нет подтверждения OpenCode или текста ответа" if state=="completed" else
                STATES.get(state,state)+" · "+cause(j).rstrip(".")+".")
            if write and state=="completed":reason="Нет подтверждённой проверки коммита."
            c["status"]="OpenCode · "+reason.strip()
            if write and o.get("state")!="preparing":
                c["status"]+=" Проверьте ветку перед повторным запуском (вкладка «История»)."
            c.setdefault("ocFailures",[]).append(dict(meta,reason=c["status"]))
        c["stage"]="review"
        self.d.update(k)

    def poll(self):
        for k,c in list(self.d.cards.items()):
            if not c.get("oc") or k in self.inflight or self.due.get(k,0)>time.time():continue
            if c["oc"]["state"]=="preparing":self.finish(k,{},"Прервано до создания задания.")
            else:self.act(k,"observe")
        return True

def card_request(q):
    """Native Mac card via existing owner SSH. No service, job storage or retries."""
    action=q["action"]
    if action=="development":
        from development import remote
        return remote(q)
    if action not in ("models","preview","start","confirm","observe","cancel"):
        raise ValueError("Неизвестное действие карточки.")
    summary=api()
    node=local_node(summary)
    routes=model_routes(summary)
    catalog=model_catalog(summary)
    specialists=summary.get("opencode_specialists") is True
    limits=request_limits(summary)
    chains=summary.get("opencode_chains") is True
    if action=="models":
        available=projects()
        entries=summary["jobs"] if chains else []
        used={j["idempotency_key"] for j in entries}
        steps=[]
        for j in reversed(entries):
            if (j.get("targets")==[node] and j["idempotency_key"].startswith("acc-write-") and
                "acc-write-after-"+j["job_id"] not in used and j["state"] not in ("failed","cancelled") and
                j.get("parameters",{}).get("codex_project") in available):
                steps.append(dict(id=j["job_id"],project=j["parameters"]["codex_project"],
                                  created=j["created_at"][:16].replace("T"," ")+" UTC"))
        return dict(limits=limits,projects=available,models=routes,catalog=catalog,specialists=specialists,chains=chains,steps=steps)
    def public(dest):
        return dict(repo=dest["repo"],base=dest["base"]) if dest else None
    if action=="preview":
        after=q.get("after") or ""
        if after and any(j.get("idempotency_key")=="acc-write-after-"+after for j in summary["jobs"]):
            raise ValueError("У этого шага уже есть продолжение.")
        if type(q["write"]) is not bool or (after and not chains):
            raise ValueError("Режим задания недоступен.")
        b=envelope(q["project"],q["task"],node,q["write"],q["model"],routes,after,q.get("reviewer",""),catalog,limits=limits)
        dest=destination(q["project"]) if writing(b) else None
        from development import remote_binding
        pinned=remote_binding(q["project"],q["write"],after,q.get("source"))
        return dict(limits=limits,body=b,dest=public(dest),qa=b["parameters"].get("opencode_reviewer") or routes[q["model"]],specialists=specialists,after=after,binding=pinned)
    preview=q["preview"]
    b=preview["body"]
    p=b["parameters"]
    write=writing(b)
    project=p["codex_project"]
    after=preview.get("after") or ""
    jid=q.get("id") or ""
    if jid and not re.fullmatch("[0-9a-f]{32}",jid):raise ValueError("Неверный номер задания.")
    if b["targets"]!=[node] or b.get("opencode_after","")!=after:
        raise ValueError("Изменился маршрут задания.")
    o=dict(body=b,qa=preview["qa"],id=jid,jev_requested=q.get("jev",False),dest=preview.get("dest"))
    if action in ("start","confirm"):
        # Rebuild the entire allowed request. Never forward arbitrary JSON to the controller.
        expected=envelope(project,p["codex_task"],node,write,p["codex_model"],routes,after,p.get("opencode_reviewer",""),catalog,limits=limits,max_calls=p.get("opencode_max_calls"))
        expected["idempotency_key"]=b["idempotency_key"]
        if b!=expected or (after and not chains) or o["qa"]!=(p.get("opencode_reviewer") or routes[p["codex_model"]]):
            raise ValueError("Изменились параметры задания.")
        jev_opt_in(specialists and preview["specialists"],o["jev_requested"])
        if write:
            dest=destination(project)
            if preview.get("binding") is not None:
                from development import scope
                if preview["binding"]!=scope(project,after):
                    raise ValueError("Изменился исходный коммит. Обновите план и файлы.")
                o["binding"]=preview["binding"]
            if public(dest)!=preview["dest"] or q.get("publish")!=dest["repo"]:
                raise ValueError("Нет согласия на публикацию в этом репозитории.")
            o["dest"]=dest
        if action=="start":
            if jid:raise ValueError("Задание уже зарегистрировано.")
            j=transfer(o,"create")
            o["id"]=j["job_id"]
            if j["state"]=="waiting_confirmation":j=transfer(o,"confirm")
        else:
            if not jid:raise ValueError("Сначала обновите состояние.")
            j=transfer(o,"confirm")
    else:
        if action=="cancel" and not jid:raise ValueError("Сначала обновите состояние.")
        try:j=transfer(o,action)
        except HTTPError as e:
            if action=="observe" and not jid and e.status==404:
                return dict(missing=True,error="Нет задания с таким ключом.")
            raise
    result=dict(id=j["job_id"],state=j["state"],sessions=sessions(j,[]),jev=jev_result(j,o))
    if j["state"]=="completed":
        proof=write_proof(j) if write else evidence(j)
        if proof:
            proof["calls"]=j.get("anthropic_primary_calls")
            proof["reports"]={k:t for k,v in j.get("codex_role_reports",{}).items() if k in SESSION_ROLES and (t:=report_text(v))}
            if write:
                repo=preview["dest"]["repo"]
                if not re.fullmatch(r"[A-Za-z0-9_-]+/[A-Za-z0-9_-][A-Za-z0-9_.-]*",repo):raise ValueError("Неверный адрес.")
                proof.update(repo=repo,branch=branch(b["idempotency_key"]))
                result["answer"]=VERDICTS[proof["verdict"]]+". Без слияния.\nhttps://github.com/"+repo+"/commit/"+proof["commit"]
            else:result["answer"]=j["codex_answer"]
            result["proof"]=proof
        else:result["reason"]="Нет подтверждённого результата OpenCode."
    elif j["state"] in END:result["reason"]=cause(j)
    return result

if __name__=="__main__":
    import sys
    if sys.argv[1:]!=["--card"]:sys.exit(2)
    # -I omits the script directory. Import only siblings of this installed entry point.
    sys.path.insert(0,str(Path(__file__).resolve().parent))
    sys.modules["opencode_jobs"]=sys.modules[__name__]
    try:
        request=sys.stdin.buffer.read(MAX_CARD_BYTES+1)
        if len(request)>MAX_CARD_BYTES:raise ValueError("Слишком большой запрос.")
        reply=card_request(json.loads(request))
    except HTTPError as e:reply=dict(error=str(e))
    except (ValueError,KeyError,TypeError,AttributeError):reply=dict(error="Проверьте проект, модель, предыдущий шаг и согласие на запуск.")
    except Exception:reply=dict(error="Ubuntu не подтвердила операцию. Обновите состояние задания.")
    print(json.dumps(reply,ensure_ascii=False))
