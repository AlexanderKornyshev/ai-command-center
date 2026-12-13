"""Read-only sources and optimistic exchange of the dedicated boards."""
import json
import re
import subprocess
import uuid
from local import DEV, EDIT, DEFAULTS, environment

LINK=r"(?:https://github\.com/[\w-]+/[\w.-]+/issues/\d+|https://chatgpt\.com/c/[a-fA-F0-9-]{36}|codex://threads/[a-fA-F0-9-]{36})"
def valid(link):
    return bool(re.fullmatch(LINK,link,re.ASCII))

def ident(text):
    return uuid.uuid5(uuid.NAMESPACE_URL,text).hex

def add_development_projects(projects,registry,removed):
    """Share IDs with issue imports and Mac sync. Respect renames and deletions."""
    names={name.casefold() for name in projects.values()}
    added=0
    for name in sorted(registry,key=str.casefold):
        key=ident("https://github.com/"+registry[name]["repo"])
        if key in projects or "p"+key in removed or name.casefold() in names:continue
        projects[key]=name
        names.add(name.casefold())
        added+=1
    return added

def attach(rows,projects,cards,date,removed=()):
    changed=set()
    for item in rows:
        u=item['url']
        if not valid(u):continue
        key="card-"+ident(u)
        gh=u.startswith("https://github.com/")
        name=u.split('/')[4] if gh else 'Редакция · чаты'
        pid=ident('/'.join(u.split('/')[:5]) if gh else 'editorial')
        if 'p'+pid in removed or 'c'+key[5:] in removed:continue
        projects.setdefault(pid,name)
        state=item.get('state','open') if gh else 'chat'
        if key in cards:
            c=cards[key]
            if c.get('source_title')==item['title'] and c.get('source_state')==state:continue
            if c.get('title')==c.get('source_title'):c['title']=item['title']
            c.update(source_title=item['title'],source_state=state)
        else:
            if state=="closed":continue
            area=DEV if gh else EDIT
            ref='#'+u.split('/')[-1] if gh else ('Codex' if u.startswith('codex:') else 'ChatGPT')
            cards[key]=dict(title=item['title'],area=area,project=pid,link=u,ref=ref,source_title=item['title'],
                source_state=state,text='',draft='',date=date,stage='inbox',mode='sequence',events=[],
                status='Из GitHub' if gh else 'Чат · статус не задан',roles=DEFAULTS[area])
        changed.add(key)
    return changed

def github(cfg):
    result=[]
    for repo in cfg.get("repos",[]):
        if not re.fullmatch(r"[\w-]+/[\w.-]+",repo,re.ASCII):continue
        # The CLI discards bodies and PRs. Only explicitly configured repositories.
        def query(state):
            p=subprocess.run(['gh','api','--hostname','github.com',
                'repos/'+repo+'/issues?state='+state+'&per_page=100&sort=updated',
                '--jq','[.[]|select(.pull_request==null)|{url:.html_url,title,state,number}]'],
                capture_output=True,timeout=18,env=environment(),check=True)
            return json.loads(p.stdout)
        for item in query('open')+query('closed'):
            if cfg.get("exclude") and re.search(cfg["exclude"],item["title"]+' '+item["url"],re.I):continue
            if repo in cfg.get('numbers',{}) and item['number'] not in cfg['numbers'][repo]:continue
            result.append(item)
    return result

def pid(p):
    return p if re.fullmatch('[0-9a-f]{32}',p) else ident('project:'+p)

def history(c,limit=30000):
    """Recent exchanges for the Mac, newest kept first when trimming. Same 'ubuntu' field, so older Macs still read it."""
    blocks=[]
    for t in reversed([*c.get('turns',[]),c]):
        replies=[e for e in t.get('events',[]) if e.get('answer')]
        if not replies:continue
        block=''.join(e['engine']+' · '+e['answer']+'\n' for e in replies)
        if t.get('text'):block='Поручение · '+t['text'][:2000]+'\n'+block
        blocks.append(block)
        if sum(map(len,blocks))>=limit or len(blocks)==5:break
    if not blocks:return ''
    if len(blocks)==1 and not c.get('turns'):
        # Older layout: a single answer stays as "engine · answer".
        last=next(e for e in reversed(c['events']) if e.get('answer'))
        return (last['engine']+' · '+last['answer'])[:limit]
    text='\n———\n'.join(reversed(blocks))
    return text[-limit:]

def snapshot(projects,cards,removed=()):
    rows={'p'+pid(k):dict(name=v) for k,v in projects.items()}
    for k,c in cards.items():
        uid=k.removeprefix('card-')
        if not re.fullmatch('[a-f0-9]{32}',uid):continue
        r=dict(pid=pid(c['project']),title=c.get('title') or 'Новая задача',area=c['area'],
            stage=c['stage'],link=c.get('link',''),ref=c.get('ref',''),archive=str(int(bool(c.get('archive')))),
            star=str(int(bool(c.get('star')))))
        digest=history(c)
        if digest:r['ubuntu']=digest
        rows['c'+uid]=r
    for k in removed:
        if re.fullmatch('[pc][a-f0-9]{32}',k):rows[k]={'removed':'1'}
    return rows

def exchange(cfg,base,current):
    host=cfg['ssh']
    if not re.fullmatch('[A-Za-z0-9][A-Za-z0-9_.-]*',host):raise ValueError()
    remote='exec /usr/bin/python3 -I "$HOME/Library/Application Support/AI Command Center Lab/Exchange/exchange.py"'
    p=subprocess.run(['ssh','-o','BatchMode=yes','-o','StrictHostKeyChecking=yes','-o','ConnectTimeout=5',host,remote],
        input=json.dumps(dict(base=base,local=current),ensure_ascii=False).encode(),capture_output=True,check=True,timeout=16)
    return json.loads(p.stdout)

def remove(keys,projects,cards):
    """Detach local entries. The original card files and external sources stay intact."""
    for p in list(projects):
        if 'p'+pid(p) in keys:del projects[p]
    detached=[k for k,c in cards.items() if 'c'+k[5:] in keys or 'p'+pid(c['project']) in keys]
    for k in detached:del cards[k]
    return detached

def apply(rows,projects,cards,date,removed=()):
    ids={pid(k):k for k in projects}
    touched=set()
    for k,r in rows.items():
        if not re.fullmatch(r'[pc][0-9a-f]{32}',k):raise ValueError()
        if k[0]=='p' and k not in removed and r.get('removed')!='1':
            p=ids.setdefault(k[1:],k[1:])
            projects[p]=r['name']
    for k,r in rows.items():
        if not k.startswith('c') or k in removed or r.get('removed')=='1':continue
        key='card-'+k[1:]
        if 'p'+r['pid'] in removed:continue
        area=r["area"]
        if area not in DEFAULTS or r['pid'] not in ids or r['stage'] not in ('inbox','ready','review','done'):continue
        c=cards.get(key)
        if c is None:
            c=dict(text='',draft='',date=date,mode='sequence',events=[],roles=DEFAULTS[area],status='Из общей доски')
            cards[key]=c
        fields=dict(project=ids[r['pid']],area=area,title=r['title'],stage=r['stage'],ref=r.get('ref',''),
            link=r['link'] if valid(r.get('link','')) else '',star=r.get('star')=='1',archive=r.get('archive')=='1',
            mac=r.get('mac',''))
        if any(c.get(f)!=v for f,v in fields.items()):
            c.update(fields)
            touched.add(key)
    return touched
