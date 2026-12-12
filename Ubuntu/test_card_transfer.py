import unittest
from unittest.mock import patch
import opencode_jobs as oc
class Mac(unittest.TestCase):
 def test_approved_sequence(self):
  calls=[];prev="a"*32;jid="b"*32;dest=dict(repo="owner/project",base="main",root="/private")
  def api(path="",body=None):
   if body is not None:calls.append((path,body))
   if not path and body is None:return dict(jobs=[],opencode_chains=True,opencode_specialists=True)
   j=dict(preview["body"],job_id=jid,state="waiting_confirmation")
   if path=="/confirm":j['parameters']=dict(j['parameters'],confirmed=True)
   return j
  with patch.object(oc,'api',api),patch.object(oc,'local_node',return_value='ubuntu'),patch.object(oc,'projects',return_value=['dev-mcp']),patch.object(oc,'destination',return_value=dest):
   preview=oc.card_request(dict(action="preview",project="dev-mcp",write=True,task="Text",model=oc.WRITE_MODEL,after=prev))
   self.assertNotIn('root',preview['dest'])
   request=dict(action="start",preview=preview,jev=True)
   with self.assertRaises(ValueError):oc.card_request(request)
   self.assertFalse(calls)
   request['publish']=dest['repo']
   self.assertEqual(oc.card_request(request)['state'],'waiting')
   self.assertEqual([p for p,b in calls],['','/confirm'])
   self.assertEqual(calls[-1][1],dict(job_id=jid,opencode_after=prev,jev_advice=True))
   oc.card_request(dict(action='observe',preview=preview,id=jid))
   self.assertEqual(len(calls),2)

class MacBudget(unittest.TestCase):
    def test_optional_call_cap_goes_to_manager_only_when_supported(self):
        summary=dict(jobs=[],opencode_task_max_bytes=16000,opencode_max_calls=12)
        def api(path="",body=None):
            if body is None and not path:return summary
            if body is not None:sent.append(body)
            return dict(sent[0],job_id="b"*32,state="waiting")
        sent=[]
        with patch.object(oc,'api',api),patch.object(oc,'local_node',return_value='ubuntu'),patch.object(oc,'projects',return_value=['dev-mcp']):
            models=oc.card_request(dict(action="models"))
            self.assertEqual(models["limits"],dict(taskBytes=16000,maxCalls=12))
            p=oc.card_request(dict(action='preview',task='я'*4500,write=False,model=oc.READ_MODEL,project='dev-mcp'))
            self.assertEqual(models["limits"],p["limits"])
            p["body"]["parameters"]["opencode_max_calls"]=3
            summary.pop("opencode_max_calls")
            with self.assertRaises(ValueError):oc.card_request(dict(action='start',preview=p))
            self.assertFalse(sent)
            summary["opencode_max_calls"]=12
            oc.card_request(dict(action='start',preview=p))
            self.assertEqual(sent[0]['parameters']['opencode_max_calls'],3)

    def test_confirm_rechecks_limit_and_preserves_receipt(self):
        summary=dict(jobs=[],opencode_task_max_bytes=16000,opencode_max_calls=12)
        jid="d"*32
        posts=[]
        def api(path="",body=None):
            if not path and body is None:return summary
            if body is not None:posts.append((path,body))
            return dict(p["body"],job_id=jid,state="waiting" if body else "waiting_confirmation")
        with patch.object(oc,'api',api),patch.object(oc,'local_node',return_value='ubuntu'),patch.object(oc,'projects',return_value=['dev-mcp']):
            p=oc.card_request(dict(action="preview",project="dev-mcp",task="я"*7750,model=oc.READ_MODEL,write=False))
            p["body"]["parameters"]["opencode_max_calls"]=6
            request=dict(action="confirm",id=jid,preview=p)
            for stale in (None,0,True,5):
                summary["opencode_max_calls"]=stale
                with self.assertRaises(ValueError):oc.card_request(request)
            self.assertFalse(posts)
            summary["opencode_max_calls"]=12
            self.assertEqual(oc.card_request(request)["state"],"waiting")
            self.assertEqual(posts,[("/confirm",dict(job_id=jid))])
