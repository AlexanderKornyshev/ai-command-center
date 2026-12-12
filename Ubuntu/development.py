"""Read-only lookups and local card edits for development. Execution stays in Job Manager."""
import os
import re
import json
from pathlib import Path
import threading
import uuid

import github_review as gh
import opencode_jobs as oc


def target(settings,c):
    return c.get("ocProject") or settings["projects"].get(c["project"],"")


def receipt(c,jid):
    for turn in [*c.get("turns",[]),c]:
        for e in turn.get("events",[]):
            p=e.get("ocProof") or {}
            if (p.get("id")==jid and re.fullmatch("[a-f0-9]{32}",jid)
                    and p.get("state")=="completed" and p.get("commit")
                    and p.get("branch")==oc.branch(p["key"])
                    and oc.destination(p["project"])["repo"]==p["repo"]):
                return p
    raise ValueError("У карточки нет квитанции для этой версии.")


def predecessor(project,jid):
    if not re.fullmatch("[0-9a-f]{32}",jid):
        raise ValueError("Нет подтверждения предыдущего шага.")
    j=oc.api("?id="+jid)
    proof=oc.write_proof(j)
    if (j.get("job_id")!=jid or j.get("state")!="completed" or not proof or proof["verdict"]!="ACCEPT"
            or j.get("parameters",{}).get("codex_project")!=project
            or not j.get("idempotency_key","").startswith("acc-write-")):
        raise ValueError("Продолжение правок доступно только после ACCEPT в том же проекте.")
    return proof


def scope(project,after):
    dest=oc.destination(project)
    sha=predecessor(project,after)["commit"] if after else gh.head(dest["repo"],dest["base"])
    return dict(project=project,repo=dest["repo"],base=dest["base"],sha=sha,after=after)


def binding(c,project,write,after=""):
    plan=c.get("workPlan") or {}
    contexts=[f["source"] for f in c.get("materials",[]) if f.get("pending") and f.get("source")]
    if plan.get("scope"):contexts.append(plan["scope"])
    if any(v["project"]!=project for v in contexts):
        raise ValueError("План или файлы относятся к другому проекту. Проверьте вкладку «Задание» и вложения.")
    if not write:return None
    if c.get("originJob") and (after!=c["originJob"] or project!=c["originProject"]):
        raise ValueError("Для продолжения выберите исходный проект и шаг после ACCEPT в режиме OpenCode.")
    if plan.get("text") and not plan.get("scope"):
        raise ValueError("В «Задании» есть черновик плана. Согласуйте его или уберите перед правками.")
    if any(v["after"]!=after or v!=contexts[0] for v in contexts):
        raise ValueError("Версии плана и файлов должны совпадать с выбранной основой правок.")
    return contexts[0] if contexts else None


def plan_text(c):
    plan=c.get("workPlan",{})
    s=plan.get("scope")
    if not s:return ""
    return f'Согласованный план · {s["repo"]} · {s["sha"]}\n{plan["text"]}\n\n'


def excerpt(source,path,text,first,last):
    lines=text.splitlines(keepends=True)
    if type(first)!=int or type(last)!=int or not 1<=first<=last<=len(lines):
        raise ValueError("Выберите существующие строки файла.")
    chosen="".join(lines[first-1:last])
    if not chosen.strip() or len(chosen.encode())>100000:
        raise ValueError("Выберите непустой фрагмент до 100 КБ.")
    name=f'{source["repo"]} · {path} · строки {first}–{last} · {source["sha"]}'
    return dict(id=uuid.uuid4().hex,name=name,source=source,text=chosen,
                hint="Снимок исходника. Передаётся только выбранный фрагмент.",partial=False,pending=True)


def checkpoint(p):
    # The controller owns eligibility and the one-successor rule.
    if p.get("verdict")!="ACCEPT":return False
    try:
        proof=predecessor(p["project"],p["id"])
        if any(proof[k]!=p[k] for k in ("commit","tree","reviewer")):return False
        return any(s["id"]==p["id"] and s["project"]==p["project"]
                   for s in oc.card_request({"action":"models"})["steps"])
    except (OSError,ValueError,KeyError):
        return False


def continuation(p,board,write,date):
    label="Продолжение" if write else "Анализ"
    short=p["commit"][:10]
    text=(f'Продолжи работу от принятого коммита {p["commit"]}. ' if write else
          f'Только чтение. Изучи текущую версию проекта. Исторический коммит {p["commit"]} '
          f'получил {p["verdict"]}. Укажи, если он недоступен. ')
    return dict(title=f'{label} · {p["project"]} · {short}',project=board,area="Разработка",
                date=date,mode="opencode",text="",draft=text,stage="inbox",status="Черновик",
                events=[],roles=["project-scout","code-builder"],ocProject=p["project"],
                ocWrite=write,ocAfter=p["id"] if write else "",originCommit=p["commit"],
                originJob=p["id"] if write else "",originProject=p["project"])


