import unittest
from pathlib import Path
from tempfile import TemporaryDirectory
from unittest.mock import patch
import opencode_jobs as oc

class Contract(unittest.TestCase):
    def test_registry_shared_with_card_and_checkout_guard(self):
        home=Path(self.enterContext(TemporaryDirectory()))
        self.enterContext(patch.object(Path,'home',return_value=home))
        (home/'.git').mkdir()
        cfg=home/'.config/dev-mcp/projects.toml'
        cfg.parent.mkdir(parents=True)
        cfg.write_text(f"""
[projects.extra]
path="{home}"
repo="user/extra"
default_branch="feature/desktop"
[projects.local]
path="{home}"
[projects.invalid]
path="{home}"
repo="user/../extra"
default_branch="main"
[projects.missing]
path="{home}/missing"
repo="user/missing"
default_branch="main"
""")
        self.assertEqual(oc.projects(),['extra'])
        job=dict(targets=['ubuntu'],idempotency_key='acc-write-example',state='completed',
                 parameters=dict(codex_project='extra'),job_id='1'*32,created_at='2026-01-01T00:00:00Z')
        with patch.object(oc,'api',return_value=dict(opencode_chains=True,jobs=[job])),patch.object(oc,'local_node',return_value='ubuntu'):
            data=oc.card_request(dict(action='models'))
            self.assertEqual(data['projects'],['extra'])
            self.assertEqual(data['steps'][0]['project'],'extra')
            origin='https://github.com/user/extra.git'
            q=dict(action='preview',task='test',project='extra',write=True,model=oc.WRITE_MODEL)
            with patch.object(oc.subprocess,'check_output',return_value=origin):
                self.assertEqual(oc.card_request(q)['dest'],dict(repo='user/extra',base='feature/desktop'))
            with patch.object(oc.subprocess,'check_output',side_effect=[origin,'https://github.com/user/other.git']):
                with self.assertRaises(ValueError):oc.card_request(q)
            cfg.write_text('broken =')
            self.assertEqual(oc.projects(),[])
            with self.assertRaises(ValueError):oc.card_request(q)

    @patch.object(oc,'projects',return_value=['dev-mcp'])
    def test_request(self,_):
        b=oc.envelope("dev-mcp","я"*3000,"local")
        self.assertEqual(b["targets"],["local"])
        j=dict(b,job_id='f'*32,state='waiting_confirmation')
        oc.verify(j,b)
        for changed in [dict(targets=['elsewhere']),dict(parameters=dict(j['parameters'],codex_read_only=False)),
                        dict(idempotency_key='other'),dict(target_selection='auto')]:
            with self.assertRaises(ValueError):oc.verify(dict(j,**changed),b)
        for project,prompt in [('dev-mcp','я'*3001),('other','task')]:
            with self.assertRaises(ValueError):oc.envelope(project,prompt,'local')

    def test_proof(self):
        r="codex_subagents:v1;s=VERIFIED;p=opencode;sp=2;n=2;done=2"
        self.assertTrue(oc.evidence(dict(result=r,codex_answer="Ответ")))
        self.assertFalse(oc.evidence(dict(result=r)))
        for invalid in (r.replace("opencode","cli"),r.replace("done=2","done=1"),r.replace("VERIFIED","UNVERIFIED")):
            self.assertFalse(oc.evidence(dict(result=invalid,codex_answer="Ответ")))

    def test_no_local(self):
        with self.assertRaises(ValueError):oc.local_node(dict(capabilities=[]))

