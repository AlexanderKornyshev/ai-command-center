"""Commit-bound GitHub data for the Ubuntu card. No checkout or execution.
The only write is create_pull: an explicit, user-pressed request to open a PR for a reviewed branch."""
import base64
import io
import json
import os
import re
import selectors
import struct
import subprocess
import time
import zipfile
from urllib.parse import quote

from local import environment

SHA=re.compile(r"[0-9a-f]{40}")
REPO=re.compile(r"[A-Za-z0-9_-]+/[A-Za-z0-9_-][A-Za-z0-9_.-]*")
MIB=1024**2


class Unavailable(ValueError):
    pass


# Plain-language verdicts. The raw code stays visible next to them for reference.
VERDICT_TEXT={"ACCEPT":"Принято проверяющим","REPAIR":"Нужна доработка","BLOCK":"Отклонено проверяющим"}


def download(repo, path, limit=4*MIB):
    if not REPO.fullmatch(repo):
        raise ValueError("Неверный репозиторий.")
    args=["gh","api","--hostname","github.com","--method","GET","repos/"+repo+"/"+path]
    env=dict(environment(),GH_PROMPT_DISABLED="1",GH_NO_UPDATE_NOTIFIER="1")
    try:
        with subprocess.Popen(args,stdin=subprocess.DEVNULL,stderr=subprocess.DEVNULL,
                              stdout=subprocess.PIPE,env=env) as proc, selectors.DefaultSelector() as sel:
            try:
                sel.register(proc.stdout,selectors.EVENT_READ)
                end=time.monotonic()+15
                data=bytearray()
                while sel.select(max(0,end-time.monotonic())):
                    chunk=os.read(proc.stdout.fileno(),65536)
                    if not chunk:
                        if proc.wait(timeout=max(0,end-time.monotonic()))==0:
                            return bytes(data)
                        break
                    data.extend(chunk)
                    if len(data)>limit or time.monotonic()>end:
                        break
            finally:
                if proc.poll() is None:
                    proc.kill()
    except (OSError,subprocess.TimeoutExpired):
        pass
    raise Unavailable("Не удалось прочитать данные GitHub. Проверьте доступ и размер ответа.")


def api(repo,path):
    try:
        return json.loads(download(repo,path))
    except (json.JSONDecodeError,UnicodeError):
        raise Unavailable("Не удалось разобрать ответ GitHub.") from None


def head(repo,branch):
    rows=api(repo,"commits?per_page=1&sha="+quote(branch,safe=""))
    if not rows or not SHA.fullmatch(rows[0].get("sha","")):
        raise Unavailable("Не удалось подтвердить версию ветки.")
    return rows[0]["sha"]


# Only tracked text blobs. No dotfiles, symlinks, submodules or untracked contents.
TEXT=re.compile(r"(?:.+\.(?:py|go|js|mjs|cjs|jsx|tsx?|swift|kt|java|css|scss|html?|vue|svelte|rb|rs|c|cpp|h|hpp|sql|md|mdx|txt|json|ya?ml|toml|xml|sh)|readme|makefile|dockerfile)",re.I)
PRIVATE=re.compile(r"secret|private[-_]?key|credential|passw(?:or)?d|auth(?:entication)?[./_-]|(?:^|[/._-])(?:tokens?|keys?|cookies?|sessions?|oauth|secrets?|keystore|vault|env|id_rsa)(?:[/._-]|$)",re.I)
SENSITIVE=re.compile(r"(?i)bearer\s+\S+|(?:gh[pousr]_|github_pat_|sk-|AKIA|xox[baprs]-|AIza)[a-z0-9_-]{12,}|(?:password|passwd|secret|token|api[_-]?key|authorization|cookie|client[_-]?secret)\W{0,6}[:=]|://[^\s/]+:[^\s/]+@|-----BEGIN [\w ]*PRIVATE KEY")
CONTROL=re.compile(r"[\x00-\x08\x0b-\x1f\x7f\u202a-\u202e\u2066-\u2069]")


def safe_path(path):
    if not isinstance(path,str) or len(path)>512 or not re.fullmatch(r"[\w./ @()\[\]+-]+",path):
        return False
    return (not any(not s or s.startswith(".") or s in ("node_modules","vendor") for s in path.split("/"))
            and not PRIVATE.search(path) and bool(TEXT.fullmatch(path.split("/")[-1])))


def safe_text(text):
    return not (SENSITIVE.search(text) or CONTROL.search(text.replace("\r\n","\n")))


def files(repo,sha):
    if not SHA.fullmatch(sha):
        raise ValueError("Нет подтверждённой версии.")
    tree=api(repo,"git/trees/"+sha+"?recursive=1")
    entries={}
    for f in tree["tree"]:
        path=f["path"]
        if (f["type"]=="blob" and f["mode"] in ("100644","100755") and safe_path(path)
                and 0<f.get("size",0)<=256*1024 and SHA.fullmatch(f["sha"])):
            entries[path]=f["sha"]
    return entries,tree.get("truncated",False)


