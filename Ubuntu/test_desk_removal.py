import copy
import json
import sys
import tempfile
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import Mock, patch

import desk
import sources

sys.path.insert(0,str(Path(__file__).resolve().parents[1]/"Resources"))
from exchange import merge


class Fixture:
    protected=desk.Desk.protected
    locked=desk.Desk.locked
    remove_entry=desk.Desk.remove_entry
    detach=desk.Desk.detach
    synced=desk.Desk.synced
    changed=desk.Desk.changed
    trash_items=desk.Desk.trash_items
    auto_archive=desk.Desk.auto_archive
    restore=desk.Desk.restore


class Removal(unittest.TestCase):
    def setUp(self):
        root=tempfile.TemporaryDirectory()
        self.addCleanup(root.cleanup)
        override=patch.object(desk,"DATA",Path(root.name))
        override.start()
        self.addCleanup(override.stop)
        self.d=d=Fixture()
        d.busy,d.page_requests,d.reading_files={}, {},set()
        d.sites=SimpleNamespace(pending=None)
        d.dictation=SimpleNamespace(proc=None)
        d.oc=SimpleNamespace(preview=None,inflight=set())
        d.send,d.confirm,d.sync=Mock(),Mock(return_value=True),Mock()
        d.settings,d.cards,d.cfg,d.removed={"projects":{"home":"Личная"}},{},{"ssh":"mac-cable"},set()
        self.items=[dict(url=f"https://github.com/user/repo/issues/{i}",title=str(i)) for i in (1,2)]
        sources.attach(self.items,d.settings["projects"],d.cards,"")
        self.a,self.b=d.cards
        self.pid=d.cards[self.a]["project"]
        d.cards[self.b]["archive"]=True
        d.cards[self.a]["draft"]="Сохранить текст"
        d.settings.update(project=self.pid,selected=self.a)
        self.base=sources.snapshot(d.settings["projects"],d.cards)
        d.changed(d.cards)

    def test_mode_menu_persists_only_boolean_preferences(self):
        stored=desk.DATA/"settings.json"
        for value,expected in [(True,True),("false",True),(False,False)]:
            desk.Desk.dispatch(self.d,dict(action="prefs",modePanel=value))
            self.assertIs(json.loads(stored.read_text())["modePanel"],expected)

    def test_trash_restores_a_copy_once(self):
        d=self.d
        d.update=Mock()
        d.cards[self.a]["events"]=[dict(engine="Codex",answer="Ответ")]
        d.changed([self.a])
        name=d.settings["projects"][self.pid]
        d.remove_entry(dict(action="removeProject",pid=self.pid))
        self.assertNotIn(self.a,d.cards)
        items=d.trash_items()
        self.assertEqual({i["key"] for i in items},{self.a,self.b})
        self.assertEqual(next(i for i in items if i["key"]==self.a)["answers"],1)
        d.restore(self.a)
        new=[k for k in d.cards if k not in (self.a,self.b)]
        self.assertEqual(len(new),1)
        c=d.cards[new[0]]
        self.assertEqual(c["events"][0]["answer"],"Ответ")
        self.assertEqual(d.settings["projects"][c["project"]],name)
        self.assertNotIn("p"+sources.pid(c["project"]),d.removed)
        self.assertEqual({i["key"] for i in d.trash_items()},{self.b})
        with self.assertRaises(ValueError):d.restore(self.a)
        with self.assertRaises(ValueError):d.restore("card-../x")

    def test_auto_archive_only_old_done_cards(self):
        d=self.d
        d.settings["autoArchive"]=7
        d.cards[self.a].update(stage="done",doneAt="2000-01-01 00:00:00",archive=False)
        d.cards[self.b].update(stage="review",date="2000-01-01 00:00:00",archive=False)
        d.auto_archive()
        self.assertTrue(d.cards[self.a]["archive"])
        self.assertFalse(d.cards[self.b]["archive"])
        d.settings["autoArchive"]=0
        d.cards[self.a]["archive"]=False
        d.auto_archive()
        self.assertFalse(d.cards[self.a]["archive"])

    def test_cancel_and_protection(self):
        d=self.d
        d.confirm.return_value=False
        d.remove_entry(dict(action="delete",key=self.a))
        self.assertIn(self.a,d.cards)
        d.confirm.return_value=True
        d.cards[self.a]["oc"]={"state":"waiting"}
        with self.assertRaises(ValueError):d.remove_entry(dict(action="removeProject",pid=self.pid))
        with self.assertRaises(ValueError):d.remove_entry(dict(action="delete",key=self.a))
        self.assertFalse(d.removed)
        d.sync.assert_not_called()

    def test_card_keeps_source_and_survives_late_response(self):
        d=self.d
        d.remove_entry(dict(action="delete",key=self.b))
        d.synced(dict(rows=self.base,conflicts=[]),self.base)
        sources.attach(self.items,d.settings["projects"],d.cards,"",d.removed)
        self.assertEqual(list(d.cards),[self.a])
        self.assertEqual(d.settings["selected"],self.a)
        self.assertTrue((desk.DATA/(self.b+".json")).exists())
        self.assertEqual(json.loads((desk.DATA/"settings.json").read_text())["removed"],["c"+self.b[5:]])

    def test_project_with_archive_offline_client_and_reimport(self):
        d=self.d
        d.remove_entry(dict(action="removeProject",pid=self.pid))
        self.assertEqual(d.settings["project"],"home")
        self.assertFalse(d.cards)
        self.assertEqual(json.loads((desk.DATA/(self.a+".json")).read_text())["draft"],"Сохранить текст")
        local=sources.snapshot(d.settings["projects"],d.cards,d.removed)
        rows=merge(copy.deepcopy(self.base),self.base,local)["rows"]
        stale=copy.deepcopy(self.base)
        stale["p"+self.pid]["name"]="Старая копия"
        rows=merge(rows,self.base,stale)["rows"]
        self.assertEqual(rows["p"+self.pid]["removed"],"1")
        d.synced(dict(rows=rows,conflicts=[]),local)
        sources.attach(self.items,d.settings["projects"],d.cards,"",d.removed)
        self.assertFalse(d.cards)
        self.assertNotIn(self.pid,d.settings["projects"])

    def test_mac_removal_is_deferred_during_active_work(self):
        d=self.d
        rows=copy.deepcopy(self.base)
        rows["p"+self.pid]["removed"]="1"
        d.reading_files.add(self.a)
        d.synced(dict(rows=rows,conflicts=[]),self.base)
        self.assertIn(self.a,d.cards)
        d.reading_files.clear()
        d.synced(dict(rows=rows,conflicts=[]),self.base)
        self.assertFalse(d.cards)
        self.assertNotIn(self.pid,d.settings["projects"])

    def test_last_project_and_legacy_id(self):
        d=self.d
        for p in (self.pid,"home"):d.remove_entry(dict(action="removeProject",pid=p))
        d.synced(dict(rows=self.base,conflicts=[]),self.base)
        self.assertEqual(d.settings["projects"],{})
        self.assertEqual(d.settings["project"],"")
        self.assertEqual(d.settings["selected"],"")
        self.assertEqual(len(d.removed),2)
