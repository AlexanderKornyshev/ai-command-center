'use strict';
const $=id=>document.getElementById(id);
const DEV='Разработка', EDIT='Редакция', CL='Claude Code';
const stages={inbox:['Разобрать','▤','muted'],ready:['Очередь','◷','violet'],active:['В работе','◈','a'],review:['На проверке','◎','amber'],done:['Готово','✓','green']};
const tabs=['Чат','Задание','Файл','Роли','История'];
let S,pid,key,group,filter='all',star=false,tab=0,timer,dirty,toastTimer,quota,asof;
const card=()=>S.cards[key],style=a=>a===DEV?'dev':'edit';
const post=(action,data={})=>window.webkit.messageHandlers.acc.postMessage(JSON.stringify({action,key,...data}));
function node(tag,cls='',text=''){
 const n=document.createElement(tag); n.className=cls;n.textContent=text;return n;
}
function btn(text,action,cls='',hint=''){
 const b=node('button',cls,text);b.onclick=action;b.title=hint;return b;
}
function row(...items){const r=node('div','line');r.append(...items);return r}
function select(options,value,action,title){
 const el=node('select');for(const [k,t] of Object.entries(options))el.add(new Option(t,k));
 el.value=value;el.onchange=()=>action(el.value);el.title=title;return el;
}
function avatar(a){const img=node('img','avatar');img.src=S.images[a];img.alt='';return img}
function notice(t){$('toast').hidden=false;$('toast').textContent=t;clearTimeout(toastTimer);toastTimer=setTimeout(()=>$('toast').hidden=true,4200)}
function flush(){clearTimeout(timer);if(dirty){post('edit',{key:dirty,draft:S.cards[dirty].draft});dirty=null}}
function edit(changes,k=key){flush();Object.assign(S.cards[k],changes);post('edit',{key:k,...changes})}
function prefs(changes){Object.assign(S.settings,changes);post('prefs',changes)}
function caption(t){return node('div','caption line',t)}
function title(c){return c.title||((c.draft||c.text||'Новое задание').trim().split('\n')[0].slice(0,100))||'Новое задание'}
function ref(k){if(S.cards[k].ref)return S.cards[k].ref;const id=k.slice(5);return 'ЗД-'+({sequence:'001',parallel:'002',peer:'003',template0:'004',template1:'005'}[id]||id.slice(-5).toUpperCase())}
function allTurns(c){return [...(c.turns||[]),c]}
function answers(c){return c.events.filter(e=>e.answer!==undefined)}
function file(c){return c.events.find(e=>e.content)?.content}
function format(n){return n.toLocaleString('ru-RU')}
function duration(t){return Math.floor(t/60)+':'+String(Math.floor(t%60)).padStart(2,'0')}
function metrics(c){
 const m=answers(c).map(e=>e.metrics).filter(x=>x&&x.input!==undefined);
 return [c.elapsed!=null?'◷ '+duration(c.elapsed):'',m.length?'Токены '+format(m.reduce((v,x)=>v+x.input+x.output,0)):''].filter(Boolean).join('   ·   ');
}
function projectCards(){return Object.entries(S.cards).filter(([,c])=>c.project===pid).sort((a,b)=>b[1].date.localeCompare(a[1].date))}
function shown(){
 const q=$('search').value.trim().toLowerCase();
 return projectCards().filter(([k,c])=>Boolean(c.archive)===(filter==='archive') &&
  (filter!=='review'||c.stage==='review')&&(!group||group===c.area)&&(!star||c.star)&&
  (!q||[ref(k),title(c),c.text,c.draft].join(' ').toLowerCase().includes(q)));
}
function pick(k){
 flush();key=k;tab=0;prefs({selected:k||'',project:pid});draw();details();
}
function resetFilters(){
 group=null;star=false;filter='all';$('search').value='';
}
function changeProject(p){flush();pid=p;resetFilters();pick(shown()[0]?.[0])}
function narrow(f,g){
 filter=f;group=g;
 if(!shown().some(([k])=>k===key))pick(shown()[0]?.[0]);else draw()
}
function addChat(){
 const d=modal('Добавить редакционный чат');
 const t=node('input'),u=node('input');t.type=u.type='text';
 t.placeholder='Название';u.placeholder='Прямая ссылка ChatGPT или Codex';
 d.append(t,u,btn('Добавить',()=>{post('chat',{title:t.value,link:u.value});d.close()},'primary'));t.focus()
}
function queueTask(k){
 if(!S.cards[k].draft?.trim()){notice('Введите поручение. Затем отправьте его в очередь.');pick(k);return}
 const d=modal('Отправить задачу в очередь?');
 d.append(node('p','','Задание начнётся автоматически при наличии свободного места. Текст получат выбранные провайдеры.'),
  row(btn('Отмена',()=>{d.close();details()}),btn('Отправить',()=>{d.close();post('start',{key:k})},'primary')))
}
function create(stage='inbox'){
 flush();
 const add=area=>post('new',{area,pid,stage});
 if(group)return add(group);
 const d=modal('Выберите направление');
 for(const a of [DEV,EDIT]){
  const b=btn('',()=>{d.close();add(a)},'nav '+style(a));
  b.append(avatar(a),node('strong','',a));d.append(b);
 }
}
function modal(t){
 flush();const d=$('modal');if(d.open)d.close();d.replaceChildren(row(node('h2','grow',t),btn('×',()=>d.close(),'bare','Закрыть')));d.showModal();return d;
}
function nameBox(t,value,action){
 const d=modal(t),i=node('input');i.type='text';i.value=value;i.maxLength=100;
 function ok(){if(i.value.trim()){d.close();action(i.value.trim())}}
 d.append(i,row(btn('Сохранить',ok,'primary')));d.lastChild.classList.add('foot');
 i.onkeydown=e=>{if(e.key==='Enter')ok()};i.select();i.focus()
}
function statistics(){
 const d=modal('Статистика проекта'),cards=projectCards().map(x=>x[1]),turns=cards.flatMap(allTurns);
 d.append(node('p','muted','Карточек с учётом архива — '+cards.length));
 for(const engine of ['Codex',CL]){
  const ev=turns.flatMap(answers).filter(e=>e.engine===engine);
  const ms=ev.map(e=>e.metrics).filter(m=>m&&m.input!==undefined);
  const block=node('div','stat');block.append(node('h3','',engine),node('p','','Ответов — '+ev.length));
  if(ms.length)block.append(node('p','','Входящих токенов — '+format(ms.reduce((a,m)=>a+m.input,0))+' · исходящих — '+format(ms.reduce((a,m)=>a+m.output,0))));
  block.append(node('small','','Расход известен для '+ms.length+' из '+ev.length+' ответов.'));
  d.append(block)
 }
 d.append(node('small','','Вход включает кэш. Для старых записей неизвестный расход не оценивается.'))
}
function navBtn(icon,t,action,selected=false,num=null){
 const el=btn('',action,'nav '+(selected?'selected':''));el.append(node('i','',icon),node('span','grow cut',t));if(num!=null)el.append(node('small','',num));return el;
}
function draw(){
 const list=projectCards(),items=list.filter(([,c])=>!c.archive),nav=$('nav');
 $('project').textContent=S.settings.projects[pid];$('project').title='Переименовать проект';
 $('counts').textContent='Направлений  2     /     Ролей  7     /     Задач  '+items.length;
 $('starred').textContent=star?'★':'☆';$('starred').classList.toggle('on',star);
 const projects=caption('Проекты');projects.append(btn('＋',()=>nameBox('Новый проект','',name=>post('project',{name})),'','Добавить проект'));
 nav.replaceChildren(navBtn('▥','Статистика',statistics),navBtn('▤','Архив задач',()=>narrow('archive',null),filter==='archive',list.length-items.length),projects);
 for(const [id,t] of Object.entries(S.settings.projects))nav.append(navBtn('▱',t,()=>changeProject(id),pid===id));
 nav.append(navBtn('＋','Добавить чат',addChat),caption('В проекте'),navBtn('⊞','Все задачи',()=>{resetFilters();narrow('all',null)},filter==='all'&&!group,items.length),
  navBtn('◎','На проверке',()=>narrow('review',null),filter==='review',items.filter(([,c])=>c.stage==='review').length),caption('Направления'));
 $('teams').replaceChildren();
 for(const a of [DEV,EDIT]){
  const choose=()=>narrow('all',group===a?null:a);
  const side=btn('',choose,'nav '+style(a)+(group===a?' selected':''));side.append(avatar(a),node('span','',a));nav.append(side);
  const pool=items.filter(([,c])=>c.area===a),busy=pool.filter(([k])=>S.busy.includes(k)).length;
  const team=btn('',choose,'team '+style(a)+(group===a?' selected':''));
  team.append(row(avatar(a),node('span','grow'),node('span','pill',busy?'● Запусков '+busy:'Нет запусков')),node('strong','',a),
    row(node('small','grow cut sub',a===DEV?'Код и проверка качества':'Исследование и факты'),node('small','','Задач  '+pool.length)));
  $('teams').append(team)
 }
 const board=$('board'),scroll={};for(const p of board.querySelectorAll('.pile'))scroll[p.id]=p.scrollTop;
 board.replaceChildren();
 $('boardname').textContent=filter==='archive'?'Архив задач':filter==='review'?'На проверке':'Доска задач';
 const cards=shown();
 for(const id of (filter==='all'?Object.keys(stages):[filter])){
  const rows=cards.filter(([,c])=>id==='archive'||c.stage===id),[name,symbol,tone]=stages[id]||['Архив','▤','muted'];
  const lane=node('div','lane'+(filter==='all'?'':' single'));lane.style.setProperty('--stage','var(--'+tone+')');
  const header=row(node('span','',symbol),node('span','cut',name),node('small','grow',rows.length));header.classList.add('lane-title');
  if(id==='inbox')header.append(btn('＋',()=>create(id),'bare','Добавить задачу'));
  const pile=node('div','pile');pile.id='pile-'+id;
  if(id!=='active'&&id!=='archive'){
   lane.ondragover=e=>e.preventDefault();lane.ondrop=e=>{e.preventDefault();const k=e.dataTransfer.getData('text/plain');if(S.cards[k]&&!S.busy.includes(k)){if(id==="ready")queueTask(k);else{edit({stage:id},k);pick(k)}}}
  }
  for(const [k,c] of rows){
   const b=btn('',()=>pick(k),'tile '+style(c.area)+(k===key?' selected':'')+(S.busy.includes(k)?' live':''));
   b.draggable=!S.busy.includes(k);b.ondragstart=e=>e.dataTransfer.setData('text/plain',k);
   b.append(row(node('span','ref grow',ref(k)),node('span','muted',c.star?'★':'↗')),node('b','',title(c)),row(avatar(c.area),node('span','pill cut',c.area)));
   if(metrics(c))b.append(node('small','',metrics(c)));
   if(S.busy.includes(k)||/^Ошибка/.test(c.status))b.append(node('small','',c.status));
   pile.append(b)
  }
  if(!rows.length)pile.append(node('div','empty',({inbox:'Добавьте задачу',ready:'Нет ожидающих задач',active:'Нет активных задач'})[id]||'Задач нет'));
  lane.append(header,pile);board.append(lane);pile.scrollTop=scroll[pile.id]||0
 }
}
function renderLimits(){
 const el=$('limits');el.replaceChildren();
 for(const name of ['Codex',CL]){
  el.append(node('div','provider',name));
  if(!quota?.[name]?.length){el.append(node('small','',quota?'Данные недоступны':'Загружаем…'));continue}
  for(const w of quota[name]){
   const line=node('div','quota'),meter=node('div','meter'),bar=node('div');
   bar.style.width=w.remaining+'%';bar.style.background=w.remaining<15?'var(--amber)':name===CL?'var(--violet)':'var(--a)';
   meter.append(bar);let desc='Сброс не указан';
   if(w.reset){
    const diff=Math.ceil((w.reset-Date.now()/1000)/60),h=Math.floor(diff/60);
    desc=diff<=0?'Пора обновить':('До сброса '+(h>=24?Math.floor(h/24)+' д '+h%24+' ч':(h?h+' ч ':'')+diff%60+' мин'));
    line.title='Сброс '+new Date(w.reset*1000).toLocaleString('ru-RU')
   }
   line.append(row(node('span','grow',w.label),node('b','',format(w.remaining)+'%')),meter,node('small','',desc));el.append(line)
  }
 }
 $('time').textContent=asof?'Запрос в '+new Date(asof*1000).toLocaleTimeString('ru-RU'):'';
}
function prose(text){
 const el=node('div','prose');
 // Render trusted formatting only. Material and model output stay text nodes.
 for(const [n,part] of String(text).split('\x60\x60\x60').entries()){
  if(n%2){el.append(node('pre','',part.replace(/^[\w+-]*\n/,'').trimEnd()));continue}
  for(const chunk of part.split(/(\*\*[^*\n]+\*\*|\x60[^\x60\n]+\x60)/g)){
   if(chunk.startsWith('**')&&chunk.endsWith('**'))el.append(node('strong','',chunk.slice(2,-2)));
   else if(chunk.startsWith('\x60')&&chunk.endsWith('\x60'))el.append(node('code','',chunk.slice(1,-1)));
   else el.append(document.createTextNode(chunk))
  }
 }
 return el;
}
function message(parent,c,text,name,meta,user=false){
 const msg=node('div','message '+(user?'user':'reply '+style(c.area))),head=node('div','meta');
 if(!user)head.append(avatar(c.area));
 head.append(node('b','',name),node('small','',meta));msg.append(head,prose(text));parent.append(msg);
}
function content(c){
 const el=$('content');el.replaceChildren();
 if(tab===0){
  if(c.link){
   const panel=node('div','stat'),gh=c.link.startsWith('https://github.com/');
   panel.append(node('b','accent',gh?'GitHub'+(c.source_state==='closed'?' · закрыта':''):'Редакционный чат'),
    node('p','',c.source_title||title(c)),btn('Открыть оригинал ↗',()=>post('origin'),'bare accent'));
   if(gh&&!S.busy.includes(key)&&!c.archive)panel.append(btn('Вставить описание',()=>{flush();post('body')},'bare accent'));
   panel.append(node('p','muted','При запуске передаются тема и ваше поручение. Добавьте необходимые материалы из оригинала.'));
   el.append(panel);
  }
  if(c.mac)message(el,c,c.mac,'Ответ Mac','Последний результат');
  for(const t of allTurns(c)){
   if(t.text&&t.status!=='Черновик')message(el,c,t.text,'Вы',t.date,true);
   for(const e of answers(t))message(el,c,e.answer,e.engine,e.metrics?.models?.[0]||c.area)
  }
  if(!el.childNodes.length){
   el.append(node('div','empty','Напишите поручение внизу или добавьте текст из файла. Можно начать с примера.'))
  }
 }else if(tab===1)el.append(prose(c.original||c.text||c.draft||'Поручение ещё не задано.'));
 else if(tab===2){
  for(const t of allTurns(c).reverse())if(file(t))el.append(row(node('small','grow',t.date),btn('Сохранить версию…',()=>post('save',{text:file(t)}))),node('pre','',file(t)));
  if(!el.childNodes.length)el.append(prose('Выберите режим «Новая версия файла». Здесь появится полный текст от Codex. Перед сохранением прочитайте рецензию Claude в чате.'))
 }else if(tab===3){
  for(const t of allTurns(c).reverse())for(const e of answers(t))if(e.receipt){
   for(const [tid,r] of Object.entries(e.receipt.roles))message(el,c,e.receipt.results[tid],S.roles[r][0],tid)
  }
  if(!el.childNodes.length)el.append(prose('Здесь появятся отдельные ответы после проверки событий дочерних задач Claude.'))
 }else{
  for(const t of allTurns(c).reverse()){
   el.append(node('h3','',t.status),node('small','',t.date+'   '+metrics(t)));
   for(const e of t.events){
    const x=node('div','stat'),time=e.at?new Date(e.at*1000).toLocaleTimeString('ru-RU'):'';
    x.append(node('div','', [time,e.engine,e.kind,S.roles[e.role]?.[0]].filter(Boolean).join(' · ')),node('small','',e.task||e.session||''));
    if(e.metrics?.input!=null)x.append(node('p','muted','Вход '+format(e.metrics.input)+' · выход '+format(e.metrics.output)));
    el.append(x)
   }
  }
 }
}
function rolesBox(c){
 const d=modal('Роли Claude'),checked=new Set(c.roles);
 for(const [id,[name,desc]] of Object.entries(S.roles)){
  const b=node('input');b.type='checkbox';b.checked=checked.has(id);b.onchange=()=>b.checked?checked.add(id):checked.delete(id);
  const l=node('label','stat'),txt=node('div');txt.append(node('b','',name),node('small','',desc));l.append(b,txt);d.append(l)
 }
 d.append(row(btn('Применить',()=>{edit({roles:Array.from(checked)});d.close();details()},'primary')))
}
function more(c){
 const d=modal('Настройки задачи');
 d.append(node('p','muted','Направление и проект'),row(select({[DEV]:DEV,[EDIT]:EDIT},c.area,area=>{
  edit({area,roles:S.defaults[area]});d.close();resetFilters();pick(key)},'Направление'),
  select(S.settings.projects,pid,project=>{edit({project});pid=project;d.close();resetFilters();pick(key)},'Проект')));
 const buttons=row(btn('Переименовать',rename),btn(c.archive?'Вернуть на доску':'В архив',()=>{
  edit({archive:!c.archive});d.close();narrow(filter,group)
 }),btn('Удалить',()=>{d.close();post('delete')},'danger'));
 buttons.classList.add('foot');d.append(buttons);
}
function rename(){nameBox('Название задачи',title(card()),title=>{edit({title});draw();details()})}
function draft(t){
 const c=card();c.draft=t;dirty=key;clearTimeout(timer);
 timer=setTimeout(()=>{flush();if(!c.title){draw();$('current-title').textContent=title(c)}},350)
}
function appendText(t){
 const input=$('input');
 input.value+=t;draft(input.value);input.focus();
}
function details(){
 const el=$('details'),c=card();
 el.replaceChildren();
 if(!c){const e=node('div','empty');e.append(node('h2','','Выберите задачу'),node('p','','Или создайте новую в этом проекте.'),btn('＋ Новая задача',()=>create(),'primary'));el.append(e);return}
 const live=S.busy.includes(key),area=c.area;
 const top=row(avatar(area),node('b','',area),node('span','ref grow',ref(key)));
 if(c.link)top.append(btn('Источник ↗',()=>post('origin'),'bare',c.link));
 if(live)top.append(node('b','accent',c.status));
 else{
  const opts=Object.fromEntries(Object.entries(stages).filter(([id])=>id!=='active').map(([id,[t,s]])=>[id,s+'  '+t]));
  top.append(select(opts,c.stage,stage=>{if(stage==='ready'){queueTask(key);details()}else{edit({stage});narrow(filter,group)}},'Изменить этап'),btn(c.star?'★':'☆',()=>{edit({star:!c.star});details();narrow(filter,group)},'bare','Избранное'),btn('•••',()=>more(c),'','Настройки задачи'))
 }
 const t=node('h1','',title(c));t.id='current-title';t.title='Нажмите, чтобы переименовать';if(!live)t.onclick=rename;
 const nav=node('div');nav.id='tabs';
 tabs.forEach((name,i)=>nav.append(btn(name,()=>{flush();tab=i;details()},i===tab?'selected':'')));
 const body=node('div');body.id='content';
 const foot=node('div','composer');
 el.append(top,t,nav,body,foot);content(c);
 const state=row(node('small','grow',c.status),node('small','',metrics(c)));
 state.lastChild.id='clock';foot.append(state);
 if(live){
  const ev=c.events[c.events.length-1];
  foot.append(row(node('b','accent grow',ev?[ev.engine,ev.kind,S.roles[ev.role]?.[0]].filter(Boolean).join(' · '):c.stage==='ready'?'Начнётся автоматически':'Открываю сеанс…'),
   btn(c.stage==='ready'?'Снять с очереди':'Остановить',e=>{post('stop');e.target.disabled=true},'danger')));
  tick();return;
 }
 if(c.archive){foot.append(btn('Вернуть на доску',()=>{edit({archive:false});resetFilters();pick(key)}));return}
 const mode=select(S.modes,c.mode,mode=>{
  const change={mode};if(mode==='peerReview')change.roles=[area===DEV?'independent-qa':'fact-checker'];
  else if(c.mode==='peerReview')change.roles=S.defaults[area];
  edit(change);details()
 },'Режим работы');
 const config=row(node('small','','Режим'),mode);
 if(c.mode==='auto')config.append(node('small','','Без дочерних ролей'));
 else if(c.mode!=='codex')config.append(btn('Роли · '+c.roles.length,()=>rolesBox(c)));
 const models=row();
 if(c.mode!=='codex')models.append(node('small','','Claude'),select({sonnet:'Sonnet',opus:'Opus',haiku:'Haiku'},c.model||'sonnet',model=>edit({model}),'Модель Claude'));
 if(c.mode!=='claude')models.append(node('small','','Усилие Codex'),select({'':'По умолчанию',low:'Низкое',medium:'Среднее',high:'Высокое'},c.effort||'',effort=>edit({effort}),'Глубина рассуждения'));
 const input=node('textarea');input.id='input';input.value=c.draft||'';input.placeholder=c.events.length?'Продолжить задачу…':'Напишите поручение…';
 input.oninput=()=>draft(input.value);
 const shortcuts=row(btn('＋ Файл',()=>{flush();post('attach')},'','Вставить содержимое текстового файла'));
 if(c.events.length){
  shortcuts.append(btn('Проверить',()=>appendText('Проверь предыдущий ответ и укажи ошибки. ')),btn('Уточнить',()=>appendText('Уточни предыдущий ответ. ')));
 }else shortcuts.append(btn('Пример',()=>appendText(S.examples[area])));
 shortcuts.append(node('span','grow'),btn('Сохранить…',()=>{
  const selected=String(window.getSelection()||'');
  post('save',{text:selected||(tab===2?file(c):!c.events.length&&tab===0?input.value:body.innerText)||input.value})
 },'','Сохранить выделение или содержимое вкладки в новый файл'));
 const run=btn(S.busy.length>=2?'В очередь':'Выполнить поручение',()=>{flush();tab=0;post('start')},'primary','Ctrl + Enter');
 input.onkeydown=e=>{if(e.ctrlKey&&e.key==='Enter')run.click()};
 const note=node('small','grow','Текст уйдёт провайдерам. До двух задач одновременно.');
 note.title='При повторном запуске передаются исходное задание, последний обмен и новое поручение. Внешние ссылки и программы не открываются.';
 foot.append(config,models,input,shortcuts,row(note,run));
 if(tab===0&&c.turns?.length)body.scrollTop=body.scrollHeight;
}
function tick(){if(key&&S.busy.includes(key)&&$('clock'))$('clock').textContent='◷ '+duration(Date.now()/1000-card().started)}
function theme(){document.documentElement.classList.toggle('light',S.settings.theme==='light')}
function width(n){document.documentElement.style.setProperty('--width',Math.max(32,Math.min(n,52))+'%')}
function receive(x){
 if(x.event==='init'){
  S=x;pid=S.settings.project||'home';theme();width(S.settings.width||44);
  const rows=shown();pick(rows.some(([k])=>k===S.settings.selected)?S.settings.selected:rows[0]?.[0]);renderLimits()
 }else if(x.event==='limits'){quota=x.limits;asof=x.asof;$('refresh').disabled=false;renderLimits()}
 else if(x.event==='loading'){$('refresh').disabled=true;$('time').textContent='Обновляем…'}
 else if(x.event==='notice')notice(x.text);
 else if(x.event==='projects'){S.settings.projects=x.projects;changeProject(x.pid)}
 else if(x.event==='card'){
  const was=S.busy;S.cards[x.key]=x.card;S.busy=x.busy;
  if(x.select){pid=x.card.project;resetFilters();pick(x.key);$('input')?.focus()}
  else{draw();if(key===x.key||was.length!==S.busy.length)details()}
 }else if(x.event==='deleted'){delete S.cards[x.key];pick(shown()[0]?.[0])}
 else if(x.event==='sync'||x.event==='sources')$(x.event).textContent=x.state;
 else if(x.event==='changed'){
  flush();S.settings.projects=x.projects;
  for(const [k,c] of Object.entries(x.cards)){
   if(S.cards[k]?.draft!==undefined)c.draft=S.cards[k].draft;
   S.cards[k]=c
  }
  if(!card()||card().project!==pid||!!card().archive!==(filter==='archive'))pick(shown()[0]?.[0]);
  else{draw();if(x.cards[key])details()}
 }
 else if(x.event==='attached'){
  if(x.key===key&&$('input'))appendText(x.text);
  else notice('Перейдите к исходной карточке и повторите добавление.')
 }
 else if(x.event==='close'){flush();post('closed')}
}
$('create').onclick=()=>create();
$('project').onclick=()=>nameBox('Название проекта',S.settings.projects[pid],name=>post('project',{pid,name}));
$('starred').onclick=()=>{star=!star;narrow(filter,group)};
$('theme').onclick=()=>{prefs({theme:S.settings.theme==='light'?'dark':'light'});theme()};
$('search').oninput=()=>narrow(filter,group);
$('update').onclick=()=>{flush();post('sync')};
$('refresh').onclick=()=>post('limits');
$('split').onpointerdown=e=>$('split').setPointerCapture(e.pointerId);
$('split').onpointermove=e=>{if($('split').hasPointerCapture(e.pointerId))width(100*(1-e.clientX/innerWidth))};
$('split').onpointerup=e=>prefs({width:100*(1-e.clientX/innerWidth)});
setInterval(tick,1000);setInterval(renderLimits,30000);post('init');
