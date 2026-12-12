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
        self.assertEqual(request("/api/pair",code="invalid")[0],401)
        status,result=request("/api/pair",code="x"*64)
        self.assertEqual(status,200)
        token=result["token"]
        self.assertNotIn(token,a.path.read_text())
        self.assertEqual(request("/api/pair",code="x"*64)[0],401)
        self.assertEqual(request("/api/board","Bearer "+token)[0],200)
        a.revoke()
        self.assertFalse(a.path.exists())
        self.assertFalse(a.servers)
