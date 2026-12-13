"""Exercise the desk on its real WebKit origin with synthetic cards and no worker."""
import json
from pathlib import Path

import gi

gi.require_version("Gtk", "3.0")
gi.require_version("WebKit2", "4.1")
from gi.repository import GLib, Gtk, WebKit2


def main():
    root = Path(__file__).resolve().parents[1] / "Ubuntu"
    view = WebKit2.WebView()
    bridge = view.get_user_content_manager()
    bridge.register_script_message_handler("acc")
    messages = []

    def received(_, message):
        data = json.loads(message.get_js_value().to_string())
        messages.append(data)
        if data["action"] == "test":
            Gtk.main_quit()

    bridge.connect("script-message-received::acc", received)
    html = (root / "desk.html").read_text()
    for tag, name in [("@@CSS", "desk.css"), ("@@JS", "desk.js"), ("@@DEVELOPMENT", "development.js")]:
        html = html.replace(tag, (root / name).read_text())
    probe = r"""<script>
    try {
      S={settings:{},modes:{},cards:{},busy:[],roles:{},ocChains:true};
      const sample=node('div');
      document.body.append(sample);
      key='sample';
      const proof={id:'a'.repeat(32),project:'demo',reviewer:'b'.repeat(64),verdict:'ACCEPT',commit:'c'.repeat(40),
        sessions:[{id:'one',role:'project-scout',state:'completed',report:'Раздел найден.\n\nПодробный анализ.'},
                  {id:'two',role:'code-builder',state:'completed',report:'Изменил памятку.'},
                  {id:'b'.repeat(64),role:'independent-qa',state:'completed',report:'ACCEPT\nDiff matches the request.\nDiff lines: 1-3'}]};
      S.cards[key]={events:[{ocProof:proof}]};
      function show(job,answer){
        sample.replaceChildren();
        ocChat(sample,job,answer);
        return sample.innerText
      }
      const live=show({body:{parameters:{codex_project:'demo'}},sessions:[
        proof.sessions[0],{id:'two',role:'code-builder',state:'running',report:'Устаревший отчёт'}]});
      if(!live.includes('Раздел найден')||!live.includes('Разработчик')||live.includes('Устаревший'))throw Error('live activity');
      const done=show(proof,'Служебная квитанция');
      if(!done.includes('Изменил памятку')||!done.includes('соответствуют заданию')||
         !done.includes('Продолжить правки')||done.includes(proof.id)||done.includes('Служебная квитанция'))
         throw Error('write summary');
      sample.querySelector('.ocExcerpt').open=true;
      if(!sample.innerText.includes('Подробный анализ'))throw Error('missing original');
      const denied=show({...proof,verdict:'BLOCK'});
      if(denied.includes('Продолжить правки')||denied.includes('соответствуют заданию')||
          !denied.includes('отклонил'))throw Error('receipt takes precedence');
      S.reportNotes={'Test not run.':'Тест не запускался.'};
      const saved={role:'project-scout',state:'completed',report:'Test not run.'};
      if(!show({sessions:[saved]}).includes('Тест не запускался.'))throw Error('missing Russian note');
      sample.querySelector('.ocExcerpt').open=true;
      if(!sample.innerText.includes(saved.report)||!sample.innerText.includes('Тест не запускался.'))throw Error('original lost');
      sample.replaceChildren();
      ocSessions(sample,{sessions:[{...saved,id:'test',model:'test'}]});
      sample.querySelector('.ocSession').open=true;
      if(!sample.innerText.includes('Тест не запускался.')||!sample.innerText.includes(saved.report))throw Error('role tab');
      if(show({sessions:[{...saved,report:'Test not run. Updated.'}]}).includes('Тест не запускался.'))throw Error('stale note');
      if(!show({reason:'Нет подтверждения',reports:{'code-builder':'Сохранён отчёт'}}).includes('Сохранён отчёт'))
         throw Error('failure report');
      const read=show({completed:2,children:2,sessions:[{role:'chief-reviewer',state:'completed',report:'Итог чтения'}]},'Итог чтения');
      if(read.split('Итог чтения').length!==2)throw Error('duplicate read result');
      sample.remove();
      key=undefined;S={settings:{allModes:true},modes:{opencode:'OpenCode'},cards:{},
        ocModels:{'gpt-6.1-terra':'claude-review'},ocCatalog:{engineers:['gpt-6.1-terra'],reviewers:['claude-review']},
        codexModels:{'gpt-6.1-terra':{name:'Terra',efforts:[]}},claudeModels:{'claude-review':{name:'Sonnet',efforts:[]}}};
      const foot=node("div");
      document.body.append(foot);
      for (const mode of ["opencode","auto","peerReview","webGPT"]) {
        foot.replaceChildren();
        modeControls({mode,roles:[],ocWrite:true},foot);
        if (!foot.querySelector('.allModes:not([open]) #replyMode')) throw Error("picker missing");
        if (mode==='opencode' && foot.querySelector('.goalRow #ocAction')?.value!=='write')
          throw Error('access hidden');
        if(mode==='opencode'&&(!foot.querySelector('.allModes>summary').textContent.includes('Terra → Sonnet')||
           !foot.querySelector('.allModes #ocReviewer')||!foot.querySelector('.allModes #ocModel')))throw Error('hidden model choice');
        if (mode==='peerReview' && !foot.querySelector('.goalRow .aiSettings'))
          throw Error('roles hidden');
      }
      const more=foot.querySelector(".allModes");
      more.addEventListener("toggle",()=>{
        foot.replaceChildren();
        modeControls({mode:"auto",roles:[]},foot);
        post("test",{open:foot.querySelector(".allModes").open})
      },{once:true});
      more.open=true;
    } catch (e) {post("test",{error:String(e)})}
    </script>"""
    view.load_html(html.replace("</body>", probe + "</body>"), None)
    GLib.timeout_add_seconds(12, Gtk.main_quit)
    Gtk.main()
    assert messages and messages[-1].get("open") is True, messages
    assert any(m["action"] == "prefs" and m.get("modePanel") is True for m in messages)
    assert not any(m["action"] in ("development", "start", "ocConfirm") for m in messages)


if __name__ == "__main__":
    main()