def blob(repo,oid):
    if not SHA.fullmatch(oid):
        raise ValueError("Неверный идентификатор файла.")
    data=api(repo,"git/blobs/"+oid)
    if data["sha"]!=oid or data["encoding"]!="base64":
        raise ValueError("Версия файла не совпала.")
    try:
        raw=base64.b64decode(data["content"])
        text=raw.decode("utf-8").replace("\r\n","\n")
    except (UnicodeError,ValueError):
        raise ValueError("Выберите текстовый файл в UTF-8.") from None
    if len(raw)>256*1024 or not safe_text(text) or not text.strip():
        raise ValueError("Файл пуст, слишком велик или содержит потенциально закрытые данные.")
    return text


def label(s):
    if not isinstance(s,str) or not safe_text(s) or "\n" in s:
        return "Скрыто"
    return re.sub(r"(?i)https?://\S+|[\w+./=-]{40,}","[скрыто]",s)[:160]


def annotations(repo,run_id):
    if type(run_id)!=int:return []
    try:
        rows=api(repo,f"check-runs/{run_id}/annotations?per_page=5")
        return [f'{r["path"]}:{int(r["start_line"])} · '+label(r["message"].split("\n")[0])
                for r in rows if r.get("annotation_level")=="failure" and safe_path(r.get("path"))][:3]
    except (Unavailable,KeyError,ValueError,TypeError,AttributeError):
        return []


def checks(repo,sha):
    incomplete=False
    rows=[]
    for path in ("check-runs?per_page=100","status?per_page=100"):
        try:
            data=api(repo,"commits/"+sha+"/"+path)
            runs=data["check_runs" if path.startswith("check") else "statuses"]
            incomplete|=data["total_count"]>len(runs)
            for run in runs:
                if "context" in run:
                    name,state=run["context"],run["state"]
                else:
                    if run["head_sha"]!=sha:
                        incomplete=True
                        continue
                    name,state=run["name"],run.get("conclusion") or "pending"
                item=dict(name=label(name),state=state)
                if state=="failure" and "context" not in run and not any(r.get("notes") is not None for r in rows):
                    item["notes"]=annotations(repo,run.get("id"))
                rows.append(item)
        except (Unavailable,KeyError,TypeError):
            incomplete=True
    failed=[r["name"] for r in rows if r["state"] in ("failure","error","timed_out","startup_failure","action_required","cancelled","stale")]
    states={r["state"] for r in rows}
    if failed:state="failure"
    elif incomplete or not rows:state="unknown"
    elif "pending" in states:state="pending"
    elif "success" in states and states<={"success","neutral","skipped"}:
        state="success" if states=={"success"} else "partial"
    else:state="unknown"
    return dict(state=state,items=rows,failed=failed,incomplete=incomplete)


def review(proof):
    repo,sha=proof["repo"],proof["commit"]
    if not SHA.fullmatch(sha):
        raise ValueError("Неверный коммит.")
    data=api(repo,"commits/"+sha+"?per_page=100")
    if data.get("sha")!=sha or data["commit"]["tree"]["sha"]!=proof["tree"]:
        raise ValueError("Дерево коммита не совпадает с проверенным. Просмотр остановлен.")
    patches=[]
    remaining=180000
    for f in data["files"]:
        path=f["filename"]
        text=f.get("patch","")
        safe=(safe_path(path) and safe_path(f.get("previous_filename",path)) and safe_text(text))
        size=len(text.encode())
        if not safe or size>remaining:
            text=""
        remaining-=len(text.encode())
        patches.append(dict(path=path if safe_path(path) else "Служебный файл",
                            status=f["status"],added=f["additions"],deleted=f["deletions"],patch=text))
    pr=None
    current=None
    try:
        prs=api(repo,"pulls?state=all&head="+quote(repo.split("/")[0]+":"+proof["branch"],safe=""))
        match=next((r for r in prs if r["head"]["ref"]==proof["branch"]
                    and (r["head"].get("repo") or {}).get("full_name")==repo),None)
        if match:
            pr=dict(number=int(match["number"]),state="merged" if match.get("merged_at") else match["state"])
            current=match["head"]["sha"]
        else:
            current=head(repo,proof["branch"])
    except (Unavailable,KeyError,TypeError):
        pass
    return dict(files=patches,truncated=len(patches)>=100,pr=pr,head=current,
                ci=checks(repo,sha),sha=sha,repo=repo)


