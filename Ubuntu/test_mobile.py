import hashlib
import http.client
import json
from pathlib import Path
import ssl
import tempfile
from types import SimpleNamespace
import threading
import time
import unittest
from unittest.mock import Mock,patch
import uuid
import desk
import mobile
import opencode_jobs as oc


class Phone(unittest.TestCase):
    def test_exact_local_note_in_phone_view_only(self):
        text="No tests were run."
        role=dict(role="project-scout",state="completed",report=text)
        proof=dict(id="a"*32,commit="b"*40,verdict="REPAIR",sessions=[role])
        self.c["events"]=[dict(engine="OpenCode",answer="Проверка",ocProof=proof)]
        path=Path(self.home.name)/"report-notes.ru.json"
        note="Тесты не запускались."
        path.write_text(json.dumps({hashlib.sha256(text.encode()).hexdigest():note}))
        self.d.report_notes=oc.report_notes(path,[self.c])
        view=self.request("GET",self.path,{})
        self.assertIn(note,view["messages"][-1]["text"])
        self.assertIn(text,view["proof"]["sessions"][0]["report"])
        self.assertEqual(role["report"],text)
        self.assertEqual(view["proof"]["verdict"],"REPAIR")
        role["report"]=text+" A new detail."
        self.assertFalse(oc.report_notes(path,[self.c]))
        self.assertNotIn(note,self.request("GET",self.path,{})["messages"][-1]["text"])
        preview=self.request("POST",self.path+"/preview",self.params)
        self.assertIn(oc.REPORT_GUIDE,preview["task"])
        self.assertNotIn(note,preview["task"])
        self.assertNotIn(text,preview["task"])

    def setUp(self):
        self.home=tempfile.TemporaryDirectory()
        self.addCleanup(self.home.cleanup)
        self.d=d=SimpleNamespace(settings={"projects":{"demo":"dev-mcp"}},busy={},reading_files=set(),cards={},
                                 send=Mock(),update=Mock(),removed=set(),protected=lambda:set(d.busy)|{k for k,c in d.cards.items() if c.get("oc")})
        d.record=lambda c,**fields:desk.Desk.record(d,c,**fields)
        glib=SimpleNamespace(idle_add=lambda job,*args:job(*args),timeout_add_seconds=Mock())
        d.oc=oc.Jobs(d,glib)
        d.oc.act=Mock()
        self.access=mobile.PhoneAccess(d,Path(self.home.name),desk.compose,glib)
        self.addCleanup(self.access.stop)
        self.request=self.access.api.request
        self.create=dict(requestID=str(uuid.uuid4()),project="demo",title="Проверить сборку",area=desk.DEV)
        self.k=self.request("POST","/api/cards",self.create)["id"]
        self.path="/api/cards/"+self.k
        self.c=d.cards[self.k]
        self.params=dict(project="dev-mcp",text="Проверь документацию",write=False,model=oc.READ_MODEL)
        p=patch.object(oc,"projects",return_value=["dev-mcp"])
        p.start()
        self.addCleanup(p.stop)

    def test_write_shows_reports_in_chat_without_rewriting_receipt(self):
        proof=dict(id='a'*32,commit='b'*40,reviewer='qa',verdict='ACCEPT',sessions=[
            dict(role='code-builder',state='completed',report='Обновил памятку.'),
            dict(role='independent-qa',state='completed',id='qa',report='ACCEPT\nDiff matches the request.\nDiff lines: 1-3')])
        self.c["events"]=[dict(engine='OpenCode',answer='Создать PR',ocProof=proof)]
        result=self.request("GET",self.path,{})
        self.assertTrue(result['proof']['inChat'])
        chat=result['messages'][-1]['text']
        self.assertIn('Обновил памятку.',chat)
        self.assertIn('Изменения соответствуют заданию.',chat)
        self.assertNotIn('Создать PR',chat)
        self.assertNotIn('inChat',proof)
        proof['verdict']='BLOCK'
        self.assertIn('отклонил',mobile.phone_write_summary(proof))
        self.assertNotIn('соответствуют заданию',mobile.phone_write_summary(proof))

    def test_preview_budget_and_longer_message_are_per_job(self):
        self.d.oc.limits=oc.request_limits(dict(opencode_task_max_bytes=16000,opencode_max_calls=12))
        for cap in (0,True,13,5):
            preview=self.request("POST",self.path+"/preview",dict(self.params,text="я"*5000))
            self.assertEqual(preview["limits"],self.d.oc.limits)
            fields=dict(token=preview["token"],paid=True,maxCalls=cap)
            if cap==5:
                self.request("POST",self.path+"/start",fields)
            else:
                with self.assertRaises(ValueError):self.request("POST",self.path+"/start",fields)
                self.d.oc.act.assert_not_called()
        self.assertEqual(self.c["oc"]["body"]["parameters"]["opencode_max_calls"],5)
        self.d.oc.act.assert_called_once_with(self.k,"prepare")

    def test_separate_models_from_phone_are_pinned_to_preview(self):
        self.d.oc.catalog = dict(engineers=["gpt-future"],reviewers=["claude-future"])
        detail = self.request("GET",self.path,{})
        self.assertEqual(detail["catalog"],self.d.oc.catalog)
        with patch.object(oc,"projects",return_value=["dev-mcp"]):
            preview = self.request("POST",self.path+"/preview",dict(self.params, model="gpt-future",reviewer="claude-future"))
            self.assertEqual(preview["qa"],"claude-future")
            self.assertEqual(self.access.api.pending[1][3]["parameters"]["opencode_reviewer"],"claude-future")
            with self.assertRaises(ValueError):
                self.request("POST",self.path+"/preview",dict(self.params, model="gpt-future",reviewer="claude-other"))

    def test_preview_scoped_single_use(self):
        self.assertEqual(self.request("POST","/api/cards",self.create)["id"],self.k)
        self.assertEqual(len(self.d.cards),1)
        self.c.update(text="Первый вопрос",events=[dict(engine="Claude Code",answer="Проверить адреса")])
        p=self.request("POST",self.path+"/preview",self.params)
        self.assertIn("Проверить адреса",p["task"])
        self.d.oc.act.assert_not_called()
        for bad in [dict(token=p["token"]),dict(token="other",paid=True)]:
            with self.assertRaises(ValueError):self.request("POST",self.path+"/start",bad)
        self.d.oc.act.assert_not_called()
        req=dict(token=p["token"],paid=True)
        self.request("POST",self.path+"/start",req)
        with self.assertRaises(ValueError):self.request("POST",self.path+"/start",req)
        self.d.oc.act.assert_called_once_with(self.k,"prepare")
        self.c["oc"].update(id="a"*32,state="running",sessions=[dict(id="b"*64,role="project-scout",state="running",model=oc.READ_MODEL)])
        self.assertEqual(self.request("GET",self.path,{})["proof"]["sessions"][0]["role"],"project-scout")
        self.d.oc.finish(self.k,dict(job_id="a"*32,state="completed",codex_answer="Проверено",result="codex_subagents:v1;s=VERIFIED;p=opencode;sp=2;n=2;done=2"))
        result=self.request("GET",self.path,{})
        self.assertEqual(result["proof"]["completed"],2)
        self.assertEqual(result["messages"][-1]["text"],"Проверено")
        self.assertEqual(result["messages"][0]["text"],"Первый вопрос")
        with self.assertRaises(ValueError):self.request("POST",self.path+"/start",req)

    def test_unavailable_stale_and_protected(self):
        p=self.request("POST",self.path+"/preview",self.params)
        self.c.update(title="Изменилось")
        with self.assertRaises(ValueError):self.request("POST",self.path+"/start",dict(token=p["token"],paid=True))
        self.c["draft"]="Не стирать"
        with self.assertRaises(ValueError):self.request("POST",self.path+"/preview",self.params)
        self.c["archive"]=True
        self.assertFalse(self.request("GET","/api/board",{})["cards"])
        with self.assertRaises(ValueError):self.request("GET",self.path,{})
        with self.assertRaises(ValueError):self.request("POST",self.path+"/delete",{})
        self.d.oc.act.assert_not_called()

    def test_write_needs_exact_publish(self):
        with patch.object(oc,"destination",return_value=dict(root="/hidden",repo="owner/repo",base="main")):
            for publish in (None,"other/repo","owner/repo"):
                p=self.request("POST",self.path+"/preview",dict(self.params,write=True,model=oc.WRITE_MODEL))
                self.assertNotIn("/hidden",str(p))
                send=lambda:self.request("POST",self.path+"/start",dict(token=p["token"],paid=True,publish=publish))
                if publish!="owner/repo":
                    with self.assertRaises(ValueError):send()
                    self.d.oc.act.assert_not_called()
                else:send()
        self.d.oc.act.assert_called_once_with(self.k,"prepare")

    def test_alerts_are_read_only_visible_changes_without_card_content(self):
        def alerts():
            return self.request("GET","/api/alerts",{})["alerts"]
        self.assertEqual(alerts(),{})
        self.c.update(stage="review",status="Готово",started=1,events=[dict(answer="private")])
        self.d.cards["card-archived"]=dict(self.c,archive=True)
        self.d.cards["card-other"]=dict(self.c,project="not-shared")
        first=alerts()
        self.assertEqual(list(first),[self.k])
        self.assertRegex(first[self.k],r"^review-[0-9a-f]{32}$")
        self.c.update(title="changed",date="changed")
        self.assertEqual(alerts(),first)
        self.c.update(started=2)
        self.assertNotEqual(alerts(),first)
        self.c.update(status="Ошибка: private")
        self.assertTrue(alerts()[self.k].startswith("stopped-"))
        self.c.update(status="Не удалось проверить",ocFailures=[dict(reason="Не удалось проверить",key="private")])
        self.assertTrue(alerts()[self.k].startswith("stopped-"))
        self.c.update(stage="ready",oc=dict(state="waiting_confirmation",id="private"))
        self.assertRegex(alerts()[self.k],r"^confirm-[0-9a-f]{32}$")
        self.c["oc"]["state"]="running"
        self.assertEqual(alerts(),{})
        with self.assertRaises(ValueError):self.request("POST","/api/alerts",{})
        self.d.oc.act.assert_not_called()

    def test_tls_local_pair_and_revoke(self):
        a=self.access
        a.root.mkdir()
        pin=mobile.certificate(a.root,["127.0.0.1"])
        context=ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
        context.load_cert_chain(a.root/"phone.pem")
        server=mobile.PrivateServer("127.0.0.1",context,a,0)
        self.assertFalse(server.verify_request(None,("203.0.113.1",1)))
        server.verify_request=lambda request,addr:addr[0]=="127.0.0.1"
        a.servers=[server]
        threading.Thread(target=server.serve_forever,args=(.05,),daemon=True).start()
        a.pair=("x"*64,time.monotonic()+120)
        def request(path,auth="",code=None):
            client=ssl.create_default_context(cafile=str(a.root/"phone.pem"))
            with __import__("contextlib").closing(http.client.HTTPSConnection("127.0.0.1",server.server_port,context=client,timeout=4)) as conn:
                conn.connect()
                self.assertEqual(hashlib.sha256(conn.sock.getpeercert(binary_form=True)).hexdigest(),pin)
                conn.request("GET" if code is None else "POST",path,headers={"Authorization":auth},body=None if code is None else json.dumps(dict(code=code)))
                result=conn.getresponse()
                self.assertEqual(result.getheader("Connection"),"close")
                return result.status,json.loads(result.read())
        self.assertEqual(request("/api/board")[0],401)
        self.assertEqual(request("/api/alerts")[0],401)
        self.assertEqual(request("/api/pair",code="invalid")[0],401)
        status,result=request("/api/pair",code="x"*64)
        self.assertEqual(status,200)
        token=result["token"]
        self.assertNotIn(token,a.path.read_text())
        self.assertEqual(request("/api/pair",code="x"*64)[0],401)
        self.assertEqual(request("/api/board","Bearer "+token)[0],200)
        self.assertEqual(request("/api/alerts","Bearer wrong")[0],401)
        self.assertEqual(request("/api/alerts","Bearer "+token),(200,dict(alerts={})))
        a.revoke()
        self.assertFalse(a.path.exists())
        self.assertFalse(a.servers)

    def test_plan_pins_prompt_and_cannot_overwrite_a_newer_plan(self):
        dest=dict(repo="owner/repo",base="main",root="/registered")
        source=dict(project="dev-mcp",repo=dest["repo"],base="main",sha="a"*40,after="")
        plan=dict(text="Обновить список команд",project="dev-mcp")
        write=dict(self.params,write=True,model=oc.WRITE_MODEL)
        with patch.object(oc,"destination",return_value=dest):
            draft=self.request("POST",self.path+"/plan",plan)["card"]["workPlan"]
            with self.assertRaises(ValueError):self.request("POST",self.path+"/preview",write)
            approved=dict(plan,scope=source,previous=draft)
            self.request("POST",self.path+"/plan",approved)
            with self.assertRaises(ValueError):self.request("POST",self.path+"/plan",approved)
            with self.assertRaises(ValueError):self.request("POST",self.path+"/preview",dict(write,source=dict(source,sha="b"*40)))
            preview=self.request("POST",self.path+"/preview",dict(write,source=source))
            self.assertIn(plan["text"],preview["task"])
            self.assertIn(source["sha"],preview["task"])
            self.d.oc.act.assert_not_called()
            self.request("POST",self.path+"/start",dict(paid=True,token=preview["token"],publish=dest["repo"]))
            self.assertEqual(self.c["oc"]["binding"],source)
            self.d.oc.act.assert_called_once_with(self.k,"prepare")

    def test_phone_history_and_continuation_draft_are_scoped_to_receipt(self):
        key="acc-write-"+"2"*32
        proof=dict(project="dev-mcp",id="1"*32,key=key,repo="owner/repo",state="completed",
                   commit="a"*40,tree="b"*40,branch=oc.branch(key),verdict="REPAIR")
        self.c["events"]=[dict(ocProof=proof)]
        row=self.request("GET",self.path,{})["revisions"][0]
        self.assertEqual(row["job"],proof["id"])
        post=dict(self.create,requestID=str(uuid.uuid4()),fromCard=self.k,job=row["job"],write=True,commit=proof["commit"])
        with patch.object(oc,"destination",return_value=dict(repo=proof["repo"])):
            for bad in (post,dict(post,write="true"),dict(post,write=False,commit="c"*40),dict(post,fromCard="card-other")):
                with self.assertRaises(ValueError):self.request("POST","/api/cards",bad)
            proof["verdict"]="ACCEPT"
            result=self.request("POST","/api/cards",post)
            self.assertEqual(self.request("POST","/api/cards",post),result)
            next_card=self.d.cards[result["id"]]
            self.assertEqual(next_card["originJob"],proof["id"])
            self.assertNotIn("oc",next_card)
            self.d.oc.act.assert_not_called()

    def test_same_chat_requires_current_accepted_source_and_explicit_publication(self):
        key="acc-write-"+"2"*32
        dest=dict(repo="owner/repo",base="main",root="/registered")
        proof=dict(project="dev-mcp",id="1"*32,key=key,repo=dest["repo"],state="completed",reviewer="7"*64,
                   commit="a"*40,tree="b"*40,branch=oc.branch(key),verdict="ACCEPT")
        self.c["events"]=[dict(engine="OpenCode",answer="Принято",ocProof=proof)]
        def step():return self.request("GET",self.path,{})["continueFrom"]
        self.assertIsNone(step())
        self.d.oc.chains=True
        prior=step()
        write=dict(self.params,write=True,model=oc.WRITE_MODEL,continueFrom=prior)
        scope=dict(project="dev-mcp",repo=dest["repo"],base="main",sha=proof["commit"],after=proof["id"])
        def preview(body):return self.request("POST",self.path+"/preview",body)
        with patch.object(oc,"destination",return_value=dest):
            for bad in [dict(write,write=False),dict(write,project="other"),
                        dict(write,continueFrom=dict(prior,tree="f"*40)),
                        dict(write,source=dict(scope,sha="e"*40))]:
                with self.assertRaises(ValueError):preview(bad)
            for verdict in ("BLOCK","REPAIR"):
                proof["verdict"]=verdict
                self.assertIsNone(step())
                with self.assertRaises(ValueError):preview(write)
            proof["verdict"]="ACCEPT"
            self.assertEqual(preview(dict(write,continueFrom=None))["base"],"main")
            p=preview(write)
            self.assertEqual(p["base"],proof["commit"])
            self.assertEqual(p["continueFrom"],prior)
            req=dict(paid=True,token=p["token"],publish=dest["repo"])
            proof["verdict"]="BLOCK"
            with self.assertRaises(ValueError):self.request("POST",self.path+"/start",req)
            proof["verdict"]="ACCEPT"
            with self.assertRaises(ValueError):self.request("POST",self.path+"/start",dict(req,publish="other"))
            self.d.oc.act.assert_not_called()
            req["token"]=preview(write)["token"]
            self.request("POST",self.path+"/start",req)
            self.assertEqual(self.c["oc"]["body"]["opencode_after"],proof["id"])
            self.assertEqual(self.c["oc"]["binding"],scope)
            self.d.oc.act.assert_called_once_with(self.k,"prepare")
            self.assertEqual(len(self.d.cards),1)

    def test_older_failure_notes_are_separate_from_current_proof(self):
        self.d.report_notes={"Earlier":"Не удалось проверить источник."}
        self.c["ocFailures"]=[dict(id="f"*32,reason="Остановка",sessions=[
            dict(role="fact-checker",state="completed",report="Earlier")])]
        self.c["events"]=[dict(engine="OpenCode",answer="Ответ",ocProof=dict(id="e"*32))]
        view=self.request("GET",self.path,{})
        self.assertEqual(view["earlierNotes"],[dict(role="fact-checker",text="Не удалось проверить источник.")])
        self.assertNotIn("Не удалось",str(view["proof"])+str(view["messages"]))

    def test_read_only_request_loses_access_on_revocation(self):
        server=object()
        auth="Bearer test"
        self.access.servers=[server]
        self.access.config["digest"]=hashlib.sha256(auth.encode()).hexdigest()
        def operation(*args):
            self.access.config.clear()
            return dict(text="not shared")
        try:
            with patch.object(mobile.dev,"remote",side_effect=operation),self.assertRaises(PermissionError):
                self.access.call(server,"POST",self.path+"/development",auth,{})
        finally:self.access.servers=[]
