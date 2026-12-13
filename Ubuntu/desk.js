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
function projectLabel(name){
 const label=S.projectLabels?.[name];
 return typeof label==='string'&&label.trim()?label:name
}
function developmentProjects(boards,open){
 const d=modal('Проекты разработки');
 const search=node('input');search.type='text';search.placeholder='Название или репозиторий';
 const list=node('div'),empty=node('p','muted','Проект не найден');
 const rows=boards.map(([id,name])=>{
  const label=projectLabel(name),b=navBtn('▱',label,()=>{d.close();open(id)},id===pid);
  if(label!==name)b.append(node('small','',name));
  b.title=name;list.append(b);return [b,(label+' '+name).toLowerCase()]
 });
 search.oninput=()=>{
  const q=search.value.trim().toLowerCase();
  for(const [b,t] of rows)b.hidden=!t.includes(q);
  empty.hidden=rows.some(([b])=>!b.hidden)
 };
 search.onkeydown=e=>{
  const visible=rows.filter(([b])=>!b.hidden);
  if(e.key==='Enter'&&visible.length===1)visible[0][0].click()
 };
 empty.hidden=true;d.append(search,list,empty);search.focus()
}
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
let activeRead,readId=0;
function sourceURLs(text){
 const urls=new Set();
 // Only the current message, never URLs found inside attachments or fetched articles.
 const body=text.split('\nОписание из GitHub (материал)\n')[0];
 for(const [i,chunk] of body.split(/\x60\x60\x60/).entries()){
  if(i%2)continue;
  parts(chunk.replace(/\x60[^\x60\n]+\x60/g,' '),()=>{},u=>urls.add(u.href))
 }
 return [...urls]
}
function ocPreview(x){
 const write=x.p.codex_read_only===false;
 if(write&&!x.dest?.repo){notice('Не подтверждён адрес публикации.');return}
 const d=modal(write?'OpenCode · изменить файлы':'OpenCode · только чтение');
 const pre=node('pre','',x.p.codex_task);pre.style.cssText='max-height:22vh;overflow:auto';
 const consent=node('input');consent.type='checkbox';consent.id='ocPermit';
 const publish=node('input');publish.type='checkbox';publish.id='ocPublish';
 const l=node('label','stat');l.append(consent,node('span','','Разрешаю один запуск с возможной оплатой API, включая Anthropic. Сумма заранее неизвестна.'));
 const jev=node('input');jev.type='checkbox';jev.id='ocJev';
 const trusted=S.settings.ocTrust||[],project=x.p.codex_project;
 if(!write&&trusted.includes(project))consent.checked=true;
 const remember=node('input');remember.type='checkbox';remember.checked=trusted.includes(project);
 const cap=x.limits?.maxCalls;
 const budget=node('input');budget.type='text';budget.inputMode='numeric';
 const supported=!x.resume&&Number.isInteger(cap)&&cap>0;
 const validBudget=()=>!supported||budget.value===''||(/^[1-9][0-9]*$/.test(budget.value)&&Number(budget.value)<=cap);
 const allowed=()=>consent.checked&&(!write||publish.checked)&&validBudget();
 const launch=btn(write?'Запустить с публикацией':'Запустить один раз',()=>{
  if(!allowed()||launch.disabled)return;
  if(!write&&remember.checked!==trusted.includes(project)){
   S.settings.ocTrust=remember.checked?[...trusted,project]:trusted.filter(v=>v!==project);post('prefs',{ocTrust:S.settings.ocTrust})
  }
  launch.disabled=true;d.close();post(x.resume?'ocConfirm':'ocStart',{key:x.key,token:x.token,publish:write?x.dest.repo:null,jev:jev.checked,maxCalls:supported&&budget.value?Number(budget.value):undefined})
 },'primary');launch.disabled=!allowed();consent.onchange=publish.onchange=()=>launch.disabled=!allowed();
 d.append(node('b','accent',x.p.codex_project+' · Ubuntu · '+x.p.codex_model+' · ревью '+(x.qa||'claude-sonnet-5-5')),
 node('p','',write?'Команда изучит проект, изменит файлы в отдельной копии и проверит правки.'+(x.after?'':' За основу берётся ветка '+x.dest.base+' на GitHub, без локальных правок.'):'Команда изучит проект и проверит ответ. Файлы не изменятся.'),
 node('small','','Весь запрос · '+format(new TextEncoder().encode(x.p.codex_task).length)+' из '+format(x.limits?.taskBytes||S.ocLimits?.taskBytes||6000)+' байт'),pre);
 if(x.omitted)d.append(node('p','amber','История сокращена на '+format(x.omitted)+' байт. Проверьте текст выше.'));
 if(x.referred)d.append(node('p','amber','Фрагменты исходников не поместились и переданы ссылкой на файл и строки: '+x.referred+'. Команда прочитает их в репозитории.'));
 const est=ocEstimate(project,write);
 if(supported){
  const field=node('label','stat'),hint=node('small','muted');
  budget.placeholder='1–'+cap;budget.style.width='7em';
  field.append(node('span','','Максимум вызовов Anthropic'),budget);
  const validate=()=>{
   hint.textContent=validBudget()?'Пустое поле сохраняет обычные лимиты. Введённый предел включает служебные вызовы и может остановить ревью. Оценка учитывает только основные вызовы.':'Введите целое число от 1 до '+cap+' или оставьте поле пустым.';
   hint.className=validBudget()?'muted':'amber';launch.disabled=!allowed()
  };
  budget.oninput=validate;validate();d.append(field,hint)
 }else if(x.resume&&x.p.opencode_max_calls){
  d.append(node('small','','Максимум вызовов Anthropic · '+x.p.opencode_max_calls))
 }
 d.append(node('small','muted',est?'Оценка по прошлым заданиям ('+est.n+') в '+project+': обычно '+est.median+' вызовов Anthropic, максимум '+est.max+'. Точную сумму смотрите у провайдера.':'Оценки пока нет: в этом проекте ещё не было заданий с данными о вызовах.'));
 if(write){
  const permission=node('label','stat');
  permission.append(publish,node('span','','Разрешаю изменить файлы и автоматически опубликовать новую ветку в github.com/'+x.dest.repo+'. Публикация возможна и при замечаниях проверяющего. Слияния не будет.'));
  if(x.after)d.append(node('p','accent','Этот шаг начнётся только после ACCEPT задания '+x.after+'. За основу берётся принятый коммит предыдущего шага.'))
  d.append(permission)
 }
 if(x.specialists===true){
  const services=node('fieldset','ocServices');
  services.append(node('legend','','Дополнительно · только для этого задания'));
  const label=node('label'),text=node('span');
  text.append(node('b','','Разрешить Chief обратиться к Jev'),
   node('small','','Chief сам выбирает субагентов. С галочкой он может один раз спросить совета у Jev. Тогда TypeSafe получит весь запрос выше, включая материалы. Возможна оплата. Без галочки запрос в TypeSafe не уйдёт. После перезапуска контроллера разрешение утратит силу.'));
  label.append(jev,text);services.append(label);
  services.append(btn('Ключ Jev…',()=>post('ocKeys'),'bare accent'));
  d.append(services)
 }
 if(!write){
  const keep=node('label','stat');keep.append(remember,node('span','','Для чтения в проекте '+project+' сразу отмечать согласие'));d.append(keep)
 }
 d.append(l,row(btn('Назад',()=>d.close()),launch))
}
// Past Anthropic call counts from receipts on this desk. Display only, never a promise.
function ocEstimate(project,write){
 const calls=[];
 for(const c of Object.values(S.cards))for(const t of [...(c.turns||[]),c])for(const e of t.events||[]){
  const p=e.ocProof;if(p&&p.project===project&&typeof p.calls==='number'&&!!p.commit===write)calls.push(p.calls)
 }
 if(!calls.length)return null;
 calls.sort((a,b)=>a-b);
 return {n:calls.length,median:calls[Math.floor(calls.length/2)],max:calls.at(-1)}
}
function ocPending(c,foot){
 const o=c.oc,p=o.body.parameters;
 if(tab!==0&&tab!==3)ocSessions(foot,o,true);
 const info=node('details');info.append(node('summary','accent',p.codex_project+' · Ubuntu · '+(p.codex_read_only?'только чтение':'правки в отдельной ветке')),prose(p.codex_task));
 info.style.cssText='max-height:27vh;overflow:auto';
 info.append(node('small','','Job Manager · '+(o.id||o.body.idempotency_key)));
 foot.append(info);
 if(o.body.opencode_after)foot.append(node('small','accent','После ACCEPT задания '+o.body.opencode_after));
 if(o.error)foot.append(node('small','amber',o.error));
 const controls=row(btn('Обновить',()=>post('ocObserve')));
 if(o.id)controls.append(btn('Запросить отмену',()=>post('ocCancel'),'danger'));
 if(o.missing)controls.append(btn('Вернуться к черновику',()=>post('ocMissing')));
 if(o.state==='waiting_confirmation')controls.append(btn('Проверить и подтвердить',()=>ocPreview({key,p,qa:o.qa,dest:o.dest,after:o.body.opencode_after,resume:true,specialists:S.ocSpecialists,token:o.body.idempotency_key})));
 foot.append(controls)
}
const OC_STATE={running:'в работе',completed:'завершена',failed:'ошибка',interrupted:'прервана',unknown:'нет данных'};
function ocSessions(parent,p,live=false){
 const sessions=p.sessions||[],box=node('section','agents ocSessions');
 const active=sessions.filter(r=>r.state==='running').length;
 box.append(row(node('b','grow','Сессии OpenCode'),node('small','',sessions.length?'Всего '+sessions.length+(live?' · в работе '+active:''):'Job Manager')));
 if(p.jev_requested||p.jev){
  const msg={none:'без дополнительной роли',unavailable:'рекомендация недоступна',missing_key:'нет ключа TypeSafe'}[p.jev];
  box.append(node('small','', 'Jev · '+(msg||(p.jev?'рекомендована роль '+p.jev:live?'ведущий может запросить рекомендацию':'Нет подтверждённого ответа Jev'))))
 }
 if(!sessions.length)box.append(node('small','','Нет данных об отдельных сессиях и их моделях.'));
 const list=node('div','ocList');list.dataset.job=p.id||'';
 sessions.forEach((r,i)=>{
  const fold=node('details','ocSession '+r.state),head=node('summary'),info=node('div','ocInfo');
  fold.dataset.session=r.id;
  info.append(node('b','',r.role==='chief-reviewer'?'Ведущий':roleName(r.role)),node('small','',r.role+' · '+r.model));
  const status=node('div','ocState');
  status.append(node('b','',OC_STATE[r.state]),node('small','',r.report?'Отчёт':'Сведения'));
  head.append(node('span','ocNo',String(i+1)),info,status);
  fold.append(head,node('small','ocId','Хеш сессии · '+r.id));
  if(p.reviewer===r.id)fold.append(node('small','accent','Проверка коммита · '+verdictText(p.verdict)));
  if(r.report)roleReport(fold,r.report,sessionNote(r,p));
  else fold.append(node('small','','Отдельный отчёт не передан.'));
  list.append(fold)
 });
 for(const [role,text] of Object.entries(p.reports||{})){
  const item=node('details','stat');
  item.append(node('summary','accent','Отчёт без ID сессии · '+(OC_WORK[role]?.[0]||role)));
  roleReport(item,text);
  list.append(item)
 }
 if(list.childNodes.length)box.append(list);
 if(sessions.some(r=>r.report)||Object.keys(p.reports||{}).length)
  box.append(node('small','','Отчёты могут быть сокращены. Подтверждение результата выдаёт Job Manager отдельно.'));
 if(live&&p.error)box.append(node('small','amber','Обновление приостановлено. Показаны последние известные состояния.'));
 parent.append(box)
}
// The verdict comes from the receipt, never from a role's prose.
const VERDICTS={
 ACCEPT:['Проверяющий принял правки','Правки сохранены отдельно. Основная версия при этом не менялась.'],
 REPAIR:['Нужна доработка','Правки сохранены отдельно. Сначала разберите замечания проверяющего.'],
 BLOCK:['Проверяющий отклонил правки','Правки сохранены отдельно. Не переносите их в основную версию.']};