def pull_body(proof):
    return ("Задание OpenCode "+proof["id"]+" · проект "+proof["project"]+"\n"
            "Проверка: "+VERDICT_TEXT.get(proof["verdict"],proof["verdict"])+" ("+proof["verdict"]+")\n"
            "Проверенный коммит: "+proof["commit"]+"\n\nPR создан из Центра задач ИИ. Перед слиянием проверьте CI.")


def create_pull(proof,base,title):
    """Open a PR for the reviewed branch, or return the existing one. Never merges."""
    if proof.get("verdict") not in ("ACCEPT","REPAIR"):
        raise ValueError("Проверяющий не разрешил публикацию PR.")
    repo,branch=proof["repo"],proof["branch"]
    if not REPO.fullmatch(repo) or not re.fullmatch(r"codex-ops/job-[0-9a-f]{64}",branch):
        raise ValueError("Неверный репозиторий или ветка.")
    if not isinstance(base,str) or not re.fullmatch(r"[\w./-]{1,200}",base) or base.startswith("-"):
        raise ValueError("Неверная основная ветка.")
    prs=api(repo,"pulls?state=all&head="+quote(repo.split("/")[0]+":"+branch,safe=""))
    match=next((r for r in prs if r["head"]["ref"]==branch),None)
    if match:
        return dict(number=int(match["number"]),state="merged" if match.get("merged_at") else match["state"],existed=True)
    sha=proof["commit"]
    if not SHA.fullmatch(sha) or not SHA.fullmatch(proof["tree"]):
        raise ValueError("Нет проверенной версии.")
    data=api(repo,"git/commits/"+sha)
    if data.get("sha")!=sha or data.get("tree",{}).get("sha")!=proof["tree"]:
        raise ValueError("Дерево коммита не совпадает с проверенным.")
    if head(repo,branch)!=sha:
        raise ValueError("Ветка изменилась после проверки. Откройте изменения заново.")
    title=" ".join(str(title or "").split())[:120] or "Правки OpenCode "+proof["id"][:8]
    args=["gh","api","--hostname","github.com","--method","POST","repos/"+repo+"/pulls",
          "-f","head="+branch,"-f","base="+base,"-f","title="+title,"-f","body="+pull_body(proof)]
    env=dict(environment(),GH_PROMPT_DISABLED="1",GH_NO_UPDATE_NOTIFIER="1")
    try:
        out=subprocess.run(args,stdin=subprocess.DEVNULL,capture_output=True,timeout=30,env=env)
        data=json.loads(out.stdout or b"{}")
    except (OSError,subprocess.TimeoutExpired,json.JSONDecodeError):
        data={}
    if not isinstance(data.get("number"),int):
        raise Unavailable("GitHub не создал PR. Проверьте права gh на запись в репозиторий.")
    return dict(number=data["number"],state="open",existed=False)


def screenshot_artifacts(repo,sha):
    if not SHA.fullmatch(sha):
        raise ValueError("Неверный коммит.")
    rows=api(repo,"actions/artifacts?per_page=100&head_sha="+sha)
    found=[]
    for item in rows["artifacts"]:
        run=item.get("workflow_run") or {}
        if (run.get("head_sha")==sha and run.get("repository_id")
                and run["repository_id"]==run.get("head_repository_id")
                and not item["expired"] and 0<item["size_in_bytes"]<=8*MIB
                and type(item["id"]) is int):
            found.append(dict(id=item["id"],name=label(item["name"]),run=run["id"]))
    return found


def screenshots(repo,sha,artifact):
    if not any(a["id"]==artifact for a in screenshot_artifacts(repo,sha)):
        raise ValueError("Нет доступного артефакта для этого коммита.")
    archive=download(repo,"actions/artifacts/"+str(artifact)+"/zip",8*MIB)
    try:
        with zipfile.ZipFile(io.BytesIO(archive)) as z:
            images=[]
            budget=6*MIB
            for f in z.infolist():
                if len(images)>=8:break
                if (not f.filename.lower().endswith(".png") or not 33<=f.file_size<=budget
                        or f.compress_type not in (zipfile.ZIP_STORED,zipfile.ZIP_DEFLATED)
                        or f.flag_bits&1):continue
                with z.open(f) as stream:
                    raw=stream.read(f.file_size+1)
                if (len(raw)!=f.file_size or not raw.startswith(b"\x89PNG\r\n\x1a\n\x00\x00\x00\rIHDR")
                        or b"acTL" in raw or not raw.endswith(b"IEND\xaeB\x60\x82")):continue
                width,height=struct.unpack(">II",raw[16:24])
                if not (0<width<=4096 and 0<height<=6000 and width*height<=10000000):continue
                images.append(dict(name=label(f.filename),width=width,height=height,
                                   src="data:image/png;base64,"+base64.b64encode(raw).decode()))
                budget-=len(raw)
            return images
    except (zipfile.BadZipFile,RuntimeError,EOFError):
        raise ValueError("Архив снимков повреждён.") from None
