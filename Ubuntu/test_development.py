"""Offline checks for Ubuntu development cards. No network, worktree writes or model calls."""
import base64
import io
import unittest
import zipfile
from types import SimpleNamespace
from unittest.mock import patch,Mock
import development as dev
import github_review as gh
import opencode_jobs as oc

SHA='a'*40
TREE='b'*40
JOB='1'*32
KEY='acc-write-'+'2'*32
REPO='owner/sample'
BASE=dict(repo=REPO,base='main',project='sample',sha=SHA,after='')
PROOF=dict(id=JOB,key=KEY,project='sample',state='completed',commit=SHA,tree=TREE,
           repo=REPO,branch=oc.branch(KEY),verdict='ACCEPT',reviewer='c'*64)
DEST=dict(repo=REPO,base='main',root='/registered')
PNG=base64.b64decode("iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=")


class Review(unittest.TestCase):
    def test_receipt_must_be_on_this_card_and_in_same_repository(self):
        c=dict(events=[],turns=[dict(events=[dict(ocProof=PROOF)])])
        with patch.object(oc,'destination',return_value=DEST):
            self.assertEqual(dev.receipt(c,JOB),PROOF)
            with self.assertRaises(ValueError):dev.receipt(c,'f'*32)
        with patch.object(oc,'destination',return_value=dict(DEST,repo='wrong/repo')):
            with self.assertRaises(ValueError):dev.receipt(c,JOB)

    def test_review_checks_tree_before_display(self):
        with patch.object(gh,'api',return_value=dict(sha=SHA,commit=dict(tree=dict(sha=SHA)))) as get:
            with self.assertRaises(ValueError):gh.review(PROOF)
            self.assertEqual(get.call_count,1)

    def test_new_head_does_not_change_reviewed_version_and_failure_wins(self):
        f=dict(filename='lib/index.ts',status='modified',additions=1,deletions=1,patch='-old\n+new')
        commit=dict(sha=SHA,commit=dict(tree=dict(sha=TREE)),
                    files=[f,dict(f,filename='.env'),dict(f,patch='+token=hidden')])
        pr=dict(head=dict(ref=PROOF["branch"],repo=dict(full_name=REPO),sha='f'*40),number=12,state='open')
        failure=dict(head_sha=SHA,id=14,name='Unit',conclusion='failure')
        note=dict(annotation_level='failure',path='lib/index.ts',start_line=5,message='token=secret')
        with patch.object(gh,'api',side_effect=[commit,[pr],dict(check_runs=[failure],total_count=1),
                                               [note],dict(statuses=[],total_count=0)]) as api:
            r=gh.review(PROOF)
        self.assertNotEqual(r['head'],r['sha'])
        self.assertIn(SHA,api.call_args_list[2].args[1])
        self.assertEqual(r['ci']['state'],'failure')
        self.assertNotIn('secret',str(r))
        self.assertEqual([x['patch'] for x in r['files']],[f['patch'],'',''])
        self.assertNotIn('hidden',str(r))

    def test_ci_never_implies_pass_if_missing_or_pending(self):
        empty=dict(statuses=[],total_count=0)
        run=dict(head_sha=SHA,name='Tests',conclusion='success')
        passing=dict(check_runs=[run],total_count=1)
        for checks,other,expect in [(passing,empty,'success'),(passing,gh.Unavailable(),'unknown'),
            (dict(passing,total_count=2),empty,'unknown'),(dict(check_runs=[],total_count=0),empty,'unknown'),
            (passing,dict(statuses=[dict(context='CI',state='pending')],total_count=1),'pending')]:
            with self.subTest(state=expect),patch.object(gh,'api',side_effect=[checks,other]):
                self.assertEqual(gh.checks(REPO,SHA)['state'],expect)

    def test_file_list_restricts_paths_and_git_modes(self):
        paths=['src/hello.py','docs/Работа.md','/outside.ts','../top.go','.git/config.json',
               '.env.json','keys/test.json','path\\file.md','secrets.yml','id_rsa.txt','a\nb.md',
               '.opencode/config.json','node_modules/a.js','demo.png']
        files=[dict(type='blob',mode='100644',size=5,sha=TREE,path=x) for x in paths]
        files+=[dict(files[0],mode='120000',path='link.md'),dict(files[0],size=400000,path='big.txt')]
        with patch.object(gh,'api',return_value=dict(tree=files)):
            result,partial=gh.files(REPO,SHA)
            self.assertEqual(list(result),paths[:2])
            self.assertFalse(partial)
        with self.assertRaises(ValueError):dev.load({},'sample',dict(op='file',token='k',path='secret'),
                                                    dict(token='k',files=result))

    def test_sensitive_contents_and_ranges(self):
        for text in ['-----BEGIN OPENSSH PRIVATE KEY-----','example API_KEY = "private"','x\0y','Bearer abcdef']:
            data=dict(encoding='base64',sha=SHA,content=base64.b64encode(text.encode()).decode())
            with patch.object(gh,'api',return_value=data):
                with self.assertRaises(ValueError):gh.blob(REPO,SHA)
        chosen=dev.excerpt(BASE,'src/main.py','skip\nline 2\nlast',2,2)
        self.assertEqual(chosen['text'],'line 2\n')
        self.assertIn(SHA,chosen['name'])
        for a,b in [(0,2),(2,1),(1,3),(True,1)]:
            with self.assertRaises(ValueError):dev.excerpt(BASE,'test.py','x\ny',a,b)

    def test_only_same_repo_same_revision_bounded_png(self):
        run=dict(repository_id=4,head_repository_id=4,head_sha=SHA,id=5)
        entry=dict(id=1,workflow_run=run,size_in_bytes=1000,name='images',expired=False)
        items=[entry,dict(entry,id=2,expired=True),dict(entry,id=3,size_in_bytes=10*gh.MIB),
               dict(entry,id=4,workflow_run=dict(run,head_sha=TREE)),
               dict(entry,id=5,workflow_run=dict(run,head_repository_id=7))]
        buf=io.BytesIO()
        with zipfile.ZipFile(buf,'w') as archive:
            for name in ('before.png','after.png'):archive.writestr(name,PNG)
            archive.writestr('fake.png','<svg/>')
            archive.writestr('x.html','ignored')
        with patch.object(gh,'api',return_value=dict(artifacts=items)),patch.object(gh,'download',return_value=buf.getvalue()) as fetch:
            for fid in range(2,6):
                with self.assertRaises(ValueError):gh.screenshots(REPO,SHA,fid)
            fetch.assert_not_called()
            images=gh.screenshots(REPO,SHA,1)
            self.assertEqual([x['name'] for x in images],['before.png','after.png'])
            self.assertTrue(all(x['src'].startswith('data:image/png;base64,') for x in images))


