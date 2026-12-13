import unittest
import sys
from pathlib import Path
from sources import add_development_projects,attach,apply,snapshot,ident,valid
sys.path.insert(0,str(Path(__file__).resolve().parents[1]/'Resources'))
from exchange import merge

class Sources(unittest.TestCase):
    def test_registered_boards_survive_sync_and_issue_import(self):
        projects,cards={},{}
        registry={'example':dict(repo='user/example')}
        self.assertEqual(add_development_projects(projects,registry,set()),1)
        key=ident('https://github.com/user/example')
        self.assertEqual(projects,{key:'example'})
        self.assertEqual(snapshot(projects,cards),{'p'+key:dict(name='example')})
        attach([dict(url='https://github.com/user/example/issues/42',title='Task')],projects,cards,'')
        self.assertEqual(next(iter(cards.values()))['project'],key)
        projects[key]='Renamed'
        self.assertEqual(add_development_projects(projects,registry,set()),0)
        self.assertEqual(projects,{key:'Renamed'})
        self.assertEqual(add_development_projects({},registry,{'p'+key}),0)
        self.assertEqual(add_development_projects({'manual':'Example'},registry,set()),0)

    def test_link(self):
        self.assertTrue(valid('https://github.com/user/project/issues/1'))
        self.assertFalse(valid('https://github.com.example.com/user/project/issues/1'))
    def test_refresh(self):
        projects,cards={},{}
        item=dict(url='https://github.com/user/project/issues/1',title='Issue')
        k,=attach([item],projects,cards,'')
        cards[k]['draft']='Keep this draft'
        cards[k]['title']='Local title'
        item.update(title='Remote title',state='closed')
        attach([item],projects,cards,'')
        self.assertEqual(len(cards),1)
        self.assertEqual(cards[k]['title'],'Local title')
        self.assertEqual(cards[k]['source_state'],'closed')
        rows=snapshot(projects,cards)
        self.assertNotIn('Keep this draft',str(rows))
        rows['c'+k[5:]]['star']='1'
        apply(rows,projects,cards,'')
        self.assertTrue(cards[k]['star'])
        self.assertEqual(cards[k]['draft'],'Keep this draft')
    def test_conflict(self):
        k='c'+ident('test')
        base={k:dict(title="base",star="0")}
        left={k:dict(title="first",star="0")}
        right={k:dict(title="second",star="1")}
        result=merge(left,base,right)
        self.assertEqual(result['rows'][k],dict(title='first',star='1'))
        self.assertEqual(result['conflicts'][0]['local'],'second')


class MacHistory(unittest.TestCase):
    def test_single_answer_keeps_old_format_and_history_is_bounded(self):
        import sources as s
        c=dict(events=[dict(engine="Codex",answer="Готово")])
        self.assertEqual(s.history(c),"Codex · Готово")
        c=dict(text="Шаг 2",events=[dict(engine="Claude Code",answer="Второй")],
               turns=[dict(text="Шаг 1",events=[dict(engine="Codex",answer="Первый")])])
        h=s.history(c)
        self.assertLess(h.index("Первый"),h.index("Второй"))
        self.assertIn("Поручение · Шаг 1",h)
        big=dict(text="x",events=[dict(engine="Codex",answer="я"*50000)])
        self.assertLessEqual(len(s.history(big)),30000)
