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