class PullRequest(unittest.TestCase):
    def test_block_tree_mismatch_and_phone_cannot_publish(self):
        with patch.object(gh,'api',side_effect=[[],dict(sha=SHA,tree=dict(sha='0'*40))]) as api, \
                patch.object(gh.subprocess,'run') as run,patch.object(oc,'projects',return_value=['sample']):
            with self.assertRaises(ValueError):gh.create_pull(dict(PROOF,verdict='BLOCK'),'main','T')
            with self.assertRaises(ValueError):dev.remote(dict(op='pull',project='sample',job=JOB),card={})
            api.assert_not_called()
            with self.assertRaisesRegex(ValueError,'Дерево'):gh.create_pull(PROOF,'main','T')
            run.assert_not_called()

    def test_existing_pr_is_returned_without_a_write(self):
        pr=dict(head=dict(ref=PROOF["branch"]),number=7,state='open')
        with patch.object(gh,'api',return_value=[pr]),patch.object(gh.subprocess,'run') as run:
            self.assertEqual(gh.create_pull(PROOF,'main','T'),dict(number=7,state='open',existed=True))
            run.assert_not_called()

    def test_moved_branch_or_bad_input_never_posts(self):
        with patch.object(gh,'api',side_effect=[[],dict(sha=SHA,tree=dict(sha=TREE))]),patch.object(gh,'head',return_value='f'*40),\
                patch.object(gh.subprocess,'run') as run:
            with self.assertRaises(ValueError):gh.create_pull(PROOF,'main','T')
            with self.assertRaises(ValueError):gh.create_pull(dict(PROOF,branch='main'),'main','T')
            with self.assertRaises(ValueError):gh.create_pull(PROOF,'--base','T')
            run.assert_not_called()

    def test_creates_pr_for_reviewed_head_only(self):
        done=Mock(stdout=b'{"number":9}')
        with patch.object(gh,'api',side_effect=[[],dict(sha=SHA,tree=dict(sha=TREE))]),patch.object(gh,'head',return_value=SHA),\
                patch.object(gh.subprocess,'run',return_value=done) as run:
            self.assertEqual(gh.create_pull(PROOF,'main','  Новая   памятка '),dict(number=9,state='open',existed=False))
        args=run.call_args.args[0]
        self.assertIn('head='+PROOF["branch"],args)
        self.assertIn('base=main',args)
        self.assertIn('title=Новая памятка',args)
        self.assertNotIn('merge',' '.join(args))

    def test_card_action_uses_registered_base(self):
        c=dict(title='Карточка',events=[dict(ocProof=PROOF)])
        with patch.object(oc,'destination',return_value=dict(DEST,base='develop')),\
                patch.object(gh,'create_pull',return_value=dict(number=3,state='open',existed=False)) as create:
            r=dev.load(c,'sample',dict(op='pull',job=JOB),None)
        self.assertEqual(r['pr']['number'],3)
        self.assertEqual(create.call_args.args[1:],('develop','Карточка'))