def load(c,project,m,cache):
    op=m["op"]
    if op in ("review","artifacts","images","continue","pull"):
        p=receipt(c,m["job"])
        if op=="review":return gh.review(p)
        if op=="pull":return dict(pr=gh.create_pull(p,oc.destination(p["project"])["base"],c.get("title","")),repo=p["repo"])
        if op=="continue":return dict(proof=p,write=checkpoint(p))
        if op=="artifacts":return dict(items=gh.screenshot_artifacts(p["repo"],p["commit"]))
        return dict(images=gh.screenshots(p["repo"],p["commit"],m["artifact"]))
    if op=="file":
        path=m["path"]
        if not cache or cache["token"]!=m["token"] or path not in cache["files"]:
            raise ValueError("Откройте список файлов заново.")
        s=cache["scope"]
        return dict(scope=s,path=path,text=gh.blob(s["repo"],cache["files"][path]))
    if op not in ("scope","files"):raise ValueError("Действие недоступно.")
    s=scope(project,c.get("ocAfter") or "")
    if op=="scope":return dict(scope=s)
    entries,partial=gh.files(s["repo"],s["sha"])
    return dict(scope=s,files=entries,partial=partial)


def save(d,k,m,cache):
    c=d.cards[k]
    if c.get("archive") or k in d.protected():
        raise ValueError("Завершите активное задание или верните карточку из архива.")
    op=m["op"]
    if op=="plan" and not m.get("token"):
        text=m["text"].strip()
        if len(text.encode())>4500:raise ValueError("Сократите план до 4 500 байт.")
        if text:c["workPlan"]=dict(text=text)
        else:c.pop("workPlan",None)
    else:
        if not cache or cache["token"]!=m.get("token"):
            raise ValueError("Карточка изменилась. Откройте предпросмотр заново.")
        if op=="plan" and cache["op"]=="scope":
            text=m["text"].strip()
            if not text or len(text.encode())>4500:raise ValueError("Нужен план до 4 500 байт.")
            c["workPlan"]=dict(text=text,scope=cache["scope"])
        elif op=="excerpt" and cache["op"]=="file":
            f=excerpt(cache["scope"],cache["path"],cache["text"],m["first"],m["last"])
            c.setdefault("materials",[]).append(f)
        elif op=="fork" and cache["op"]=="continue":
            from datetime import datetime
            p=cache["proof"]
            board=next((pid for pid,name in d.settings["projects"].items() if name==p["project"]),None)
            if not board:raise ValueError("Сначала верните доску проекта.")
            k="card-"+uuid.uuid4().hex
            d.cards[k]=continuation(p,board,cache["write"],datetime.now().isoformat(" ",timespec="seconds"))
        else:raise ValueError("Откройте предпросмотр заново.")
    d.dev_cache=None
    d.update(k,op=="fork")


def dispatch(d,k,m,glib):
    c=d.cards[k]
    op=m["op"]
    project=target(d.settings,c)
    stamp=(k,project,oc.stamp(c))
    cache=getattr(d,"dev_cache",None)
    if cache and cache["stamp"]!=stamp:cache=None
    if op in ("plan","excerpt","fork"):
        save(d,k,m,cache)
        d.send("development",key=k,request=m["request"],saved=True)
        return
    if getattr(d,"dev_loading",False):
        raise ValueError("Дождитесь предыдущего ответа GitHub.")
    d.dev_loading=True
    snapshot=dict(c,events=list(c["events"]),turns=list(c.get("turns",[])))

    def done(data,error):
        d.dev_loading=False
        current=d.cards.get(k)
        if not current or (k,target(d.settings,current),oc.stamp(current))!=stamp:
            error="Карточка изменилась. Откройте данные заново."
        if error:
            d.send("development",key=k,request=m["request"],error=error)
            return
        if op in ("scope","files","file","continue"):
            token=uuid.uuid4().hex
            d.dev_cache=dict(data,op=op,stamp=stamp,token=token)
            data["token"]=token
            if op=="files":data["files"]=sorted(data["files"],key=str.casefold)
            if op=="continue":
                p=data.pop("proof")
                data.update(commit=p["commit"],project=p["project"])
        d.send("development",key=k,request=m["request"],data=data)

    def worker():
        try:data=load(snapshot,project,m,cache)
        except Exception as e:
            msg=str(e) if type(e) in (ValueError,gh.Unavailable) else "Данные недоступны. Проверьте подключение к GitHub."
            glib.idle_add(done,None,msg)
        else:glib.idle_add(done,data,None)
    threading.Thread(target=worker,daemon=True).start()


