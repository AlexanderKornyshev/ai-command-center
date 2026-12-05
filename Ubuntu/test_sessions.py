import unittest
from types import SimpleNamespace
from unittest.mock import patch,Mock
import opencode_jobs as oc

class TestPanel(unittest.TestCase):
    def setUp(self):
        calls=[]
        self.d=SimpleNamespace(cards={},update=lambda k:calls.append(k),calls=calls,record=Mock())
        self.g=SimpleNamespace(timeout_add_seconds=Mock(),idle_add=lambda f,*args:f(*args))
        self.jobs=oc.Jobs(self.d,self.g)
        self.new()

    def new(self,write=False):
        with patch.object(oc,'projects',return_value=['dev-mcp']):
            self.b=oc.envelope('dev-mcp','sample','ubuntu',write)
        self.j=dict(self.b,job_id='a'*32,state='running')
        self.d.cards['k']=self.c=dict(events=[],oc=dict(body=self.b,qa=oc.SONNET,dest=dict(repo='test/test'),request={},since=0,id=self.j['job_id'],state='running'))
        self.rows=[dict(id=f'{n:064x}',role='project-scout',model=oc.READ_MODEL,state='running') for n in range(2)]

    def observe(self,**extras):
        self.j.update(extras)
        with patch.object(oc,'api',return_value=self.j) as api, patch.object(oc.threading,'Thread',lambda target,**_:SimpleNamespace(start=target)):
            self.jobs.act('k','observe')
            api.assert_called_once_with('?id='+'a'*32)

    def test_live_failure(self):
        self.observe(opencode_sessions=self.rows)
        self.observe()
        self.assertEqual(len(self.d.calls),1)
        self.rows[1]['state']='failed'
        self.observe()
        self.assertEqual(len(self.d.calls),2)
        self.observe(state='cancelled',opencode_sessions=[])
        self.assertEqual([r['state'] for r in self.c['ocFailures'][0]['sessions']],['unknown','failed'])

    def test_read(self):
        for i,r in enumerate(self.rows):r.update(state='completed',report=str(i))
        self.observe(state='completed',result='codex_subagents:v1;s=VERIFIED;p=opencode;sp=2;n=2;done=2',codex_answer='main',opencode_sessions=self.rows,codex_role_reports={'project-scout':'1'})
        self.assertEqual(self.c['events'][0]['answer'],'main')
        self.assertEqual(self.c['events'][0]['ocProof']['reports'],{})
        self.assertEqual(self.c['events'][0]['ocProof']['sessions'],self.rows)
        self.assertTrue(self.jobs.poll())
        self.d.record.assert_called_once()

    def test_missing_proof(self):
        for write in (True,False):
            self.new(write)
            self.observe(state='completed',codex_answer='main',opencode_sessions=self.rows)
            self.assertFalse(self.c['events'])
            self.assertEqual(len(self.c['ocFailures'][0]['sessions']),2)

    def test_write_legacy(self):
        self.new(True)
        proof=dict(verdict='REPAIR',tree_sha='c'*40,commit_sha='d'*40,child_thread_hash='e'*64)
        self.observe(state='completed',result='d'*40,codex_review=proof,codex_role_reports={'code-builder':'old report'})
        e=self.c['events'][0]
        self.assertEqual(e['ocProof']['verdict'],'REPAIR')
        self.assertNotIn('old report',e['answer'])
        self.assertEqual(e['ocProof']['reports'],{'code-builder':'old report'})
        self.assertFalse(e['ocProof']['sessions'])

    def test_validation(self):
        r=dict(self.rows[0],role='research-analyst',model='gpt-6-luna',report='🕘'*1025)
        self.observe(opencode_sessions=[None,dict(r,id='bad'),dict(r,role='other'),dict(r,state='skipped'),dict(r,model='a b'),r,dict(r,model='wrong')])
        r.pop('report')
        self.assertEqual(self.c['oc']['sessions'],[r])
        self.observe(job_id='c'*32,opencode_sessions=self.rows)
        self.assertEqual(self.c['oc']['sessions'],[r])
        self.assertTrue(self.c['oc']['error'])

    def test_resumed_session(self):
        r=dict(self.rows[0],state='completed',report='draft')
        self.observe(opencode_sessions=[r])
        self.observe(opencode_sessions=self.rows)
        self.assertNotIn('report',self.c['oc']['sessions'][0])

    def test_jev_opt_in(self):
        for flags in ((False,True),(True,1),(True,'yes')):
            with self.assertRaises(ValueError):oc.jev_opt_in(*flags)
        self.assertFalse(oc.jev_opt_in(False,False))
        self.assertTrue(oc.jev_opt_in(True,True))
        self.observe(opencode_jev='unexpected')
        self.assertFalse(self.c['oc'].get('jev'))
        self.observe(opencode_jev='research-analyst')
        self.assertEqual(self.c['oc']['jev'],'research-analyst')
        self.observe(state='failed',opencode_jev='')
        self.assertEqual(self.c['ocFailures'][0]['jev'],'research-analyst')

    def test_confirmation(self):
        self.c['oc']['state']=self.j['state']='waiting_confirmation'
        for allow,supported in ((False,False),(False,True),(True,False),(True,True)):
            self.c['oc']['jev_requested']=allow
            calls=[]
            def api(path='',body=None):
                if not path:return {'opencode_specialists':supported}
                if body is not None:calls.append((path,body))
                return self.j
            with patch.object(oc,'api',api),patch.object(oc,'projects',lambda:['dev-mcp']),patch.object(oc,'local_node',lambda s:'ubuntu'),patch.object(oc.threading,'Thread',lambda target,**_:SimpleNamespace(start=target)):
                self.jobs.act('k','observe')
                self.assertFalse(calls)
                self.jobs.act('k','confirm')
            if allow and not supported:
                self.assertFalse(calls)
                self.assertTrue(self.c['oc']['error'])
            else:
                expected={'job_id':'a'*32}
                if allow:expected['jev_advice']=True
                self.assertEqual(calls,[('/confirm',expected)])

    def test_store_jev_key(self):
        with patch.object(oc.subprocess,'run',return_value=SimpleNamespace(returncode=0)) as run:
            self.assertFalse(oc.store_jev_key('wrong\nvalue'))
            self.assertTrue(oc.store_jev_key('synthetic-fixture'))
            self.assertEqual(run.call_count,1)
            args,kw=run.call_args
            self.assertNotIn('synthetic-fixture',str(args))
            self.assertEqual(args[0][-4:],['application','computer-together','provider','typesafe-jev'])
            self.assertEqual(kw['input'],b'synthetic-fixture')
            self.assertEqual(kw['stderr'],oc.subprocess.DEVNULL)