class PlanAndHistory(unittest.TestCase):
    def test_draft_is_not_sent_and_approved_plan_is_scoped(self):
        c=dict(workPlan=dict(text='Сначала тесты'))
        self.assertFalse(dev.plan_text(c))
        before=oc.stamp(c)
        with self.assertRaises(ValueError):dev.binding(c,'sample',True)
        c['workPlan']['scope']=BASE
        self.assertIn('Сначала тесты',dev.plan_text(c))
        self.assertNotEqual(before,oc.stamp(c))
        self.assertEqual(dev.binding(c,'sample',True),BASE)
        with self.assertRaises(ValueError):dev.binding(c,'other',False)
        with self.assertRaises(ValueError):dev.binding(c,'sample',True,JOB)
        c['materials']=[dict(source=dict(BASE,sha=TREE),pending=True)]
        with self.assertRaises(ValueError):dev.binding(c,'sample',True)

    def test_changed_branch_blocks_launch_before_create(self):
        with patch.object(oc,'projects',return_value=['sample']),patch.object(oc,'destination',return_value=DEST):
            b=oc.envelope('sample','test','local',True)
            with patch.object(gh,'head',return_value=TREE),patch.object(oc,'api') as manager:
                with self.assertRaises(ValueError):oc.transfer(dict(body=b,binding=BASE,dest=DEST),'prepare')
                manager.assert_not_called()

    def test_continuation_requires_matching_unused_accept(self):
        verdict=dict(commit_sha=SHA,tree_sha=TREE,verdict='ACCEPT',child_thread_hash='c'*64)
        j=dict(state='completed',idempotency_key=KEY,result=SHA,job_id=JOB,codex_review=verdict,
               parameters=dict(codex_project='sample'))
        step=dict(id=JOB,project='sample')
        with patch.object(oc,'api',return_value=j),patch.object(oc,'card_request',return_value=dict(steps=[step])) as query:
            self.assertTrue(dev.checkpoint(PROOF))
            self.assertFalse(dev.checkpoint(dict(PROOF,verdict='REPAIR')))
            self.assertFalse(dev.checkpoint(dict(PROOF,tree=SHA)))
            query.return_value={'steps':[]}
            self.assertFalse(dev.checkpoint(PROOF))
        for write in (False,True):
            draft=dev.continuation(PROOF,'board',write,'today')
            self.assertEqual(draft['ocAfter'],JOB if write else '')
            self.assertNotIn('oc',draft)
            if write:
                with self.assertRaises(ValueError):dev.binding(draft,'sample',True,'')

    def test_stale_selection_cannot_attach_or_approve(self):
        host=SimpleNamespace(cards={'k':dict(project='a',events=[])},settings=dict(projects={'a':'sample'}),
            protected=lambda:set(),update=Mock())
        host.dev_cache=dict(token='1',stamp=('k','sample',oc.stamp(host.cards['k'])),op='scope',scope=BASE)
        host.cards['k']['draft']='edited'
        with self.assertRaises(ValueError):dev.dispatch(host,'k',dict(op='plan',token='1',text='x'),None)
        host.update.assert_not_called()


