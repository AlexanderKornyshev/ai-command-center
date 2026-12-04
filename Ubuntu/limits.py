"""Local subscription reports, following UsageLimits.swift and ClaudeUsageLimits.swift."""
import asyncio
import datetime as dt
import json
import math
import re
import time
from pathlib import Path
from local import environment, CLAUDE

def window(label, used, reset, general=True):
    if type(used) not in (float,int) or not math.isfinite(used) or not 0 <= used <= 100:
        raise ValueError()
    return dict(label=label,remaining=100-used,reset=reset,general=general)

def codex(data):
    bucket=(data.get('rateLimitsByLimitId') or {}).get('codex') or data.get('rateLimits') or {}
    rows=[]
    for k in ['primary','secondary']:
        w=bucket.get(k)
        if not w:continue
        m=w.get('windowDurationMins')
        label={10080:'Неделя',300:'5 часов',1440:'Сутки',43200:'30 дней'}.get(m)
        if not label:label=f'{m} мин' if m else 'Лимит'
        rows.append(window(label,w['usedPercent'],w.get('resetsAt')))
    return rows

def reset_date(text):
    m=re.fullmatch(r'([a-z]+) (\d+)(?:,? (\d{4}))?(?: at |, )(\d+)(?::(\d+))?\s*([ap]m)(?: \((?:UTC|Etc/UTC)\))?',text,re.I)
    if not m:return None
    month,day,year,hour,minute,ampm=m.groups()
    month="jan feb mar apr may jun jul aug sep oct nov dec".split().index(month[:3].lower())+1
    hour=int(hour)%12+(12 if ampm.lower()=="pm" else 0)
    now=dt.datetime.now(dt.timezone.utc)
    dates=[]
    for y in ([int(year)] if year else range(now.year-1,now.year+2)):
        try:dates.append(dt.datetime(y,month,int(day),hour,int(minute or 0),tzinfo=dt.timezone.utc).timestamp())
        except ValueError:pass
    return min(dates,key=lambda p:abs(p-now.timestamp())) if dates else None

def claude(event):
    usage=event.get("usage") or {}
    if event.get("subtype")!="success" or usage.get("input_tokens")!=0 or usage.get("output_tokens")!=0 or any(
        usage.get(k,0) for k in ["cache_creation_input_tokens","cache_read_input_tokens"]):return []
    rows=[]
    for line in event.get("result","").splitlines():
        m=re.fullmatch(r'Current (session|week)(?: \(([^)]+)\))?:\s*(\d+(?:\.\d+)?)\s*%\s+used(?:\s*[·•]\s*resets (.+))?',line.strip())
        if not m:continue
        period,model,used,reset=m.groups()
        label="Сессия" if period=="session" else "Неделя"
        general=not model or model.lower()=="all models"
        rows.append(window(label if general else label+" · "+model,float(used),reset_date(reset or ""),general))
    return rows

async def read(engine):
    env=environment()
    env.update(TZ='UTC',LC_ALL='C.UTF-8',CLAUDE_CODE_SKIP_PROMPT_HISTORY='1')
    args=(['codex','app-server','--listen','stdio://'] if engine=="Codex" else
          ['claude','-p','--safe-mode','--setting-sources','','--no-session-persistence',
           '--tools','','--verbose','--output-format','stream-json','/usage'])
    p=await asyncio.create_subprocess_exec(*args,env=env,cwd=Path.home(),stdin=-1,stdout=-1,stderr=-3,limit=2**22)
    try:
        if engine=="Codex":
            p.stdin.write(b'{"id":1,"method":"initialize","params":{"clientInfo":{"name":"buro","version":"1.0"}}}\n{"method":"initialized"}\n{"id":2,"method":"account/rateLimits/read"}\n')
            await p.stdin.drain()
        else:p.stdin.close()
        async for raw in p.stdout:
            e=json.loads(raw)
            if engine=="Codex" and e.get('id')==2:return codex(e.get('result') or {})
            if engine==CLAUDE and e.get('type')=="result":return claude(e)
        return []
    finally:
        if p.returncode is None:
            try:p.terminate()
            except ProcessLookupError:pass
            try:await asyncio.wait_for(p.wait(),2)
            except TimeoutError:p.kill();await p.wait()

async def fetch():
    async def one(engine):
        try:return await asyncio.wait_for(read(engine),20)
        except Exception:return []
    keys=["Codex",CLAUDE]
    return dict(zip(keys,await asyncio.gather(*(one(k) for k in keys))))

if __name__=='__main__':print(asyncio.run(fetch()))

def choose(limits,now):
    """Compare tightest account windows, following ACC's near-empty guard."""
    choices={}
    for engine,rows in limits.items():
        live=[r for r in rows if r['general'] and (not r['reset'] or r['reset']>now)]
        if not live:continue
        floor=min(r['remaining'] for r in live)
        if floor==0:continue
        rates=[r['remaining']*3600/(r['reset']-now) for r in live if r['reset']]
        choices[engine]=(floor,min(rates) if rates else None)
    if not choices:raise ValueError("Нет доступного подтверждённого лимита. Обновите данные или выберите исполнителя.")
    index=0 if any(v[0]<5 or v[1] is None for v in choices.values()) else 1
    return max(choices,key=lambda e:choices[e][index])
