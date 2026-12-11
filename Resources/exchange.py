"""Single optimistic metadata transaction. No commands or task submissions."""
import fcntl
import json
import os
from pathlib import Path
import sys
import uuid

def merge(remote, base, local):
    conflicts=[]
    for key,row in local.items():
        if key[0] not in 'pc' or uuid.UUID(key[1:]).hex != key[1:]:
            raise ValueError("invalid record")
        if set(row)-{"name","pid","area","title","stage","star","archive","link","ref","mac","ubuntu","removed"}:
            raise ValueError("invalid fields")
        # A stale client must never undo a confirmed removal on the other device.
        if "removed" in row and row["removed"]!="1":raise ValueError("invalid removal")
        old=base.get(key,{})
        current=remote.setdefault(key,{})
        if current.get("removed")=="1":continue
        if row.get("removed")=="1":
            current["removed"]="1"
            continue
        for field,value in row.items():
            if not isinstance(value,str):raise ValueError("invalid field")
            if old.get(field)==value or current.get(field)==value:continue
            if field in current and current[field]!=old.get(field):
                conflicts.append(dict(id=key,field=field,local=value,shared=current[field]))
            else:current[field]=value
    return dict(rows=remote,conflicts=conflicts)

def main():
    os.umask(0o077)
    root=Path.home()/'Library/Application Support/AI Command Center Lab/Exchange'
    root.mkdir(mode=0o700,exist_ok=True)
    request=json.load(sys.stdin)
    with (root/'lock').open('a') as lock:
        fcntl.flock(lock,fcntl.LOCK_EX)
        file=root/'rows.json'
        remote=json.loads(file.read_text()) if file.exists() else {}
        before=json.dumps(remote,sort_keys=True,ensure_ascii=False)
        result=merge(remote,request['base'],request['local'])
        after=json.dumps(remote,sort_keys=True,ensure_ascii=False)
        if result['conflicts']:
            with (root/'conflicts.jsonl').open('a') as f:print(json.dumps(result['conflicts'],ensure_ascii=False),file=f)
        if after!=before:
            tmp=file.with_suffix('.tmp')
            tmp.write_text(after)
            os.replace(tmp,file)
        json.dump(result,sys.stdout,ensure_ascii=False)

if __name__=="__main__":main()