class RemoteCards(unittest.TestCase):
    def setUp(self):
        for name,value in [('projects',['sample']),('destination',DEST)]:
            p=patch.object(oc,name,return_value=value)
            p.start()
            self.addCleanup(p.stop)

    def test_project_files_are_resolved_against_same_scope(self):
        query=dict(action='development',op='files',project='sample',query='read')
        with patch.object(gh,'head',return_value=SHA),patch.object(gh,'files',return_value=({'README.md':TREE,'misc.txt':SHA},False)),patch.object(gh,'blob',return_value='line 1') as blob:
            files=oc.card_request(query)
            self.assertEqual(files['files'],['README.md'])
            get=dict(query,op='file',scope=files['scope'],path='README.md')
            for bad in [dict(get,project='unregistered'),dict(get,path='../README.md'),dict(get,scope=dict(BASE,sha=TREE))]:
                with self.assertRaises(ValueError):oc.card_request(bad)
            blob.assert_not_called()
            self.assertEqual(oc.card_request(get)['text'],'line 1')
            blob.assert_called_once_with(REPO,TREE)

    def test_mac_review_is_verified_and_phone_is_limited_to_its_card(self):
        req=dict(action='development',op='review',job=JOB,project='sample',commit=SHA,tree=TREE)
        j=dict(idempotency_key=KEY,job_id=JOB,state='completed',parameters=dict(codex_project='sample'),
               codex_review=dict(commit_sha=SHA,tree_sha=TREE,verdict='ACCEPT',child_thread_hash='c'*64),result=SHA)
        with patch.object(oc,'api',return_value=j) as api,patch.object(gh,'review',return_value={}) as review:
            with self.assertRaises(ValueError):dev.remote(req,dict(events=[]))
            api.assert_not_called()
            with self.assertRaises(ValueError):oc.card_request(dict(req,tree=SHA))
            review.assert_not_called()
            oc.card_request(req)
            review.assert_called_once_with(PROOF)
            for args in api.call_args_list:self.assertEqual(args.args,('?id='+JOB,))

    def test_mac_history_excludes_removed_boards_and_duplicate_proofs(self):
        from pathlib import Path
        import json,tempfile,sources
        q=dict(action='development',op='history',project='sample',card='a'*32)
        with tempfile.TemporaryDirectory() as home,patch.object(Path,'home',return_value=Path(home)),patch.dict('os.environ',clear=False) as env:
            env.pop('XDG_DATA_HOME',None)
            path=Path(home)/'.local/share/acc-ru/desk'
            path.mkdir(parents=True)
            file=path/('card-'+q['card']+'.json')
            event=dict(ocProof=PROOF)
            file.write_text(json.dumps(dict(project='demo',events=[event],turns=[dict(events=[event])])))
            cfg=path/'settings.json'
            cfg.write_text('{}')
            rows=oc.card_request(q)['revisions']
            self.assertEqual([r['job'] for r in rows],[JOB])
            self.assertNotIn('key',rows[0])
            for marker in ('c'+q['card'],'p'+sources.pid('demo')):
                cfg.write_text(json.dumps(dict(removed=[marker])))
                self.assertEqual(oc.card_request(q)['revisions'],[])
            with self.assertRaises(ValueError):oc.card_request(dict(q,card='../settings'))

    def test_mac_history_follows_xdg_data_home_and_reports_broken_files(self):
        from pathlib import Path
        import json,os,tempfile
        q=dict(action='development',op='history',project='sample',card='b'*32)
        with tempfile.TemporaryDirectory() as data,patch.dict(os.environ,XDG_DATA_HOME=data):
            path=Path(data)/'acc-ru/desk'
            path.mkdir(parents=True)
            file=path/('card-'+q['card']+'.json')
            file.write_text(json.dumps(dict(project='demo',events=[dict(ocProof=PROOF)])))
            with self.assertRaises(ValueError):oc.card_request(q)  # no settings.json
            (path/'settings.json').write_text('{}')
            self.assertEqual([r['job'] for r in oc.card_request(q)['revisions']],[JOB])
            file.write_text(json.dumps(dict(events=[])))
            with self.assertRaises(ValueError):oc.card_request(q)  # no project

    def test_remote_binding_is_checked_before_submission(self):
        with self.assertRaises(ValueError):dev.remote_binding('sample',True,'',dict(BASE,sha=TREE),BASE)
        with self.assertRaises(ValueError):dev.remote_binding('other',False,'',BASE)
        b=oc.envelope('sample','test','local',True)
        with patch.object(gh,'head',return_value=TREE),patch.object(oc,'api') as api:
            with self.assertRaises(ValueError):oc.transfer(dict(body=b,dest=DEST,binding=BASE),'prepare')
            api.assert_not_called()