def revisions(c,project=None):
    seen=set()
    result=[]
    for t in reversed([*c.get("turns",[]),c]):
        for event in reversed(t.get("events",[])):
            p=event.get("ocProof") or {}
            if (not p.get("id") or p["id"] in seen or p.get("state")!="completed"
                    or (project and p.get("project")!=project)
                    or not all(p.get(k) for k in ("project","commit","tree","verdict"))):
                continue
            seen.add(p["id"])
            result.append(dict(job=p["id"],project=p["project"],commit=p["commit"],
                               tree=p["tree"],verdict=p["verdict"]))
            if len(result)==40:return result
    return result


def remote(m,card=None):
    """Reads via owner SSH or a paired phone. Only the owner desktop can request a PR."""
    op=m["op"]
    project=m["project"]
    if not isinstance(project,str) or project not in oc.projects():
        raise ValueError("Выберите проект Ubuntu.")
    if op=="history" and card is None:
        from sources import pid
        uid=m["card"]
        if not re.fullmatch("[a-f0-9]{32}",uid):raise ValueError("Неверная карточка.")
        # Same data folder as board.HOME, without importing GTK over SSH.
        desk=Path(os.environ.get("XDG_DATA_HOME",Path.home()/".local/share"))/"acc-ru"/"desk"
        file=desk/("card-"+uid+".json")
        if file.is_symlink() or not file.is_file():return dict(revisions=[])
        try:
            removed=json.loads((desk/"settings.json").read_text()).get("removed",[])
            c=json.loads(file.read_text())
        except (OSError,ValueError,AttributeError):
            raise ValueError("Не удалось прочитать карточку на Ubuntu.") from None
        if not isinstance(c,dict) or not isinstance(c.get("project"),str) or not isinstance(removed,list):
            raise ValueError("Не удалось прочитать карточку на Ubuntu.")
        if "c"+uid in removed or "p"+pid(c["project"]) in removed:return dict(revisions=[])
        return dict(revisions=revisions(c,project))
    if op=="pull" and card is not None:
        raise ValueError("Создать PR можно только в клиенте на компьютере.")
    if op in ("review","continue","images","artifacts","pull"):
        jid=m["job"]
        if not isinstance(jid,str) or not re.fullmatch("[a-f0-9]{32}",jid):
            raise ValueError("Неверное задание.")
        if card is None:
            j=oc.api("?id="+jid)
            proof=oc.write_proof(j)
            if (not proof or j.get("state")!="completed" or j.get("job_id")!=jid or
                    j["parameters"].get("codex_project")!=project or not j["idempotency_key"].startswith("acc-write-")):
                raise ValueError("У задания нет подтверждённого коммита.")
            p=dict(proof,id=jid,state="completed",key=j["idempotency_key"],project=project,
                   repo=oc.destination(project)["repo"],branch=oc.branch(j["idempotency_key"]))
            card=dict(events=[dict(ocProof=p)],title=str(m.get("title",""))[:120])
        p=receipt(card,jid)
        if p["project"]!=project or (p["commit"],p["tree"])!=(m["commit"],m["tree"]):
            raise ValueError("Проект или версия не совпадает с квитанцией.")
        if op=="continue":return dict(write=checkpoint(p),commit=p["commit"])
        return load(card,project,m,None)
    if op not in ("scope","files","file"):
        raise ValueError("Неизвестный запрос к проекту.")
    s=scope(project,m.get("after",""))
    if op=="scope":return dict(scope=s)
    entries,partial=gh.files(s["repo"],s["sha"])
    if op=="files":
        names=sorted(entries,key=str.casefold)
        q=m.get("query","").casefold()
        names=[name for name in names if q in name.casefold()]
        return dict(scope=s,files=names[:1000],partial=partial or len(names)>1000)
    if s!=m["scope"] or m["path"] not in entries:
        raise ValueError("Изменилась версия файла. Откройте список заново.")
    return dict(scope=s,path=m["path"],text=gh.blob(s["repo"],entries[m["path"]]))


def remote_binding(project,write,after,source,pinned=None):
    if source is None:return pinned
    if (not isinstance(source,dict) or source.get("project")!=project or
            not gh.SHA.fullmatch(source.get("sha","")) or
            (write and (source.get("after")!=after or (pinned and source!=pinned)))):
        raise ValueError("Сверьте версию плана и выбранных файлов.")
    return source if write else None