class WriteContract(unittest.TestCase):
    def setUp(self):
        from unittest.mock import Mock
        self.c=dict(mode="opencode",ocWrite=True,ocProject="dev-mcp",draft="Исправь пример",events=[])
        self.dest=dict(repo="example/project",base="main",root="/example")
        self.d=Mock(cards={"k":self.c},busy={},reading_files=set())
        self.g=Mock()
        self.g.idle_add=lambda f,*args:f(*args)
        self.jobs=oc.Jobs(self.d,self.g)
        for attr,val in (("projects",["dev-mcp"]),("local_node","local"),("destination",self.dest)):
            self.enterContext(patch.object(oc,attr,return_value=val))
        self.enterContext(patch.object(oc.threading,"Thread",side_effect=lambda target,daemon:Mock(start=target)))
        self.jobs.prepare("k",{},self.c["draft"])
        self.b=self.jobs.preview[3]
        self.key=self.b["idempotency_key"]
        self.api=self.enterContext(patch.object(oc,"api"))
        self.j=dict(self.b,job_id="f"*32,state="waiting_confirmation",parameters=dict(self.b["parameters"]))
        del self.j["parameters"]["codex_read_only"]
        self.j["targets"]=["local"]
        self.review=dict(commit_sha="a"*40,tree_sha="b"*40,child_thread_hash="c"*64,verdict="REPAIR")
        self.end=dict(self.j,state="completed",result="a"*40,codex_review=self.review)

    def start(self):
        self.jobs.accept("k",self.key,self.dest["repo"])

    def test_no_consent(self):
        with self.assertRaises(ValueError):self.jobs.accept("k",self.key)
        self.api.assert_not_called()

    def test_stale_card(self):
        self.c["ocWrite"]=False
        with self.assertRaises(ValueError):self.start()
        self.api.assert_not_called()

    def test_changed_repo(self):
        oc.destination.return_value=dict(self.dest,repo="other/target")
        self.start()
        self.api.assert_not_called()
        self.assertNotIn("oc",self.c)

    def test_write_recovery(self):
        self.api.side_effect=[{},self.j,self.j,{},dict(self.j,state="running"),self.end,self.end]
        self.start()
        self.assertEqual(self.c["oc"]["state"],"running")
        oc.Jobs(self.d,self.g).poll()
        self.assertFalse(self.c["ocWrite"])
        self.assertIn("Нужна доработка",self.c["status"])
        self.assertIn("https://github.com/example/project/commit/"+"a"*40,self.c["events"][0]["answer"])
        self.assertEqual(sum(call.args[:1]==("/confirm",) for call in self.api.call_args_list),1)

    def test_invalid_evidence(self):
        for edit in (dict(commit_sha="f"*40),dict(tree_sha=""),dict(child_thread_hash="x"*64),dict(verdict="OK")):
            self.assertIsNone(oc.write_proof(dict(self.end,codex_review=dict(self.review,**edit))))
        for verdict in ("ACCEPT","BLOCK","REPAIR"):
            self.assertEqual(oc.write_proof(dict(self.end,codex_review=dict(self.review,verdict=verdict)))["verdict"],verdict)
        bad=dict(self.end,codex_review=None)
        self.api.side_effect=[{},self.j,self.j,{},bad,bad]
        self.start()
        self.assertEqual(self.c["events"],[])
        self.assertEqual(self.c["ocFailures"][0]["branch"],oc.branch(self.key))
        self.assertTrue(self.c["draft"])

    def test_job_binding(self):
        self.b['targets']=['local']
        for edit in (dict(codex_read_only=True),dict(codex_read_only=None),dict(codex_model="gpt-6-luna"),dict(codex_project="other")):
            with self.assertRaises(ValueError):oc.verify(dict(self.j,parameters=dict(self.j['parameters'],**edit)),self.b)


class PlainCauses(unittest.TestCase):
    def test_no_changes_code_is_explained(self):
        self.assertIn("не сохранил",oc.cause(dict(result="codex_commit_no_changes")))
        self.assertIn("не сохранил",oc.cause(dict(diagnostic="cause=codex_commit_no_changes")))

    def test_every_verdict_has_a_next_step(self):
        self.assertEqual(set(oc.NEXT),set(oc.VERDICTS))

class Limits(unittest.TestCase):
    def setUp(self):
        self.enterContext(patch.object(oc,'projects',return_value=['dev-mcp']))
        self.limits=oc.request_limits(dict(opencode_task_max_bytes=16000,opencode_max_calls=12))

    def test_legacy_and_advertised_utf8_boundaries(self):
        plain=oc.envelope('dev-mcp','я'*3000,'ubuntu')
        self.assertNotIn('opencode_max_calls',plain['parameters'])
        self.assertEqual(oc.request_limits(dict(opencode_task_max_bytes=True,opencode_max_calls=True)),oc.request_limits({}))
        with self.assertRaises(ValueError):oc.envelope('dev-mcp','я'*3000+'a','ubuntu')
        for value in (None,1,12):
            e=oc.envelope('dev-mcp','я'*8000,'ubuntu',limits=self.limits,max_calls=value)
            self.assertEqual(e['parameters'].get('opencode_max_calls'),value)
            self.assertEqual('opencode_max_calls' in e['parameters'],value is not None)
        with self.assertRaises(ValueError):oc.envelope('dev-mcp','я'*8000+'a','ubuntu',limits=self.limits)

    def test_invalid_budget_and_stale_controller(self):
        for value in (True,False,-1,0,13,1.0,'1'):
            with self.subTest(value=value),self.assertRaises(ValueError):
                oc.envelope('dev-mcp','x','ubuntu',limits=self.limits,max_calls=value)
        with self.assertRaises(ValueError):oc.envelope('dev-mcp','x','ubuntu',max_calls=1)
        b=oc.envelope('dev-mcp','x','ubuntu',limits=self.limits,max_calls=1)
        with patch.object(oc,'api',return_value={}) as api:
            with self.assertRaisesRegex(ValueError,'не поддерживает лимит'):
                oc.transfer(dict(body=b),'prepare')
            api.assert_called_once_with()
        self.assertIn('лимит вызовов Anthropic',oc.cause(dict(diagnostic='cause=manager_anthropic_call_limit_reached')))

    def test_receipt_must_match_exact_budget(self):
        b=oc.envelope('dev-mcp','x','ubuntu',limits=self.limits,max_calls=1)
        j=dict(b,job_id='a'*32,state='waiting_confirmation')
        self.assertEqual(oc.verify(j,b),j)
        for value in (None,False,True,2):
            changed=dict(j,parameters=dict(j['parameters'],opencode_max_calls=value))
            with self.assertRaises(ValueError):oc.verify(changed,b)