function verdictText(v){return VERDICTS[v]?VERDICTS[v][0]+' ('+v+')':'Нет вердикта'}
function verdictHint(v){return VERDICTS[v]?.[1]||'Результат проверки неизвестен. Сверьте сведения о задании.'}

// Show the actual reports already saved with this turn. Do not copy them into
// the next prompt, infer events from the role name, or start a new model call.
const OC_WORK={
 'chief-reviewer':['Ведущий','Координирует работу'],
 'project-scout':['Анализ проекта','Ищет нужные файлы и изучает их'],
 'research-analyst':['Исследование','Изучает материалы'],
 'fact-checker':['Проверка фактов','Сверяет факты'],
 'code-builder':['Разработчик','Работает над поручением'],
 'independent-qa':['Независимая проверка','Проверяет результат'],
 'release-auditor':['Проверка выпуска','Изучает готовность к выпуску']
};
function reportNote(text){
 const notes=S.reportNotes;
 return notes&&Object.hasOwn(notes,text.trim())?notes[text.trim()]:''
}
function sessionNote(r,p){
 if(r.role!=='independent-qa'||!r.id||p.reviewer!==r.id)return reportNote(r.report);
 return p.verdict==='ACCEPT'&&
  /^ACCEPT\s+Diff matches the request\.(?:\s+Diff lines: [\d ,–-]+)?$/.test(r.report.trim())
  ?'Изменения соответствуют заданию.':''
}
function roleReport(parent,text,note=reportNote(text)){
 if(note)parent.append(node('p','',note),node('small','','Оригинал отчёта'));
 parent.append(prose(text))
}
function ocWork(parent,p,live,answer){
 const rows=[...(p.sessions||[])];
 // Old reports identify a role but do not identify a particular session.
 for(const [role,report] of Object.entries(p.reports||{}))rows.push({role,report});
 const work=node('div','ocWork');
 for(const r of rows){
  const [name,doing]=OC_WORK[r.role]||[roleName(r.role),'В работе'];
  const report=(!r.state||r.state==='completed')&&r.report?.trim();
  if(!p.commit&&r.role==='chief-reviewer'&&report&&report===answer?.trim())continue;
  const text=report||({running:live?doing:'Итог не получен',completed:'Работа завершена, отчёт не передан',
   failed:'Ошибка при выполнении',interrupted:'Работа прервана'})[r.state]||'Итог не получен';
  const step=node('div','ocStep '+(r.state||''));
  const title=node('b','',name);
  const reviewer=r.role==='independent-qa'&&r.id&&p.reviewer===r.id;
  const first=reviewer&&text.startsWith(p.verdict+'\n')?text.slice(p.verdict.length).trim()||text:text;
  const note=report&&sessionNote(r,p);
  const brief=first.replace(/^(?:[#*\s]*)(?:Краткий отчёт|Отчёт|Что проверено|Итог|Результат)[* :]*\s*\n+/i,'')
   .replace(/\[([^\]\n]+)\]\([^\n)]*\)/g,'$1').replace(/^\s*[-*] /,'').replace(/^\*\*Completed\.\*\*\s*/,'');
  let preview=note||brief.split(/\n\s*\n/)[0].replace(/\s+/g,' ')||text;
  if(report&&!note&&!/[а-яё]/i.test(preview)&&/[a-z]/i.test(preview)&&!reviewer){
   const files=[...new Set(text.match(/(?:[\w.-]+\/)+[\w.-]+\.[a-z0-9]{1,10}\b/gi))].slice(0,3);
   preview=files.length?'Отчёт на английском. Упомянуты файлы '+files.join(', '):'Открыть отчёт на английском';
  }
  if(preview.length>200)preview=preview.slice(0,195).replace(/\s+\S*$/,'')+'…';
  if(report&&preview!==text){
   const fold=node('details','ocExcerpt'),summary=node('summary');
   fold.dataset.part=(p.id||p.key)+'/'+(r.id||r.role);
   summary.append(title,node('span','',preview.replace(/\*\*|\x60/g,'')));
   summary.title='Показать полный отчёт';
   fold.append(summary);roleReport(fold,text,note);step.append(fold)
  }else step.append(title,node('span','',text));
  work.append(step)
 }
 if(work.childElementCount)parent.append(work);
 else if(live)parent.append(node('p','muted','Ждём сведения от исполнителей. Здесь появятся этапы работы и отчёты.'));
}
function ocChat(parent,p,answer){
 const box=node('div','ocChat');box.dataset.job=p.id||p.key;
 const live=!!p.body;
 const heading=row(node('b','accent',live?'Ход работы':'OpenCode'),node('small','',p.project||p.body?.parameters.codex_project));
 box.append(heading);
 if(p.reason)box.append(node('p','amber',p.reason));
 else if(p.commit){
  heading.append(node('b',p.verdict==='ACCEPT'?'accent':'amber',VERDICTS[p.verdict]?.[0]||'Нет вердикта'));
  box.append(node('div','',verdictHint(p.verdict)))
 }else if(answer)box.append(prose(answer));
 ocWork(box,p,live,answer);
 if(!live&&!p.reason)ocReceipt(box,p,false,answer);
 parent.append(box)
}
function ocReceipt(parent,p,roles=false,answer=''){
 const box=node('div','stat');box.dataset.receipt=p.id;
 const info=node('details','ocTechnical');
 info.append(node('summary','','Сведения о задании'));
 if(p.commit){
  if(roles)box.append(node('b',p.verdict==='ACCEPT'?'accent':'amber',verdictText(p.verdict)));
  info.append(prose('Репозиторий — '+p.repo+'\nВетка — '+p.branch+'\nКоммит — '+p.commit+'\nДерево — '+p.tree+'\nХеш сессии проверяющего — '+p.reviewer+'\nВердикт — '+p.verdict));
  if(answer)info.append(prose(answer.replace(/^Что дальше: .*\n/m,'')));
  if(!roles)devReview(box,p)
 }else info.append(node('b','accent','Job Manager подтвердил завершение дочерних сессий · '+p.completed+' из '+p.children));
 info.append(node('p','muted','OpenCode · '+p.project+' · задание '+p.id));
 if(p.model&&p.qa)info.append(node('small','','Назначены '+p.model+' · ревью '+p.qa+' · основные вызовы Anthropic · '+(p.calls??'нет данных')));
 const actions=node('div','ocActions');
 box.append(actions);
 const latest=card()&&[...(card().events||[])].reverse().find(e=>e.ocProof)?.ocProof;
 if(!roles&&p.commit&&p.verdict==='ACCEPT'&&S.ocChains&&latest?.id===p.id&&!card().oc&&!card().archive){
  actions.append(btn('Продолжить правки в этом чате',()=>{
   edit({mode:'opencode',ocWrite:true,ocAfter:p.id,ocProject:p.project});tab=0;details();$('input')?.focus();
   notice('Напишите следующий шаг. Он начнётся от принятого коммита '+p.commit.slice(0,10)+' после вашего подтверждения.')
  },'bare accent'))
 }
 actions.append(info);
 if(roles)ocSessions(box,p);
 else if(p.sessions?.length||p.jev||p.jev_requested||Object.keys(p.reports||{}).length){
  info.append(row(btn('Открыть роли и отчёты',()=>{
   flush();tab=3;details();
   [...$('content').querySelectorAll('[data-receipt]')].find(n=>n.dataset.receipt===p.id)?.scrollIntoView()
  },'bare accent')))
 }else box.append(node('p','muted','Исполнители не передали отдельных отчётов.'));
 parent.append(box)
}

function readingStamp(k){
 const c=S.cards[k];
 return c&&JSON.stringify([c.draft,c.mode,c.ocProject,c.ocWrite,c.ocModel,c.ocReviewer,c.ocAfter,c.codexModel,c.model,c.roles,c.effort,c.materials,c.workPlan,c.archive,c.title,c.area,c.project,c.started])
}
function submitMessage(k){
 flush();
 const urls=sourceURLs(S.cards[k].draft||'');
 if(!urls.length){post('start',{key:k});return}
 if(urls.length>5){notice('В одном сообщении можно прочитать до пяти ссылок.');return}
 const d=modal('Читаем источники'),status=node('p','',S.cards[k].mode==='opencode'?'После чтения откроется проверка задания.':S.cards[k].mode.startsWith('web')?'Добавляем текст к вопросу. Отправку вы подтвердите на сайте.':'После чтения текст поступит выбранным ИИ вместе с вашим поручением.');
 const list=node('div','muted');list.style.cssText='overflow-wrap:anywhere;max-height:33vh;overflow:auto';
 urls.forEach(url=>list.append(node('p','',url)));
 d.append(status,list,btn('Отменить отправку',()=>d.close()));
 const request=++readId;
 activeRead={request,k,status,stamp:readingStamp(k)};
 post('readPages',{key:k,request,urls})
}
function pageResult(x){
 const d=$('modal'),op=activeRead;
 if(!op||op.request!==x.request||op.k!==x.key)return;
 activeRead=null;
 if(!d.open||!op.status.isConnected)return;
 d.close();
 const error=x.error||(op.stamp!==readingStamp(x.key)?'Карточка изменилась. Проверьте её перед повторной отправкой.':'');
 if(error){
  const box=modal('Поручение не отправлено'),msg=node('p','',error);
  msg.style.cssText='white-space:pre-wrap;overflow-wrap:anywhere;max-height:42vh;overflow:auto';
  box.append(msg,node('p','muted','Черновик сохранён. Исправьте ссылку или замените её текстом статьи.'),btn('К сообщению',()=>{box.close();pick(x.key)}));
  return
 }
 post('start',{key:x.key,pages:x.results})
}

function queueTask(k){
 if(S.cards[k].mode==='opencode'){notice('Для OpenCode нажмите «Проверить перед запуском».');details();return}
 if(S.cards[k].mode.startsWith('web')){notice('Для обычного чата нажмите «Подготовить вопрос».');details();return}
 if(!S.cards[k].draft?.trim()){notice('Введите поручение. Затем отправьте его в очередь.');pick(k);return}
 const d=modal('Отправить задачу в очередь?');
 d.append(node('p','','Задание начнётся автоматически при наличии свободного места. Текст получат выбранные провайдеры.'),
  row(btn('Отмена',()=>{d.close();details()}),btn('Отправить',()=>{d.close();submitMessage(k)},'primary')))
}
function create(stage='inbox'){
 flush();
 if(!pid)return newProject();
 const add=area=>post('new',{area,pid,stage});
 if(group)return add(group);
 const d=modal('Выберите направление');
 for(const a of [DEV,EDIT]){
  const b=btn('',()=>{d.close();add(a)},'nav '+style(a));
  b.append(avatar(a),node('strong','',a));d.append(b);
 }
}
function modal(t){
 flush();const d=$('modal');if(d.open)d.close();delete d.dataset.editing;d.replaceChildren(row(node('h2','grow',t),btn('×',()=>d.close(),'bare','Закрыть')));d.showModal();return d;
}
function nameBox(t,value,action){
 const d=modal(t),i=node('input');i.type='text';i.value=value;i.maxLength=100;
 function ok(){if(i.value.trim()){d.close();action(i.value.trim())}}
 d.append(i,row(btn('Сохранить',ok,'primary')));d.lastChild.classList.add('foot');
 i.onkeydown=e=>{if(e.key==='Enter')ok()};i.select();i.focus()
}
function statistics(days=0,scope='project'){
 const d=modal('Статистика');
 const since=days?new Date(Date.now()-days*864e5).toISOString().slice(0,10):'';
 const pool=scope==='all'?Object.values(S.cards):projectCards().map(x=>x[1]);
 const turns=pool.flatMap(allTurns).filter(t=>!since||(t.date||'')>=since);
 const choice=row(select({0:'Всё время',7:'7 дней',30:'30 дней',90:'90 дней'},String(days),v=>statistics(Number(v),scope),'Период'),
  select({project:'Текущий проект',all:'Все проекты'},scope,v=>statistics(days,v),'Проекты'));
 d.append(choice,node('p','muted','Карточек с учётом архива — '+pool.length+(since?' · обменов за период — '+turns.length:'')));
 for(const engine of ['Codex',CL,'OpenCode']){
  const ev=turns.flatMap(answers).filter(e=>e.engine===engine);
  if(engine==='OpenCode'&&!ev.length)continue;
  const ms=ev.map(e=>e.metrics).filter(m=>m&&m.input!==undefined);
  const block=node('div','stat');block.append(node('h3','',engine),node('p','','Ответов — '+ev.length));
  if(ms.length)block.append(node('p','','Входящих токенов — '+format(ms.reduce((a,m)=>a+m.input,0))+' · исходящих — '+format(ms.reduce((a,m)=>a+m.output,0))));
  if(engine==='OpenCode'){
   const calls=ev.map(e=>e.ocProof?.calls).filter(n=>typeof n==='number');
   block.append(node('p','','Вызовов Anthropic — '+format(calls.reduce((a,n)=>a+n,0))+' в '+calls.length+' заданиях'));
  }else block.append(node('small','','Расход известен для '+ms.length+' из '+ev.length+' ответов.'));
  d.append(block)
 }
 const auto=node('input');auto.type='number';auto.min='0';auto.max='365';auto.value=S.settings.autoArchive||0;auto.style.width='5em';
 auto.onchange=()=>{const n=Math.max(0,Math.min(365,Math.floor(Number(auto.value)||0)));auto.value=n;prefs({autoArchive:n});notice(n?'Задачи «Готово» уйдут в архив через '+n+' дн. без изменений.':'Автоархивация выключена.')};
 const label=node('label','stat');label.append(node('span','','Автоархив задач «Готово» через, дней (0 — выкл.) '),auto);
 d.append(label,node('small','','Вход включает кэш. Для старых записей неизвестный расход не оценивается.'))
}
function navBtn(icon,t,action,selected=false,num=null){
 const el=btn('',action,'nav '+(selected?'selected':''));el.append(node('i','',icon),node('span','grow cut',t));if(num!=null)el.append(node('small','',num));return el;
}
function newProject(){nameBox('Новый проект','',name=>post('project',{name}))}
function renameProject(id){nameBox('Название проекта',S.settings.projects[id],name=>post('project',{pid:id,name}))}
function removeTask(k){flush();post('delete',{key:k})}
function renameTask(k){
 nameBox('Название задачи',title(S.cards[k]),title=>{
  if(!S.cards[k])return;
  edit({title},k);draw();if(key===k)details()
 })
}
function taskChoices(k){
 const c=S.cards[k];
 const items=[['Открыть задачу',()=>{if(pid!==c.project){pid=c.project;resetFilters()}pick(k)}]];
 if(c.link)items.push(['Открыть источник',()=>post('origin',{key:k})]);
 if(S.busy.includes(k))return items;
 items.push(['Переименовать…',()=>renameTask(k)],
  [c.star?'Убрать из избранного':'В избранное',()=>{
   edit({star:!c.star},k);narrow(filter,group);if(key===k)details()
  }],
  ['Направление и проект…',()=>{pick(k);more(c)}],
  [c.archive?'Вернуть на доску':'В архив',()=>{
   edit({archive:!c.archive},k);narrow(filter,group)
  }],['Удалить задачу…',()=>removeTask(k),'danger']);
 return items
}
function projectChoices(id){
 if(!id)return [['Новый проект…',newProject]];
 return [['Открыть проект',()=>changeProject(id)],
  ['Новая задача…',()=>{changeProject(id);create()}],
  ['Переименовать проект…',()=>renameProject(id)],
  ['Убрать проект из Центра…',()=>{flush();post('removeProject',{pid:id})},'danger']]
}
function closeMenu(){$('contextMenu')?.remove()}
function showMenu(target,x,y,keyboard=false){
 closeMenu();
 if(!S)return;
 const input=target.closest('input[type="text"],input[type="search"],input:not([type]),textarea,[contenteditable="true"]');
 const picker=target.closest('select');
 const selected=!!window.getSelection()?.toString().trim()||!!(input&&input.selectionStart!==input.selectionEnd);
 const task=target.closest('[data-task]'),project=target.closest('[data-project]'),button=target.closest('button');
 let choices=[];
 if(input||selected&&!task&&!project){
  if(input&&!input.contains(document.activeElement))input.focus();
  const command=(name,cmd)=>[name,()=>post('clipboard',{command:cmd})];
  if(selected)choices.push(command('Копировать','Copy'));
  if(input&&!input.readOnly){
   if(selected)choices.push(command('Вырезать','Cut'));
   choices.push(command('Вставить','Paste'),command('Отменить ввод','Undo'))
  }
  choices.push(command('Выделить всё','SelectAll'))
 }else if(picker){
  if(picker.disabled)return;
  for(const opt of picker.options){
   if(opt.disabled||opt.hidden)continue;
   choices.push([(opt.selected?'✓ ':'')+opt.label,()=>{
    if(opt.selected||!picker.isConnected)return;
    picker.value=opt.value;picker.dispatchEvent(new Event('change',{bubbles:true}))
   }])
  }
 }else if(task)choices=taskChoices(task.dataset.task);
 else if(project)choices=projectChoices(project.dataset.project);
 else if(button&&button.closest('#nav,#teams,#tabs')){
  choices=[['Открыть «'+(button.querySelector('span.grow,strong')||button).textContent.trim()+'»',()=>button.click()]]
 }else if(target.closest('#details')&&card()&&!webSession)choices=taskChoices(key);
 else if(!$('modal').open){
  if(pid)choices.push(['Новая задача…',()=>create()]);
  choices.push(['Новый проект…',newProject],['Обновить доску',()=>$('update').click()],['Статистика',statistics])
 }
 openChoices(choices,x,y,keyboard&&!input)
}
function openChoices(choices,x,y,focus){
 closeMenu();
 if(!choices.length)return;
 const menu=node('div','contextMenu');menu.id='contextMenu';menu.setAttribute('role','menu');
 menu.onmousedown=e=>e.preventDefault();
 for(const [label,action,cls,hint] of choices){
  const b=btn(label,()=>{closeMenu();action()},cls,hint);b.setAttribute('role','menuitem');menu.append(b)
 }
 ($('modal').open?$('modal'):document.body).append(menu);
 menu.style.left=Math.max(6,Math.min(x,innerWidth-menu.offsetWidth-6))+'px';
 menu.style.top=Math.max(6,Math.min(y,innerHeight-menu.offsetHeight-6))+'px';
 if(focus)menu.firstChild.focus()
}
document.addEventListener('contextmenu',e=>{e.preventDefault();showMenu(e.target,e.clientX,e.clientY)});
document.addEventListener('pointerdown',e=>{if(!e.target.closest('#contextMenu'))closeMenu()},true);
document.addEventListener('keydown',e=>{
 const menu=$('contextMenu');
 if(e.key==='ContextMenu'||(e.shiftKey&&e.key==='F10')){
  e.preventDefault();const box=e.target.getBoundingClientRect();showMenu(e.target,box.left,box.bottom,true);return
 }
 if(!menu)return;
 if(e.key==='Escape'){e.preventDefault();e.stopPropagation();closeMenu()}
 else if(e.key==='Tab')closeMenu();
 else if(e.key==='ArrowDown'||e.key==='ArrowUp'){
  e.preventDefault();
  const buttons=[...menu.children],i=buttons.indexOf(document.activeElement);
  buttons[(i+(e.key==='ArrowDown'?1:-1)+buttons.length)%buttons.length].focus()
 }
},true);
window.addEventListener('blur',closeMenu);
window.addEventListener('resize',closeMenu);
document.addEventListener('scroll',e=>{if(e.target!==$('contextMenu'))closeMenu()},true);
function draw(){
 closeMenu();
 const list=projectCards(),items=list.filter(([,c])=>!c.archive),nav=$('nav');
 $('project').textContent=projectLabel(S.settings.projects[pid])||'Создайте проект';$('project').title=pid?'Переименовать проект':'Новый проект';
 $('project').dataset.project=pid;$('create').textContent=pid?'＋ Новая задача':'＋ Новый проект';
 $('counts').textContent='Направлений  2     /     Ролей  7     /     Задач  '+items.length;
 $('starred').textContent=star?'★':'☆';$('starred').classList.toggle('on',star);
 const projects=caption('Проекты');projects.append(btn('＋',newProject,'','Добавить проект'));
const now=Object.entries(S.cards).filter(([k])=>S.busy.includes(k));
 nav.replaceChildren(navBtn('▥','Статистика',()=>statistics()),navBtn('⚙','Задания OpenCode',()=>jobHistory()),navBtn('?','Как начать',()=>help()),navBtn('▤','Архив задач',()=>narrow('archive',null),filter==='archive',list.length-items.length),
  navBtn('♲','Корзина',()=>{modal('Корзина').append(node('p','muted','Загружаем…'));post('trash')}));
 if(now.length){
  nav.append(caption('Агенты онлайн'));
  for(const [k,c] of now){
   const all=c.oc?(c.oc.sessions||[]):team(c,true).flatMap(a=>[a,...a.children]);
   const b=navBtn('●',title(c),()=>{flush();pid=c.project;resetFilters();pick(k)},k===key,all.filter(a=>a.state==='running').length+'/'+all.length);
   b.dataset.task=k;b.classList.add('liveNav');b.title=S.settings.projects[c.project]+' · '+c.status;nav.append(b)
  }
 }
 nav.append(projects);
 const boards=Object.entries(S.settings.projects);
 const registered=boards.filter(([,name])=>S.ocProjects.includes(name))
   .sort((a,b)=>projectLabel(a[1]).localeCompare(projectLabel(b[1]),'ru'));
 for(const [id,t] of boards){
  const item=navBtn('▱',projectLabel(t),()=>changeProject(id),pid===id);item.title=t;item.dataset.project=id;nav.append(item)
 }
 nav.append(navBtn('＋','Добавить чат',addChat),caption('В проекте'),navBtn('⊞','Все задачи',()=>{resetFilters();narrow('all',null)},filter==='all'&&!group,items.length),
  navBtn('◎','На проверке',()=>narrow('review',null),filter==='review',items.filter(([,c])=>c.stage==='review').length),caption('Направления'));
 $('teams').replaceChildren();
 for(const a of [DEV,EDIT]){
  const elsewhere=a===EDIT&&!items.some(([,c])=>c.area===a)
   ?Object.entries(S.cards).filter(([,c])=>c.area===a&&!c.archive&&S.settings.projects[c.project]):[];
  const projects=[...new Set(elsewhere.map(([,c])=>c.project))];
  const open=p=>{flush();resetFilters();pid=p;group=a;pick(shown()[0]?.[0]);notice('Открыт проект «'+S.settings.projects[p]+'»')};
  const choose=()=>{
   if(projects.length===1)return open(projects[0]);
   if(projects.length>1){
    const d=modal('Редакционные проекты');
    for(const p of projects)d.append(btn(S.settings.projects[p],()=>{d.close();open(p)},'nav'));
    return
   }
   const next=group===a?null:a;
   if(next===EDIT)resetFilters();
   narrow('all',next)
  };
  const side=btn('',choose,'nav '+style(a)+(group===a?' selected':''));side.append(avatar(a),node('span','',a));nav.append(side);
  const pool=elsewhere.length?elsewhere:items.filter(([,c])=>c.area===a),busy=pool.filter(([k])=>S.busy.includes(k)).length;
  const picker=a===DEV&&registered.length>0;
  const team=btn('',picker?()=>developmentProjects(registered,open):choose,'team '+style(a)+(group===a?' selected':''));
  team.append(row(avatar(a),node('span','grow'),node('span','pill',busy?'● Запусков '+busy:'Нет запусков')),node('strong','',a),
    row(node('small','grow cut sub',picker?'Выбрать проект · '+registered.length:a===DEV?'Код и проверка качества':projects.length===1?'Открыть '+S.settings.projects[projects[0]]:projects.length?'Выбрать проект':'Тексты и проверка'),node('small','','Задач  '+pool.length)));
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
   b.dataset.task=k;
   b.draggable=!S.busy.includes(k);b.ondragstart=e=>e.dataTransfer.setData('text/plain',k);
   b.append(row(node('span','ref grow',ref(k)),node('span','muted',c.star?'★':'↗')),node('b','',title(c)),row(avatar(c.area),node('span','pill cut',c.area)));
   if(metrics(c))b.append(node('small','',metrics(c)));
   if(S.busy.includes(k)||/^Ошибка/.test(c.status))b.append(node('small','',c.status));
   if(S.busy.includes(k)){const d=agentDots(c);if(d){const x=node('small','agentDots',d);x.title='● работает · ✓ готово · ○ ожидает · ✕ ошибка · ■ прервано · ◌ нет данных';b.append(x)}}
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
function webURL(raw){
 try{
  if(!/^(https?:\/\/|www\.)/i.test(raw)||/[\\\s\u0000-\u001f]/.test(raw)||raw.length>8192)return;
  const u=new URL(/^www\./i.test(raw)?'https://'+raw:raw);
  if(!u.username&&!u.password&&u.hostname&&['https:','http:'].includes(u.protocol))return u;
 }catch(_){}
}
function linkify(el,text,preview=false){
 let pos=0,seen=new Set();
 for(const m of text.matchAll(/(?:https?:\/\/|\bwww\.)[^\s<>"«»“”\x60]+/gi)){
  let raw=m[0].replace(/[.,;:!?…'’]+$/,'');
  for(const [open,close] of [['(',')'],['[',']'],['{','}']]){
   let extra=raw.split(close).length-raw.split(open).length;
   while(extra-->0&&raw.endsWith(close))raw=raw.slice(0,-1)
  }
  const u=webURL(raw);
  if(!u||(preview&&seen.has(u.href)))continue;
  seen.add(u.href);
  if(!preview)el.append(document.createTextNode(text.slice(pos,m.index)));
  const a=node('a','accent',preview?'↗ '+raw:raw);
  a.href=u.href;a.title=u.href;a.style.overflowWrap='anywhere';
  if(preview){a.classList.add('cut');a.style.display='block'}
  a.onclick=e=>{e.preventDefault();post('web',{url:u.href})};
  el.append(a);pos=m.index+raw.length;
 }
 if(!preview)el.append(document.createTextNode(text.slice(pos)));
}
// Store plain text and Markdown only. Never insert clipboard markup into the editor.
function parts(text,plain,link){
 let pos=0;
 const re=/\[([^\n\[\]]{1,512})\]\((https?:\/\/[^\s<>]+?)\)(?=$|[\s.,;:!?)])|(?:https?:\/\/|\bwww\.)[^\s<>"«»“”\x60]+/gi;
 for(const m of text.matchAll(re)){
  let raw=m[2]||m[0];
  if(!m[2]){
   raw=raw.replace(/[.,;:!?…'’]+$/,'');
   for(const [open,close] of [['(',')'],['[',']'],['{','}']]){
    let extra=raw.split(close).length-raw.split(open).length;
    while(extra-->0&&raw.endsWith(close))raw=raw.slice(0,-1)
   }
  }else{
   // A destination can end with a balanced parenthesis.
   let n=raw.split('(').length-raw.split(')').length;
   while(n-->0&&text[m.index+m[0].length+raw.length-m[2].length]===')')raw+=')'
  }
  const u=webURL(raw);
  if(!u)continue;
  plain(text.slice(pos,m.index));
  pos=m.index+(m[2]?m[0].length+raw.length-m[2].length:raw.length);
  link(u,m[1]||'',text.slice(m.index,pos));
 }
 plain(text.slice(pos))
}
function chip(u,label,source){
 const doc=u.hostname==='docs.google.com'&&u.pathname.startsWith('/document/');
 const a=node('a','inlineLink'+(doc?' googleDoc':''));
 a.href=u.href;a.dataset.source=source;a.contentEditable='false';a.draggable=false;
 a.title=(label?label+'\n':'')+u.href;
 a.setAttribute('aria-label',a.title);
 a.append(node('span','linkCaption',label||(doc?'Google Документ':source)));
 if(label&&!doc)a.append(node('small','linkHost',u.hostname));
 return a
}
function renderDraft(el,text){
 parts(text,t=>{if(t)el.append(document.createTextNode(t))},(u,label,source)=>el.append(chip(u,label,source)))
}
function clipboardText(data){
 let plain=data.getData('text/plain')||data.getData('text/uri-list');
 const html=data.getData('text/html');
 if(!html||html.length>1500000)return plain;
 const t=document.createElement('template');t.innerHTML=html;
 const links=[...t.content.querySelectorAll('a[href]')];
 if(!links.length)return plain;
 const titles=links.map(a=>{
  const raw=a.getAttribute('href').trim(),u=webURL(raw),name=a.textContent.trim();
  if(!u)return null;
  const title=(name&&!webURL(name)?name:a.title||'').replace(/[\s\[\]]+/g,' ').trim().slice(0,512);
  return {name,u,source:title?'['+title+']('+u.href+')':u.href}
 });
 if(links.length===1&&titles[0]){
  const {name,u,source}=titles[0];
  if(!plain||plain.trim()===name||webURL(plain.trim())?.href===u.href)return source
 }
 // Only enrich unambiguous, visible labels. Keep plain-text line breaks intact.
 const updates=[];
 for(const item of titles){
  if(!item?.name)continue;
  const i=plain.indexOf(item.name);
  if(i>=0&&i===plain.lastIndexOf(item.name))updates.push([i,item.name.length,item.source])
 }
 let end=plain.length;
 for(const [i,len,s] of updates.sort((a,b)=>b[0]-a[0])){
  if(i+len<=end){plain=plain.slice(0,i)+s+plain.slice(i+len);end=i}
 }
 return plain
}
function editorText(root){
 let result='',first=true;
 for(const n of root.childNodes){
  if(n.nodeType===3)result+=n.data;
  else if(n.dataset?.source)result+=n.dataset.source;
  else if(n.nodeName==='BR'){if(n.nextSibling)result+='\n'}
  else{
   if(!first&&['DIV','P'].includes(n.nodeName))result+='\n';
   result+=editorText(n)
  }
  first=false
 }
 return result
}
function makeEditor(text,placeholder){
 const input=node('div','richDraft');input.id='input';input.contentEditable='true';
 input.setAttribute('role','textbox');input.setAttribute('aria-multiline','true');
 input.setAttribute('aria-label',placeholder);input.dataset.placeholder=placeholder;
 Object.defineProperty(input,'value',{get:()=>editorText(input),set:t=>{input.replaceChildren();renderDraft(input,t)}});
 input.value=text;
 input.addEventListener('keydown',devMention);
 input.onclick=e=>{
  const a=e.target.closest('a.inlineLink');
  if(a){e.preventDefault();post('web',{url:a.href})}
 };
 input.onpaste=e=>{
  e.preventDefault();
  const text=clipboardText(e.clipboardData).replace(/\r\n?/g,'\n');
  if(!text)return;
  const el=node('div');renderDraft(el,text);
  if(el.querySelector('a')){
   for(const a of el.querySelectorAll('a'))a.removeAttribute('contenteditable');
   const sel=getSelection(),after=sel.getRangeAt(0).cloneRange();
   after.collapse(false);after.setEnd(input,input.childNodes.length);
   if(el.lastChild.nodeName==='A'&&!/^\s/.test(after.toString()))el.append(' ');
   document.execCommand('insertHTML',false,el.innerHTML);
   const caret=sel.anchorNode;
   const a=(caret?.nodeType===3?caret.parentElement:caret)?.closest?.('a.inlineLink');
   if(a){const r=document.createRange();r.setStartAfter(a);r.collapse(true);sel.removeAllRanges();sel.addRange(r)}
  }
  else document.execCommand('insertText',false,text)
 };
 // WebKit refuses to undo insertion of nodes made non-editable after paste.
 input.addEventListener('keydown',e=>{
  if(!e.ctrlKey||!['KeyZ','KeyY'].includes(e.code))return;
  e.preventDefault();
  for(const a of input.querySelectorAll('a.inlineLink'))a.removeAttribute('contenteditable');
  document.execCommand(e.shiftKey||e.code==='KeyY'?'redo':'undo');
  input.oninput()
 });
 input.ondrop=e=>e.preventDefault();
 input.oncopy=input.oncut=e=>{
  const s=getSelection();if(!s.rangeCount||s.isCollapsed)return;
  const f=s.getRangeAt(0).cloneContents();
  if(!f.querySelector('.inlineLink'))return;
  e.preventDefault();e.clipboardData.setData('text/plain',editorText(f));
  if(e.type==='cut')document.execCommand('delete')
 };
 input.oninput=()=>{for(const a of input.querySelectorAll('a.inlineLink'))a.contentEditable='false';draft(input.value)};
 return input
}

function materialBox(f){
 const d=modal('Материал'),k=key,ta=node('textarea'),info=node('p','muted',f.hint);
 const file=node('b','',f.name);file.style.overflowWrap='anywhere';
 ta.style.cssText='width:100%;height:27vh;padding:10px';ta.value=f.text;
 ta.placeholder='Добавьте описание или выдержку для ИИ';
 const send=(action,data={})=>post(action,{key:k,id:f.id,...data});
 if(f.source){
  d.append(file,info,node('pre','devSnippet',f.text),btn('Убрать из карточки',()=>{d.close();send('removeMaterial')},'danger'));
  return
 }
 const links=node('div');links.style.cssText='overflow:auto;max-height:50px';
 function preview(){links.replaceChildren();linkify(links,ta.value,true)}
 ta.oninput=preview;preview();
 d.append(file,info,ta,links,node('p','muted','В карточке сохранены путь к файлу на Ubuntu и текст выше. ИИ получит имя и этот текст при запуске. Без текста файл останется только у вас.'),
 row(btn('В папке',()=>send('folder')),btn('Убрать',()=>{d.close();send('removeMaterial')},'danger','Оригинал и прошлые сообщения сохранятся'),
 btn('К поручению',()=>{
  if(new TextEncoder().encode(ta.value).length>100000){info.textContent='Сократите текст до 100 КБ.';return}
  d.close();send('editMaterial',{text:ta.value})
 },'primary')))
}
function materials(){
 const list=$('materials');
 if(!list)return;
 list.replaceChildren();
 for(const f of card().materials||[]){
  const label=!f.text.trim()?'Только на Ubuntu':!f.pending?'В прошлом задании':f.partial?'Начало текста для ИИ':'Текст для ИИ';
  const b=btn('',()=>materialBox(f),'line',f.name+' · '+f.hint);
  b.style.cssText='width:100%;flex-wrap:nowrap;text-align:left;margin:2px 0';
  b.append(node('span','cut grow',f.name),node('small',!f.text.trim()||f.partial?'amber':'accent',label));list.append(b)
 }
 list.hidden=!list.childElementCount
}

function prose(text){
 const el=node('div','prose');
 // Render trusted formatting only. Material and model output stay text nodes.
 for(const [n,part] of String(text).split('\x60\x60\x60').entries()){
  if(n%2){el.append(node('pre','',part.replace(/^[\w+-]*\n/,'').trimEnd()));continue}
  for(const chunk of part.split(/(\*\*[^*\n]+\*\*|\x60[^\x60\n]+\x60)/g)){
   if(chunk.startsWith('**')&&chunk.endsWith('**')){const b=node('strong');linkify(b,chunk.slice(2,-2));el.append(b)}
   else if(chunk.startsWith('\x60')&&chunk.endsWith('\x60'))el.append(node('code','',chunk.slice(1,-1)));
   else parts(chunk,t=>el.append(document.createTextNode(t)),(u,label,source)=>{
    if(!label&&u.hostname!=='docs.google.com'){linkify(el,source);return}
    const a=chip(u,label,source);a.onclick=e=>{e.preventDefault();post('web',{url:u.href})};el.append(a)
   })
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
   if(t.text&&t.status!=='Черновик'){
    const info=t.sourceInfo;
    message(el,c,info?t.text.slice(0,info.offset):t.text,'Вы',t.date,true);
    if(info){
     const fold=node('details'),head=node('summary','accent','Прочитано · '+info.items.map(r=>r.title+' ('+format(r.size)+' зн.)').join(' · '));
     head.style.cssText='cursor:pointer;margin-top:8px;font-size:13px';
     fold.append(head,prose(t.text.slice(info.offset).trim()));el.lastChild.append(fold)
    }
   }
   for(const [i,e] of answers(t).entries()){
    if(e.ocProof)ocChat(el,e.ocProof,e.answer);
    else message(el,c,e.answer,answerLabel(t.replyMode,e.engine,i)+(e.unverified?' · роли не подтверждены':''),e.metrics?.models?.[0]||c.area)
   }
   if(t.replyMode&&t.text&&!answers(t).some(e=>!e.unverified)&&!(t===c&&S.busy.includes(key)))el.append(node('p','amber',(answers(t).length?t.status:'Ответа нет · '+t.status.replace(/\.?$/,'.')+' Следующее сообщение получит исходное задание и последний ответ.')));
   const reports=answers(t).filter(e=>e.receipt).reduce((n,e)=>n+Object.keys(e.receipt.roles).length,0);
   if(reports)el.append(node('small','muted','Отчёты ролей ('+reports+') — во вкладке «Роли».'))
  }
  if(c.oc){
   if(c.oc.request?.raw)message(el,c,c.oc.request.raw,'Вы','',true);
   ocChat(el,c.oc)
  }else if(c.ocFailures?.length&&c.status===c.ocFailures.at(-1).reason)ocChat(el,c.ocFailures.at(-1));
  if(!el.childNodes.length){
   el.append(node('div','empty','Напишите поручение внизу или добавьте текст из файла. Можно начать с примера.'))
  }
 }else if(tab===1){
  devPlan(c,el);
  el.append(prose(c.original||c.text||c.draft||'Поручение ещё не задано.'))
 }
 else if(tab===2){
  for(const t of allTurns(c).reverse())for(const e of answers(t))if(e.ocProof?.commit)devImages(el,e.ocProof);
  for(const t of allTurns(c).reverse())if(file(t))el.append(row(node('small','grow',t.date),btn('Сохранить версию…',()=>post('save',{text:file(t)}))),node('pre','',file(t)));
  if(!el.childNodes.length)el.append(prose('В списке «Режим» выберите «Новая версия файла · Codex → Claude Code». Здесь появится полный текст от Codex. Перед сохранением прочитайте рецензию Claude в чате.'))
 }else if(tab===3){
  if(!S.busy.includes(key)&&c.events?.length)liveTeam(c,el,false);
  if(c.oc)ocSessions(el,c.oc,true);
  if(c.ocFailures?.length)el.append(btn('Задания без подтверждённого результата ('+c.ocFailures.length+') · История',()=>{flush();tab=4;details()},'bare accent'));
  for(const t of allTurns(c).reverse())for(const e of answers(t))if(e.ocProof)ocReceipt(el,e.ocProof,true);
  if(c.mode==='opencode'&&!el.childNodes.length)el.append(node('p','muted','Здесь появятся сведения о сессиях OpenCode, полученные от Job Manager.'));
  for(const t of allTurns(c).reverse())for(const e of answers(t))if(e.receipt){
   for(const [tid,r] of Object.entries(e.receipt.roles))message(el,c,e.receipt.results[tid],S.roles[r][0],tid)
  }
  if(!el.childNodes.length)el.append(prose('Здесь появятся отдельные ответы после проверки событий дочерних задач Claude.'))
 }else{
  for(const f of (c.ocFailures||[]).slice().reverse()){el.append(node('p','amber',f.reason+' · '+(f.id||f.key)));if(f.branch)el.append(prose('Ветка задания (если создана) — '+f.repo+' · '+f.branch));ocSessions(el,f)};
  for(const t of allTurns(c).reverse()){
   el.append(node('h3','',t.status),node('small','',t.date+'   '+metrics(t)));
   for(const e of t.events){
    const x=node('div','stat'),time=e.at?new Date(e.at*1000).toLocaleTimeString('ru-RU'):'';
    x.append(node('div','', [time,e.engine,e.kind,S.roles[e.role]?.[0]].filter(Boolean).join(' · ')),node('small','',e.task||e.session||''));
    if(e.metrics?.input!=null)x.append(node('p','muted','Вход '+format(e.metrics.input)+' · выход '+format(e.metrics.output)));
    if(e.ocProof?.commit){
     const p=e.ocProof;
     x.append(node('p','',p.project+' · '+p.commit.slice(0,12)+' · '+verdictText(p.verdict)));
     if(devCanEdit())x.append(btn('Продолжить в новой карточке',()=>devContinue(p),'bare accent'))
    }
    el.append(x)
   }
  }
 }
}
// Keep the stored execution modes intact. Only group choices in the interface.
function recipient(mode){
 if(mode==='codex')return 'simpleCodex';
 if(mode==='claude')return 'simpleClaude';
 if(['parallel','sequence','rounds','peerReview'].includes(mode))return 'simpleBoth';
 return mode
}
function author(mode){
 return mode==='peerReview'?'Codex':['sequence','rounds'].includes(mode)?CL:null
}
function answerLabel(mode,engine,i){
 if(!author(mode)||![CL,'Codex'].includes(engine))return engine;
 const label=mode==='rounds'&&i>1?'Повторная проверка':engine===author(mode)?'Автор':'Проверка';
 return label+' · '+engine
}
function agentRoles(c){
 return ['claude','parallel','sequence','peerReview','rounds'].includes(c.mode)?c.roles:[]
}
function agentOptions(c){
 const id=recipient(c.mode),d=modal('Роли Claude Code'),changes={};

 const checked=new Set(agentRoles(c));
 if(['simpleClaude','simpleBoth'].includes(id)){
  d.append(node('h3','roleHeading','Помощники Claude Code'),node('small','','Можно снять все галочки. Кто пишет и кто проверяет, задаёт список «Режим».'));
  const choices=node('div');choices.style.cssText='max-height:34vh;overflow:auto';
  const extra=node('details','extraRoles');extra.append(node('summary','accent','Другие роли'));
  const relevant=c.area===EDIT?['research-analyst','fact-checker','chief-reviewer']:['project-scout','code-builder','independent-qa','release-auditor'];
  const order=[...new Set([...relevant,...checked,...Object.keys(S.roles)])];
  for(const role of order.filter(k=>S.roles[k])){
   const [name,desc]=S.roles[role];
   const b=node('input');b.type='checkbox';b.checked=checked.has(role);
   b.onchange=()=>{
    if(b.checked)checked.add(role);else checked.delete(role);
    changes.roles=[...checked];
    if(id==='simpleClaude')changes.mode=checked.size?'claude':'simpleClaude';
    if(['simpleBoth','parallel'].includes(c.mode))changes.mode=checked.size?'parallel':'simpleBoth'
   };
   const l=node('label','stat'),txt=node('div');txt.append(node('b','',name),node('small','',desc));l.append(b,txt);(relevant.includes(role)||checked.has(role)?choices:extra).append(l)
  }
  if(extra.childElementCount>1)choices.append(extra);d.append(choices)
 }
 d.append(row(btn('Применить',()=>{if(Object.keys(changes).length)edit(changes);d.close();details()},'primary')))
}
function scenario(mode){
 return ['parallel','claude','codex'].includes(mode)?recipient(mode):mode
}
function ocModels(c,foot){
 const write=c.ocWrite===true, routes=S.ocModels||{};
 const fallback=write?'gpt-6.1-terra':'gpt-6-luna', chosen=c.ocModel||fallback;
 const catalog=S.ocCatalog||{engineers:[],reviewers:[]};
 const ids=[...new Set([...Object.keys(routes),...catalog.engineers])].filter(id=>!write||id!=='gpt-6-luna');
 const priority=Object.keys(S.codexModels||{});
 ids.sort((a,b)=>(priority.includes(a)?priority.indexOf(a):999)-(priority.includes(b)?priority.indexOf(b):999));
 const picker=select(Object.fromEntries(ids.map(id=>[id,S.codexModels?.[id]?.name||id])),chosen,
   id=>{edit({ocModel:id});details()},'Модель ведущего и исполнителей OpenCode');
 picker.id='ocModel';
 if(!ids.includes(chosen)){
  const missing=new Option(S.ocModels?chosen+' · недоступна':'Загрузка моделей…','');
  missing.disabled=true;picker.prepend(missing);picker.value=''
 }
 const label=node('label','fieldCaption','Исполнитель');label.htmlFor=picker.id;
 const controls=node('div','modelControls'),line=row(label,picker);
 const canChoose=catalog.engineers.includes(chosen)&&catalog.reviewers.length>0;
 const prior=c.ocReviewer||'';
 const name=id=>S.claudeModels?.[id]?.name||id;
 if(canChoose||prior){
  const options=Object.fromEntries([['',routes[chosen]?'Авто · '+name(routes[chosen]):'Выберите Claude'],
   ...(canChoose?catalog.reviewers.map(id=>[id,name(id)]):[])]);
  if(prior&&!Object.hasOwn(options,prior))options[prior]=prior+' · недоступна';
  const review=select(options,prior,id=>{edit({ocReviewer:id});details()},'Claude для независимого ревью');
  review.id='ocReviewer';const heading=node('label','fieldCaption','Ревью');heading.htmlFor=review.id;
  line.append(heading,review);
 }else if(routes[chosen])line.append(node('small','','Ревью · '+name(routes[chosen])));
 else if(S.ocModels)line.append(btn('Обновить',()=>post('models'),'bare accent'));
 picker.dataset.ready=String(Boolean(picker.value&&(prior?canChoose&&catalog.reviewers.includes(prior):routes[chosen])));
 if(S.ocSpecialists)line.append(btn('Ключ Jev…',()=>post('ocKeys'),'bare accent','Сохранить ключ TypeSafe · Jev'));
 controls.append(line);foot.append(controls);
 if(write&&(S.ocChains||c.ocAfter)){
  const project=c.ocProject??S.settings.projects[c.project],choice={'':'Самостоятельное задание'};
  for(const a of Object.values(S.cards)){
   const o=a.oc,j=o?.body?.parameters,prev=a.events?.at(-1)?.ocProof;
   const id=o?.id&&j?.codex_project===project&&!j.codex_read_only?o.id:prev?.project===project&&prev.verdict==='ACCEPT'?prev.id:'';
   if(id)choice[id]=id.slice(0,8)+' · '+title(a).slice(0,44)
  }
  if(c.ocAfter&&!choice[c.ocAfter])choice[c.ocAfter]=c.ocAfter;
  if(Object.keys(choice).length>1){
   const button=btn(c.ocAfter?'После ACCEPT · '+c.ocAfter.slice(0,8):'После задачи…',()=>{
    const d=modal('Порядок заданий');
    d.append(node('p','','Выберите предыдущую правку в том же проекте. После ACCEPT работа продолжится от принятого коммита. При отказе список остановится. Каждый шаг требует вашего согласия. До восьми шагов.'));
    const pick=select(choice,c.ocAfter||'',()=>{},'Предыдущее задание');
    d.append(pick,row(btn('Назад',()=>d.close()),btn('Выбрать',()=>{edit({ocAfter:pick.value});d.close();details()},'primary')))
   },'bare accent');
   line.append(button)
  }
 }
 const engineer=picker.selectedOptions[0]?.text||'Выберите исполнителя';
 const qa=prior||routes[chosen];
 const reviewer=qa?name(qa):'Выберите Claude';
 return engineer+' → '+reviewer+(picker.value&&picker.dataset.ready!=='true'&&qa?' · пара недоступна':'')+
  (write&&c.ocAfter?' · после '+c.ocAfter.slice(0,8):'')
}
function modeControls(c,foot){
 const current=scenario(c.mode);
 const choose=id=>{
  if(id!==current){
   const change={mode:id};if(c.mode==='opencode'||id==='opencode')Object.assign(change,{ocWrite:false,ocAfter:''});
   if(id==='peerReview')change.roles=[c.area===DEV?'independent-qa':'fact-checker'];
   else if(c.mode==='peerReview')change.roles=S.defaults[c.area];
   else if(id==='simpleBoth'&&agentRoles(c).length)change.mode='parallel';
   else if(c.mode==='simpleBoth'&&['sequence','rounds'].includes(id))change.roles=[];
   edit(change);tab=0;details()
  }
  $('input')?.focus()
 };

 // Pick by goal first. The full mode list stays one click away for experienced use.
 const goals=[['Ответ','auto','Быстрый ответ. Codex или Claude Code выбираются по остатку лимитов.'],
  ['Документ','peerReview','Новая версия файла: пишет Codex, рецензирует Claude Code.'],
  ['Код','opencode','Чтение или правка репозитория на Ubuntu через OpenCode.'],
  ['Сайт','webGPT','Вопрос в ChatGPT на сайте по вашей подписке.']];
 const goalRow=node('div','goalRow');goalRow.setAttribute('role','group');goalRow.setAttribute('aria-label','Что нужно');
 goalRow.append(node('span','fieldCaption','Что нужно'));
 for(const [name,id,hint] of goals){
  const b=btn(name,()=>choose(id),current===id?'primary goal':'goal');b.title=hint;b.setAttribute('aria-pressed',String(current===id));goalRow.append(b)
 }
 foot.append(goalRow);
 const hint=goals.find(g=>g[1]===current);
 const picker=select({},current,choose,'Режим работы');
 picker.id='replyMode';
 const groups=[
  ['Поручения и проверки',['sequence','peerReview','simpleBoth','rounds','simpleClaude','simpleCodex','auto']],
  ['Обычные чаты · отправка на сайте',['webGPT','webClaude']],
  ['Проект Ubuntu · возможна оплата API',['opencode']]
 ];
 const legacy={simpleBoth:'parallel',simpleClaude:'claude',simpleCodex:'codex'};
 for(const [title,ids] of groups){
  const group=node('optgroup');group.label=title;
  for(const id of ids)group.append(new Option(S.modes[legacy[id]||id],id));
  picker.append(group)
 }
 picker.value=current;
 const label=node('label','','Режим');label.htmlFor=picker.id;
 // Keep the native dropdown and let the selected mode wrap even on a narrow card.
 const mode=node('span','modeSelect'),caption=node('span','',picker.selectedOptions[0]?.text||'');
 caption.setAttribute('aria-hidden','true');mode.append(caption,picker);
 const config=row(label,mode);config.classList.add('answerControls');
 const more=node('details','allModes'),sum=node('summary','accent','Режимы и модели · '+caption.textContent);
 // This panel also contains models and task ordering. Start it collapsed
 // independently of the old preference for the mode picker alone.
 more.open=S.settings.modePanel===true;
 more.ontoggle=()=>{
  if(more.isConnected&&more.open!==(S.settings.modePanel===true))prefs({modePanel:more.open})
 };
 more.append(sum,config);
 if(hint)more.append(node('small','muted goalHint',hint[2]));
 foot.append(more);
 if(current==='opencode'){
  const access=select({read:'Только чтение',write:'Изменить файлы'},c.ocWrite===true?'write':'read',
   v=>{edit({ocAfter:v==='write'?(c.originJob||''):'',ocWrite:v==='write',ocModel:v==='write'&&c.ocModel==='gpt-6-luna'?'':c.ocModel||''});details()},'Действие OpenCode');
  access.id='ocAction';access.setAttribute('aria-label','Доступ OpenCode');goalRow.append(row(node('span','fieldCaption','Доступ'),access));
  sum.textContent='Режимы и модели · OpenCode · '+ocModels(c,more);
  if(more.querySelector('#ocModel').dataset.ready!=='true')sum.className='amber';
  return
 }
 if(current.startsWith('web')){config.append(node('small','accent','Модель на сайте'));return}
 if(!['simpleCodex','auto'].includes(current))
  goalRow.append(btn('Роли · '+agentRoles(c).length,()=>agentOptions(c),'aiSettings','Выбрать помощников Claude Code'));
 const models=node('div','modelControls');let line;
 const engineRow=name=>{line=row(node('span','fieldCaption',name));models.append(line)};
 const field=(name,id,opts,value,change,hint)=>{
  const control=select(opts,value,change,hint);control.id=id;control.setAttribute('aria-label',hint);
  const box=node('span','modelField');if(name)box.append(node('span','fieldName',name));box.append(control);line.append(box)
 };
 const effortTitle=l=>EFFORTS[l]||l;
 if(current!=='simpleCodex'){
  engineRow('Claude Code');
  const list=S.claudeModels||{},chosen=c.model||'';
  const info=id=>list[id]||Object.values(list).find(m=>m.alias===(id||'sonnet'));
  const opts=Object.entries(list).map(([id,m])=>[id,m.name]);
  if(chosen&&!list[chosen])opts.push([chosen,info(chosen)?.name||chosen+' · недоступна']);
  field('','replyModel',Object.fromEntries([['','Sonnet · автоматически'],...opts]),chosen,id=>{
   const efforts=info(id)?.efforts||[];edit({model:id,claudeEffort:efforts.includes(c.claudeEffort)?c.claudeEffort:''});details()
  },'Модель Claude Code');
  const efforts=info(chosen)?.efforts||[];
  field('Усиление','claudeEffort',Object.fromEntries([['','Авто'],...efforts.map(l=>[l,effortTitle(l)])]),efforts.includes(c.claudeEffort)?c.claudeEffort:'',claudeEffort=>edit({claudeEffort}),'Усиление Claude Code');
 }
 if(current!=='simpleClaude'){
  engineRow('Codex');
  const list=S.codexModels||{},ids=Object.keys(list),chosen=c.codexModel||'',info=list[chosen||ids[0]]||{efforts:['low','medium','high'],fast:false};
  field('','codexModel',Object.fromEntries([['','По умолчанию Codex'],...ids.map(id=>[id,list[id].name]),...(chosen&&!list[chosen]?[[chosen,chosen+' · недоступна']]:[])]),chosen,id=>{
   const m=list[id||ids[0]]||{efforts:[],fast:false};
   edit({codexModel:id,effort:m.efforts.includes(c.effort)?c.effort||'':'',codexSpeed:m.fast?c.codexSpeed||'':''});details()
  },'Модель Codex');
  field('Усиление','replyEffort',Object.fromEntries([['','Авто'],...info.efforts.map(l=>[l,effortTitle(l)])]),info.efforts.includes(c.effort)?c.effort:'',effort=>edit({effort}),'Усиление Codex');
  if(info.fast){
   field('Скорость','codexSpeed',{'':'Обычная',fast:'Быстрая'},c.codexSpeed||'',codexSpeed=>edit({codexSpeed}),'Скорость ответа Codex: ускорение расходует лимит быстрее');
   line.lastChild.title='Ускорение расходует лимит быстрее'
  }
 }
 more.append(models);
 const selected=id=>models.querySelector('#'+id)?.selectedOptions[0]?.text;
 const engines=[selected('codexModel'),selected('replyModel')].filter(Boolean);
 if(engines.length)sum.textContent+=' · '+engines.join(' / ');

}
const EFFORTS={low:'Низкое',medium:'Среднее',high:'Высокое',xhigh:'Очень высокое',max:'Максимальное'};
const ANALYZE='Разбери задачу: определи цель, ограничения, риски и что нужно уточнить. Предложи план действий. Ничего не выполняй.';
let caret=null,dictState=null;
document.addEventListener('selectionchange',()=>{const sel=getSelection(),input=$('input');if(input&&sel.rangeCount&&input.contains(sel.anchorNode))caret=sel.getRangeAt(0).cloneRange()});
// Like the original: the phrase goes where the caret is and never sticks to neighbouring words.
function insertReply(t){
 const input=$('input');if(!input)return;input.focus();
 const sel=getSelection();sel.removeAllRanges();
 if(caret&&input.contains(caret.startContainer))sel.addRange(caret);else{const r=document.createRange();r.selectNodeContents(input);r.collapse(false);sel.addRange(r)}
 const r=sel.getRangeAt(0),before=r.cloneRange(),after=r.cloneRange();
 before.setStart(input,0);after.setEnd(input,input.childNodes.length);
 const prev=before.toString().slice(-1),next=after.toString().charAt(0);
 let text=t.trim();if(!text)return;if(prev&&!/\s/.test(prev))text=' '+text;if(next&&!/\s/.test(next))text+=' ';
 document.execCommand('insertText',false,text)
}
function replyTitle(r){const l=(r.label||'').trim();if(l)return l;const line=r.text.trim().split('\n')[0];return line.length>30?line.slice(0,29).trim()+'…':line}
function quickReplies(){
 const button=btn('Шаблоны ▴',e=>{
  const box=button.getBoundingClientRect();
  const choices=(S.replies||[]).map(r=>[replyTitle(r),()=>insertReply(r.text),'',r.text]);
  choices.push(['Изменить шаблоны…',editReplies,'accent']);
  openChoices(choices,box.left,box.top,e.detail===0)
 },'bare accent','Вставить готовое сообщение в черновик');
 button.setAttribute('aria-haspopup','menu');
 return button
}
// Every OpenCode receipt and failure kept on this desk, searchable by job ID, project or title.
function jobHistory(query=''){
 const d=modal('Задания OpenCode'),rows=[];
 for(const [k,c] of Object.entries(S.cards)){
  for(const t of allTurns(c))for(const e of t.events||[])if(e.ocProof)rows.push({k,c,p:e.ocProof,at:t.date||c.date,ok:true});
  for(const f of c.ocFailures||[])rows.push({k,c,p:f,at:c.date,ok:false});
 }
 const q=query.trim().toLowerCase();
 const found=rows.filter(r=>!q||[r.p.id,r.p.project,title(r.c),r.p.commit||''].some(v=>(v||'').toLowerCase().includes(q)))
  .sort((a,b)=>(b.at||'').localeCompare(a.at||''));
 const input=node('input');input.type='search';input.placeholder='ID задания, проект, коммит или название';input.value=query;input.style.width='100%';
 input.onkeydown=e=>{if(e.key==='Enter')jobHistory(input.value)};
 d.append(input,node('small','muted','Найдено '+found.length+' из '+rows.length+'. Нажмите Enter для поиска.'));
 const list=node('div');list.style.cssText='max-height:60vh;overflow:auto';
 for(const r of found.slice(0,300)){
  const state=r.ok?(r.p.commit?verdictText(r.p.verdict):'Ответ получен'):(r.p.reason||'Ошибка');
  const line=row(node('span','grow',(r.at||'').slice(0,16)+' · '+r.p.project+' · '+title(r.c).slice(0,50)),node('small',r.ok&&r.p.verdict!=='BLOCK'?'accent':'amber',state.slice(0,80)));
  const open=btn((r.p.id||'').slice(0,8)||'Открыть',()=>{d.close();if(!S.cards[r.k])return;pid=S.cards[r.k].project;resetFilters();pick(r.k)},'bare accent');open.title=r.p.id||'';line.append(open);list.append(line)
 }
 d.append(list);input.focus()
}
function help(){
 const d=modal('Как начать');
 d.append(prose([
  '1. Слева выберите проект и нажмите «＋ Новая задача».',
  '2. Над полем ввода выберите «Ответ», «Документ», «Код» или «Сайт». Для точного выбора откройте «Режимы и модели».',
  '3. Напишите поручение и нажмите Ctrl + Enter. Результат появится в «Чате».',
  '',
  'Ответ — быстрый ответ Codex или Claude Code, выбор по остатку лимитов.',
  'Документ — новая версия файла: пишет Codex, проверяет Claude Code. Результат во вкладке «Файл», сохраняется в .txt, .md или .docx.',
  'Код — OpenCode на Ubuntu. В чате видны этапы и отчёты. При чтении файлы не меняются. Правки сохраняются в отдельной ветке. Обсуждать результат можно здесь же.',
  'Сайт — вопрос в ChatGPT по подписке. После ответа нажмите «Добавить последний ответ».',
  '',
  'Для продолжения принятой работы нажмите «Продолжить правки в этом чате». Предложить изменения для основной версии можно отдельно в разделе «Файлы, проверки и GitHub».',
  'Уведомления приходят, когда задача готова или ждёт подтверждения, а окно свёрнуто.',
  'Удалённые задачи можно вернуть из «Корзины». Все задания OpenCode — в «Задания OpenCode».'
 ].join('\n')))
}
function trashList(items){
 const d=modal('Корзина');
 d.append(node('p','muted','Удалённые задачи остаются на этом компьютере. «Вернуть» создаёт новую карточку с той же перепиской. На Mac удаление не отменяется, новая карточка появится там как новая.'));
 if(!items.length){d.append(node('p','','Корзина пуста.'));return}
 const list=node('div');list.style.cssText='max-height:60vh;overflow:auto';
 for(const it of items){
  list.append(row(node('span','grow',it.title+(it.project?' · '+it.project:'')+' · ответов '+it.answers+(it.removed?' · удалена '+it.removed.slice(0,16):'')),
   btn('Вернуть',e=>{e.target.disabled=true;post('restore',{card:it.key})},'bare accent')))
 }
 d.append(list)
}
// Both machines edited the same field. The shared value won; offer to put the Ubuntu value back.
function conflicts(items){
 const names={title:'Название',stage:'Этап',star:'Звезда',archive:'Архив'};
 const stages={inbox:'Разобрать',ready:'Очередь',review:'На проверке',done:'Готово'};
 const show=(f,v)=>f==='stage'?stages[v]||v:['star','archive'].includes(f)?(v==='1'?'да':'нет'):v;
 const d=modal('Изменения на двух компьютерах');
 d.append(node('p','muted','Одно поле изменили и на Ubuntu, и на Mac. Сейчас сохранён вариант общей доски. Выберите, что оставить.'));
 for(const it of items){
  const box=node('div','stat');
  box.append(node('b','',it.title+' · '+(names[it.field]||it.field)),
   node('p','','Общая доска: '+show(it.field,it.shared)),node('p','','Ubuntu: '+show(it.field,it.local)));
  const keep=btn('Оставить вариант Ubuntu',()=>{
   if(!S.cards[it.key])return;
   edit({[it.field]:['star','archive'].includes(it.field)?it.local==='1':it.local},it.key);
   keep.disabled=true;post('sync');notice('Вариант Ubuntu отправлен на общую доску.')
  });
  box.append(row(keep,btn('Оставить общий',e=>{e.target.closest('.stat').remove();if(!d.querySelector('.stat'))d.close()},'bare')));
  d.append(box)
 }
}
function editReplies(){
 const d=modal('Шаблоны сообщений'),ta=node('textarea');
 ta.style.cssText='width:100%;height:30vh;padding:10px';
 ta.value=(S.replies||[]).map(r=>(r.label?r.label+' | ':'')+r.text.replace(/\n/g,' ')).join('\n');
 d.append(node('p','muted','Одно сообщение на строку. Подпись кнопки — до знака «|», иначе начало фразы. До 40 сообщений.'),ta,
  row(node('span','grow'),btn('Сохранить',()=>{
   const items=ta.value.split('\n').map(l=>l.trim()).filter(Boolean).slice(0,40).map(l=>{const i=l.indexOf('|');return i>0&&i<=30?{label:l.slice(0,i).trim(),text:l.slice(i+1).trim()}:{label:'',text:l}}).filter(r=>r.text);
   d.close();post('replies',{items})
  },'primary')));ta.focus()
}
function dictateButton(){
 if(!S.dictation)return null;
 const mine=dictState&&dictState.key===key;
 if(dictState?.state==='recording')return btn(mine?'■ Остановить запись':'Идёт запись в другой задаче',()=>post('dictateStop'),'danger','Остановить и распознать');
 if(dictState?.state==='transcribing'){const b=btn('Распознаю…',()=>{});b.disabled=true;return b}
 return btn('🎤 Диктовать',()=>{flush();post('dictate',{key})},'','Офлайн-распознавание речи (Vosk). Звук не покидает компьютер. До 5 минут.')
}
function more(c){
 const k=key;
 const d=modal('Настройки задачи');
 d.dataset.editing=k;
 d.append(node('p','muted','Направление и проект'),row(select({[DEV]:DEV,[EDIT]:EDIT},c.area,area=>{
  edit({area,roles:S.defaults[area]},k);d.close();resetFilters();pick(k)},'Направление'),
  select(S.settings.projects,pid,project=>{edit({project},k);pid=project;d.close();resetFilters();pick(k)},'Проект')));
 const buttons=row(btn('Переименовать',()=>renameTask(k)),btn(c.archive?'Вернуть на доску':'В архив',()=>{
  edit({archive:!c.archive},k);d.close();narrow(filter,group)
 }),btn('Удалить задачу…',()=>{d.close();removeTask(k)},'danger'));
 buttons.classList.add('foot');d.append(buttons);
}
function rename(){renameTask(key)}
function draft(t){
 const c=card();c.draft=t;dirty=key;clearTimeout(timer);
 const run=$('runButton');if(run&&run.dataset.analyze)run.textContent=t.trim()?run.dataset.label:'Разобрать задачу';
 timer=setTimeout(()=>{flush();if(!c.title){draw();$('current-title').textContent=title(c)}},350)
}
function appendText(t){
 const input=$('input');
 input.value+=t;draft(input.value);input.focus();getSelection().collapse(input,input.childNodes.length);
}
let webSession;
function webPanel(c,el){
 const {field,prompt}=webSession;
 const label=S.modes[field];
 el.append(row(btn('← Назад',()=>{
  if(!webSession.reply?.trim())post('webClose');
  else{const d=modal('Выйти без сохранения ответа?');d.append(btn('Выйти',()=>{d.close();post('webClose')},'danger'))}
 }),node('strong','accent',label)),node('h1','',title(c)));
 const body=node('div');body.id='content';el.append(body);tab=0;content(c);
 message(body,c,c.draft,'Вы','Подготовлено для '+label,true);
 const preview=node('details');preview.append(node('summary','accent','Весь текст с источниками и контекстом'),prose(prompt));body.lastChild.append(preview);
 const panel=node('div','composer'),answer=node('textarea');answer.id='siteAnswer';answer.value=webSession.reply||'';
 answer.placeholder='Вставьте ответ сайта сюда · Ctrl + V';
 answer.oninput=()=>webSession.reply=answer.value;
 const manual=node('details');manual.open=!!webSession.reply;
 manual.append(node('summary','accent','Вставить ответ через Ctrl + V'),answer,btn('Добавить ответ',()=>post('webSave',{response:answer.value})));
 const insert=btn('Вставить вопрос',()=>post('webInsert'),'primary');
 panel.append(node('b','','1. Отправьте вопрос на сайте слева'),node('small','','Выберите разговор слева и нажмите «Вставить вопрос». Проверьте текст и отправьте его на сайте.'),
 row(insert,btn('Скопировать вопрос',()=>post('webCopy'))),
 node('b','','2. Сохраните ответ в этой карточке'),node('small','','Дождитесь конца ответа и нажмите «Добавить последний ответ». Можно выделить часть ответа слева и добавить только её.'),
 row(btn('Добавить последний ответ',()=>post('webLast'),'primary'),btn('Добавить выделенное',()=>post('webSelection'))),manual);
 el.append(panel);body.scrollTop=body.scrollHeight
}

// Live team view. Built only from events the board already receives; nothing is guessed as finished.
const STATE_TEXT={skipped:'не запускался',waiting:'ожидает',running:'работает',done:'готово',failed:'ошибка',unknown:'нет данных о ходе'};
function plan(mode,events){
 if(mode==='auto'){const e=events.find(e=>e.kind?.startsWith('Выбран '));return e?[[e.engine,'Ответ']]:[]}
 return ({sequence:[[CL,'Автор'],['Codex','Проверка']],rounds:[[CL,'Автор'],['Codex','Проверка']],
  peerReview:[['Codex','Готовит файл'],[CL,'Рецензия']],parallel:[['Codex','Ответ'],[CL,'Ответ']],simpleBoth:[['Codex','Ответ'],[CL,'Ответ']],
  codex:[['Codex','Ответ']],simpleCodex:[['Codex','Ответ']],claude:[[CL,'Ответ']],simpleClaude:[[CL,'Ответ']]})[mode]||[]
}
function team(c,live){
 const mode=c.replyMode||c.mode,ev=c.events||[],steps=plan(mode,ev),failed=!live&&/^Ошибка|Остановлено|Прервано|Снято/.test(c.status||'');
 const roles=agentRoles({...c,mode});
 return steps.map(([engine,label],i)=>{
  const opened=ev.filter(e=>e.engine===engine&&e.kind==='Сеанс открыт'),closed=ev.filter(e=>e.engine===engine&&['Сеанс завершён','Роли не подтверждены'].includes(e.kind));
  let state=opened.length>closed.length?'running':closed.length?'done':'waiting';
  if(!live&&state!=='done')state=opened.length?(failed?'failed':'unknown'):'skipped';
  const agent={name:engine,sub:label+(mode==='rounds'&&closed.length>1?' · раунд '+closed.length:''),state,since:opened.at(-1)?.at,children:[]};
  if(engine===CL&&roles.length&&(i===0||mode==='peerReview')){
   const started=ev.filter(e=>e.engine===CL&&e.kind==='Роль запущена'),ended=ev.filter(e=>e.engine===CL&&e.kind==='Ответ роли');
   for(const r of roles){
    const s=started.find(e=>e.role===r),end=s&&ended.find(e=>e.task===s.task);
    let st=!s?'waiting':!end?'running':end.status==='completed'?'done':'failed';
    if(!live&&st==='running')st=failed?'failed':'unknown';
    if(!live&&st==='waiting')st='skipped';
    agent.children.push({name:roleName(r),sub:r,state:st,since:s?.at})
   }
  }
  return agent
 })
}
function roleName(r){return S.roles[r]?.[0]||r}
function agentChip(a,child=false){
 const el=node('div','agent '+a.state+(child?' child':''));el.title=a.sub+' · '+STATE_TEXT[a.state];
 const t=node('small','agentTime');if(a.since&&a.state==='running')t.dataset.since=a.since;
 el.append(node('i','dot'),node('b','',a.name),node('small','',STATE_TEXT[a.state]),t);return el
}
function agentsPanel(parent,agents,title,note,sequential){
 if(!agents.length)return;
 const all=agents.flatMap(a=>[a,...a.children]),count=st=>all.filter(a=>a.state===st).length;
 const box=node('div','agents'),head=row(node('b','grow',title),node('small','',[count('running')&&'работают '+count('running'),count('done')&&'готово '+count('done'),count('failed')&&'ошибка '+count('failed'),count('waiting')&&'ожидают '+count('waiting'),count('unknown')&&'без данных '+count('unknown'),count('skipped')&&'не запускались '+count('skipped')].filter(Boolean).join(' · ')));
 const line=node('div','team');
 agents.forEach((a,i)=>{
  if(i)line.append(node('span','arrow',sequential?'→':'‖'));
  const step=node('div','step');step.append(agentChip(a));
  if(a.label)step.prepend(node('small','',a.label));
  for(const ch of a.children)step.append(agentChip(ch,true));
  line.append(step)
 });
 box.append(head,line);if(note)box.append(node('small','',note));parent.append(box)
}
function liveTeam(c,parent,live=true){
 const mode=c.replyMode||c.mode;
 agentsPanel(parent,team(c,live),live?'Агенты онлайн':'Состав последнего запуска',
  mode==='rounds'?'При разногласиях Codex и Claude Code проверяют ответы по очереди, до двух раундов.':'',
  ['sequence','rounds','peerReview'].includes(mode))
}
function agentDots(c){
 const all=c.oc?(c.oc.sessions||[]):team(c,true).flatMap(a=>[a,...a.children]);
 return all.map(a=>({running:'●',done:'✓',completed:'✓',failed:'✕',interrupted:'■',unknown:'◌'})[a.state]||'○').join(' ')
}
function details(){
 const el=$('details'),c=card();
 el.replaceChildren();
 if(!pid){const e=node('div','empty');e.append(node('h2','','Нет проектов'),btn('＋ Новый проект',newProject,'primary'));el.append(e);return}
 if(!c){const e=node('div','empty');e.append(node('h2','','Выберите задачу'),node('p','','Или создайте новую в этом проекте.'),btn('＋ Новая задача',()=>create(),'primary'));el.append(e);return}
 if(webSession){webPanel(c,el);return}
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
 const planStatus=c.workPlan?.scope?' · С планом '+c.workPlan.scope.sha.slice(0,8):c.workPlan?.text?' · План на согласовании':'';
 const state=row(node('small','grow',c.status+planStatus),node('small','',metrics(c)));
 state.lastChild.id='clock';foot.append(state);
 if(c.oc){ocPending(c,foot);if(tab===0)body.scrollTop=body.scrollHeight;return}
 if(live){
  liveTeam(c,foot);
  const ev=c.events[c.events.length-1];
  foot.append(row(node('b','accent grow',ev?[ev.engine,ev.kind,S.roles[ev.role]?.[0]].filter(Boolean).join(' · '):c.stage==='ready'?'Начнётся автоматически':'Открываю сеанс…'),
   btn(c.stage==='ready'?'Снять с очереди':'Остановить',e=>{post('stop');e.target.disabled=true},'danger')));
  tick();return;
 }
 if(c.archive){foot.append(btn('Вернуть на доску',()=>{edit({archive:false});resetFilters();pick(key)}));return}
 const oc=c.mode==='opencode',simple=['simpleCodex','simpleClaude','simpleBoth','codex','claude','parallel','auto'].includes(c.mode),site=c.mode.startsWith('web');
 const input=makeEditor(c.draft||'',c.events.length?'Продолжить задачу или вставить ссылку…':'Напишите поручение или вставьте ссылку через Ctrl + V…');
 if(c.area===DEV&&S.ocProjects.includes(c.ocProject||S.settings.projects[c.project]))
  input.dataset.placeholder='Напишите поручение · @ для выбора файла проекта';
 const shortcuts=row(btn('＋ Файл',()=>{flush();post('attach')},'','Выберите один или несколько файлов любого типа'));
 const dictate=dictateButton();if(dictate)shortcuts.append(dictate);
 if(!c.events.length)shortcuts.append(btn('Пример',()=>appendText(S.examples[area])));
 const save=btn('Сохранить…',()=>{
  const selected=String(window.getSelection()||'');
  post('save',{text:selected||(tab===2?file(c):!c.events.length&&tab===0?input.value:body.innerText)||input.value})
 },'','Сохранить выделение или содержимое вкладки в новый файл');
 const label=oc?'Проверить перед запуском':site?'Подготовить вопрос':S.busy.filter(k=>!S.cards[k]?.oc).length>=2?'В очередь':simple?'Отправить':'Выполнить поручение';
 const run=btn(label,()=>{
  flush();tab=0;
  // As in the original: an empty message asks the agents to take the task apart first.
  if(!site&&!oc&&!card().draft?.trim()&&(c.title||c.link||c.materials?.length||c.events.length)){
   $('input').value=ANALYZE;draft(ANALYZE);flush()
  }
  submitMessage(key)
 },'primary','Ctrl + Enter');run.id='runButton';run.dataset.label=label;
 const analyze=!site&&!oc&&(c.title||c.link||c.materials?.length||c.events.length);
 if(analyze&&!c.draft?.trim())run.textContent='Разобрать задачу';
 run.dataset.analyze=analyze?'1':'';
 input.onkeydown=e=>{if(e.ctrlKey&&e.key==='Enter'){e.preventDefault();run.click()}};
 const note=node('small','grow',site?'Отправьте на сайте. Ответ добавьте вручную.':'ИИ получит текст сообщения, источники и контекст беседы.');
 note.title='Следующий исполнитель получает исходное задание, последнюю версию файла при наличии и недавние ответы. При запуске читаются ссылки из сообщения. До пяти источников.';
 if(c.mode==='peerReview')note.textContent='Оригинал сохранится. Результат — во вкладке «Файл».';
 if(c.mode==='auto')note.textContent='По остатку лимитов ответит Codex или Claude Code без дополнительных ролей.';
 const files=node('div');files.id='materials';files.style.cssText='overflow:auto;max-height:10vh';
 const modes=node('div','modelControls');modes.id='modeChoices';foot.append(modes);modeControls(c,modes);
 if(!site&&!oc){
  note.textContent='Только чтение. '+note.textContent;
  note.title+=' Исполнители работают во временной папке. Запросы разрешений запрещены.';
 }
 if(c.mode==='rounds')note.textContent+=' Первым отвечает Claude Code, затем Codex проверяет ответ.';
 if(oc){
  const choices={'':'Выберите проект…'};for(const id of S.ocProjects)choices[id]=projectLabel(id)===id?id:projectLabel(id)+' · '+id;
  const current=c.ocProject??S.settings.projects[c.project];
  const picker=select(choices,S.ocProjects.includes(current)?current:'',id=>{edit({ocProject:id,ocAfter:''});details()},'Проект Dev MCP');
  picker.id='ocProject';run.disabled=!picker.value||$('ocModel')?.dataset.ready!=='true';
  const project=row(node('small','','Проект'),picker);project.classList.add('projectLine');foot.append(project);
  if(c.ocWrite===true)project.append(node('small','accent','Ветка на GitHub без слияния'));
  note.textContent='До '+format(S.ocLimits?.taskBytes||6000)+' байт · возможна оплата API. Перед отправкой откроется предпросмотр.';
  // Only fold a redundant result. Never hide a pending plan, a failure or a live state.
  const proof=c.events.at(-1)?.ocProof;
  if(tab===0&&!planStatus&&proof&&c.status==='OpenCode · '+(VERDICTS[proof.verdict]?.[0]||'результат подтверждён')){
   state.classList.add('lastResult');modes.querySelector('.allModes').append(state)
  }
 }
 foot.classList.add('draftControls');
 if(!site)shortcuts.append(quickReplies());
 shortcuts.classList.add('draftActions');shortcuts.append(row(save,run));
 if(allTurns(c).some(t=>answers(t).length)){
  const version=allTurns(c).some(t=>file(t));
  note.textContent=(oc?'С историей чата'+(version?' и файлом':'')+' · ':'В запрос войдут исходное поручение, '+(version?'последняя версия файла и ':'')+'ответы из чата. ')+note.textContent;
 }
 if(oc&&!$('ocProject').value)note.textContent='Выберите репозиторий Ubuntu. '+note.textContent;
 note.className='draftNote';
 foot.append(files,input,shortcuts,note);materials();
 if(tab===0){
  // Keep the latest result on screen even on the first turn. For a long
  // report start at its heading instead of jumping to the technical footer.
  const last=body.lastElementChild;
  if(last?.classList.contains('ocChat'))body.scrollTop=last.getBoundingClientRect().top-body.getBoundingClientRect().top-6;
  else if(c.turns?.length)body.scrollTop=body.scrollHeight
 }
}
function tick(){if(key&&S.busy.includes(key)&&$('clock'))$('clock').textContent='◷ '+duration(Date.now()/1000-(card().oc?.since||card().started));for(const t of document.querySelectorAll('[data-since]'))t.textContent=duration(Math.max(0,Date.now()/1000-t.dataset.since))}
function theme(){document.documentElement.classList.toggle('light',S.settings.theme==='light')}
function width(n){document.documentElement.style.setProperty('--width',Math.max(32,Math.min(n,52))+'%')}
function receive(x){
 if(x.event==='development'){devResult(x);return}
 if(x.event==='init'){
  S=x;pid=S.settings.projects[S.settings.project]?S.settings.project:Object.keys(S.settings.projects)[0]||'';theme();width(S.settings.width||44);
  const rows=shown();pick(rows.some(([k])=>k===S.settings.selected)?S.settings.selected:rows[0]?.[0]);renderLimits()
 }else if(x.event==='models'){
  if(!S||JSON.stringify([S.ocCatalog,S.claudeModels,S.codexModels,S.ocModels,S.ocSpecialists,S.ocChains,S.ocLimits])===JSON.stringify([x.ocCatalog,x.claudeModels,x.codexModels,x.ocModels,x.ocSpecialists,x.ocChains,x.ocLimits]))return;
  S.ocCatalog=x.ocCatalog;S.claudeModels=x.claudeModels;S.codexModels=x.codexModels;S.ocModels=x.ocModels;S.ocSpecialists=x.ocSpecialists;S.ocChains=x.ocChains;S.ocLimits=x.ocLimits;
  const controls=$('modeChoices');
  if(controls&&card()){
   const state=controls.querySelector('.lastResult');
   controls.replaceChildren();modeControls(card(),controls);
   if(state)controls.querySelector('.allModes').append(state);
   if($('ocProject'))$('runButton').disabled=!$('ocProject').value||$('ocModel')?.dataset.ready!=='true'
  }
 }else if(x.event==='limits'){quota=x.limits;asof=x.asof;$('refresh').disabled=false;renderLimits()}
 else if(x.event==='loading'){$('refresh').disabled=true;$('time').textContent='Обновляем…'}
 else if(x.event==='ocPreview')ocPreview(x);
 else if(x.event==='webReady'){webSession=x;document.body.classList.add('siteMode');key=x.key;details()}
 else if(x.event==='webClosed'){webSession=null;document.body.classList.remove('siteMode');draw();details()}
 else if(x.event==='pageResult')pageResult(x);
 else if(x.event==='ocKeyNotice'){
  const form=$('modal').open&&$('modal').querySelector('.ocServices');
  if(form){
   let status=form.querySelector('[role=status]');
   if(!status){status=node('p','muted');status.setAttribute('role','status');form.append(status)}
   status.textContent=x.text
  }else notice(x.text)
 }
 else if(x.event==='notice')notice(x.text);
 else if(x.event==='conflicts')conflicts(x.items);
 else if(x.event==='trash')trashList(x.items);
 else if(x.event==='replies'){S.replies=x.items;if(key)details();notice('Готовые сообщения сохранены')}
 else if(x.event==='dictation'){
  dictState=x.state==='done'?null:x;
  if(x.state==='done'){
   if(x.error)notice(x.error);
   else if(x.key===key&&$('input'))insertReply(x.text);
   else if(S.cards[x.key]){const c=S.cards[x.key];edit({draft:((c.draft||'').trimEnd()+' '+x.text).trim()},x.key);notice('Текст добавлен в черновик другой задачи')}
  }
  if(key&&!webSession)details()
 }
 else if(x.event==='projects'){S.settings.projects=x.projects;changeProject(x.pid)}
 else if(x.event==='card'){
  const was=S.busy;S.cards[x.key]=x.card;S.busy=x.busy;
  if(x.select){pid=x.card.project;resetFilters();pick(x.key);$('input')?.focus()}
  else{
   draw();
   if(key===x.key||was.length!==S.busy.length){
    const open=new Set([...document.querySelectorAll('.ocSession[open]')].map(n=>n.dataset.session));
    const lists=new Map([...document.querySelectorAll('.ocList')].map(n=>[n.dataset.job,n.scrollTop]));
    const excerpts=new Set([...document.querySelectorAll('.ocExcerpt[open]')].map(n=>n.dataset.part));
    const chat=$('content');
    const reading=tab===0&&chat&&chat.scrollHeight-chat.clientHeight-chat.scrollTop>24&&
      !(was.includes(key)&&!S.busy.includes(key)&&!excerpts.size);
    const pos=tab>=3||reading?chat?.scrollTop:null;
    details();
    for(const n of document.querySelectorAll('.ocSession'))if(open.has(n.dataset.session))n.open=true;
    for(const n of document.querySelectorAll('.ocList'))n.scrollTop=lists.get(n.dataset.job)||0;
    for(const n of document.querySelectorAll('.ocExcerpt'))if(excerpts.has(n.dataset.part))n.open=true;
    if(pos!=null&&$('content'))$('content').scrollTop=pos
   }
  }
 }
 else if(x.event==='sync'||x.event==='sources')$(x.event).textContent=x.state;
 else if(x.event==='changed'){
  flush();S.settings.projects=x.projects;
  for(const k of x.detached||[]){
   if($('modal').open&&$('modal').dataset.editing===k)$('modal').close();
   delete S.cards[k]
  }
  if(!x.projects[pid]){pid=Object.keys(x.projects)[0]||'';resetFilters()}
  for(const [k,c] of Object.entries(x.cards)){
   if(S.cards[k]?.draft!==undefined)c.draft=S.cards[k].draft;
   S.cards[k]=c
  }
  if(!card()||card().project!==pid||!!card().archive!==(filter==='archive'))pick(shown()[0]?.[0]);
  else{draw();if(x.cards[key])details()}
 }
 else if(x.event==='materials'){S.cards[x.key].materials=x.files;if(x.key===key)materials()}
 else if(x.event==='attached'){
  if(x.key===key&&$('input')){
   appendText(x.text);

  }
  else notice('Перейдите к исходной карточке и повторите добавление.')
 }
 else if(x.event==='close'){flush();post('closed')}
}
$('phone').onclick=()=>{flush();post('phone')};
$('create').onclick=()=>create();
$('project').onclick=()=>pid?renameProject(pid):newProject();
$('starred').onclick=()=>{star=!star;narrow(filter,group)};
$('theme').onclick=()=>{prefs({theme:S.settings.theme==='light'?'dark':'light'});theme()};
$('search').oninput=()=>narrow(filter,group);
$('update').onclick=()=>{flush();post('sync')};
$('refresh').onclick=()=>post('limits');
$('split').onpointerdown=e=>$('split').setPointerCapture(e.pointerId);
$('split').onpointermove=e=>{if($('split').hasPointerCapture(e.pointerId))width(100*(1-e.clientX/innerWidth))};
$('split').onpointerup=e=>prefs({width:100*(1-e.clientX/innerWidth)});
window.addEventListener('focus',()=>{if(S)post('models')});
setInterval(tick,1000);setInterval(renderLimits,30000);post('init');
