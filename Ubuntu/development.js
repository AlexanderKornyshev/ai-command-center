'use strict';
// The page can only reference a receipt on its own card or a short-lived source selection.
let devRequestID=0;
const devResponses=new Map();
function devSend(op,args,where,render){
 flush();
 const request=++devRequestID,k=key;
 where.replaceChildren(node('p','muted',['plan','fork','excerpt'].includes(op)?'Сохраняем…':'Читаем GitHub…'));
 devResponses.set(request,{k,where,render});
 post('development',{op,...args,request,key:k})
}
function devResult(x){
 const r=devResponses.get(x.request);
 devResponses.delete(x.request);
 if(!r||r.k!==x.key)return;
 if(x.saved){
  if($('modal').open&&$('modal').contains(r.where))$('modal').close();
  notice('Сохранено в Центре задач');return
 }
 if(key!==x.key||!r.where.isConnected||r.where.closest('dialog:not([open])'))return;
 r.where.replaceChildren();
 if(x.error)r.where.append(node('p','amber',x.error));
 else r.render(x.data,r.where)
}
function devDialog(name){
 const d=modal(name),box=node('div','devBox');d.dataset.editing=key;d.append(box);return box
}
function devDraft(text){
 if(!$('input')||card().archive||S.busy.includes(key))return;
 appendText(($('input').value.trim()?'\n\n':'')+text);flush();
 notice('Добавлено в черновик. Проверьте текст перед отправкой.')
}
function devCanEdit(){
 return !card().archive&&!S.busy.includes(key)
}
function devFold(parent,title,load){
 const fold=node('details','devFold'),summary=node('summary','accent',title),body=node('div');
 fold.append(summary,body);parent.append(fold);
 fold.ontoggle=()=>{
  if(fold.open&&!body.childElementCount)load(body)
 };
 return fold
}
const ciNames={pending:'Идут проверки',success:'Пройдено',partial:'Пройдено с пропусками',unknown:'Нет полных данных',failure:'Есть ошибки',
 error:'Ошибка',timed_out:'Истекло время',action_required:'Нужно действие',cancelled:'Отменено',stale:'Устарело',skipped:'Пропущено',neutral:'Нейтрально',startup_failure:'Не стартовало'};
function devDiff(view,f,sha){
 if(!f.patch){view.append(node('small','muted','Содержимое недоступно, скрыто или слишком велико.'));return}
 const pre=node('pre','devDiff');
 let line=0,previous=0;
 for(const part of f.patch.split('\n')){
  const h=part.match(/^@@ -(\d+)(?:,\d+)? \+(\d+)/);
  if(h){previous=Number(h[1]);line=Number(h[2])}
  const del=part.startsWith('-'),add=part.startsWith('+'),code=!h&&(del||add||part.startsWith(' '));
  const n=code?(del?previous:line):'';
  const span=node('span',h?'hunk':del?'deleted':add?'added':'');
  if(code){
   if(!add)previous++;
   if(!del)line++;
   const mark=node('i','',String(n));
   if(devCanEdit()){
    const place=f.path+' · '+(del?'до изменений, ':'')+'строка '+n+' · '+sha.slice(0,12);
    mark.title='Замечание к строке';mark.tabIndex=0;mark.setAttribute('role','button');
    mark.onclick=()=>{
     const d=devDialog('Замечание к строке'),t=node('textarea','devText');
     t.placeholder='Что нужно изменить?';
     d.append(node('p','muted',place),node('pre','',part),t,btn('В черновик',()=>{
      if(!t.value.trim())return;
      $('modal').close();devDraft(place+'\n'+t.value.trim())
     },'primary'));t.focus()
    };
    mark.onkeydown=e=>{if(e.key==='Enter'||e.key===' '){e.preventDefault();mark.click()}}
   }
   span.append(mark)
  }
  span.append(document.createTextNode(part));pre.append(span)
 }
 view.append(pre)
}
function devReview(parent,p){
 const load=body=>devSend('review',{job:p.id},body,(r,box)=>{
  const change=r.head!==r.sha;
  const state=change?(r.head?'Ветка изменилась. Ревью относится к прежнему коммиту.':'Текущая версия ветки не подтверждена.'):'Версия совпадает с проверенной';
  box.append(row(node('b',change?'amber':'accent',state),btn('Обновить',()=>load(box),'bare accent')));
  const url='https://github.com/'+r.repo;
  const prLink=pr=>btn('Запрос на слияние №'+pr.number+' · '+({open:'открыт',merged:'слит',closed:'закрыт'}[pr.state]||pr.state)+' ↗',
   ()=>post('web',{url:url+'/pull/'+pr.number}),'bare accent');
  let link=r.pr?prLink(r.pr):node('small','muted','Запроса на слияние нет');
  if(!r.pr&&!change&&r.head&&p.verdict!=='BLOCK'){
   const slot=node('span');
   link=btn('Предложить изменения на GitHub',()=>devSend('pull',{job:p.id},slot,(x,where)=>{
    where.append(prLink(x.pr));notice(x.pr.existed?'Запрос уже был открыт.':'Запрос на слияние создан. Основная версия не изменилась.')
   }),'bare accent');
   slot.append(node('small','muted','По желанию можно открыть запрос на слияние (PR). Это не изменит основную версию.'),link);
   link=slot
  }
  box.append(node('small','','Коммит '+r.sha.slice(0,10)+' · '+verdictText(p.verdict)));
  const ci=r.ci;
  const panel=node('div','devCI');
  panel.append(row(node('b',ci.state==='failure'?'amber':'','CI · '+ciNames[ci.state]),btn('GitHub ↗',()=>post('web',{url:url+'/commit/'+r.sha+'/checks'}),'bare accent')));
  for(const item of ci.items){
   panel.append(node('div','',item.name+' · '+(ciNames[item.state]||'Нет данных')));
   for(const a of item.notes||[])panel.append(node('small','muted',a))
  }
  if(ci.incomplete)panel.append(node('small','amber','Доступны не все проверки.'));
  if(ci.failed.length&&devCanEdit()){
   panel.append(btn('Подготовить разбор ошибки',()=>devDraft('Разбери ошибки CI для '+r.repo+' · '+r.sha+'. Предложи исправление.\nДанные проверок GitHub\n'+
    [...ci.failed.slice(0,6),...ci.items.flatMap(x=>x.notes||[])].join('\n')),'bare accent'))
  }
  box.append(panel,node('small','',r.truncated?'Показаны первые 100 файлов':'Изменённых файлов · '+r.files.length));
  if(devCanEdit())box.append(node('small','muted','Нажмите номер строки, чтобы добавить замечание.'));
  for(const file of r.files)devFold(box,file.path+'  +'+file.added+'  −'+file.deleted,v=>devDiff(v,file,r.sha))
  box.append(link)
 });
 devFold(parent,'Файлы, проверки и GitHub',load)
}
function devImages(parent,p){
 devFold(parent,'Снимки CI · '+p.project+' · '+p.commit.slice(0,10),box=>{
  devSend('artifacts',{job:p.id},box,({items})=>{
   if(!items.length){box.append(node('p','muted','Нет доступных артефактов CI до 8 МБ для этой версии.'));return}
   box.append(node('small','muted','Выберите артефакт с PNG. Будут показаны до 8 снимков объёмом до 6 МБ.'));
   for(const item of items)devFold(box,item.name+' · запуск '+item.run,v=>{
    devSend('images',{job:p.id,artifact:item.id},v,({images})=>{
     if(!images.length){v.append(node('p','muted','В этом артефакте нет подходящих снимков PNG.'));return}
     const options=Object.fromEntries(images.map((im,i)=>[i,im.name]));
     const pair=node('div','devPair');
     function pane(i){
      const fig=node('div'),image=node('img'),note=node('small');
      function show(idx){const im=images[idx];image.src=im.src;image.alt=im.name;note.textContent=im.width+' × '+im.height}
      show(i);
      image.onclick=()=>{const v=devDialog('Снимок CI');v.append(node('p','',image.alt),image.cloneNode())};
      fig.append(select(options,String(i),show,'Снимок'),image,note);pair.append(fig)
     }
     const idx=re=>images.findIndex(x=>re.test(x.name));
     const left=Math.max(0,idx(/before|baseline|expected/i)),right=idx(/after|actual/i);
     pane(left);if(images.length>1)pane(right>=0&&right!==left?right:(left+1)%images.length);
     v.append(pair,node('small','muted','Сравнение файлов одного запуска. Назначение снимков проверьте по именам.'))
    })
   })
  })
 })
}
function devContinue(p){
 const box=devDialog('Продолжить в новой карточке');
 devSend('continue',{job:p.id},box,r=>{
  box.append(node('b','',r.project+' · '+r.commit.slice(0,12)),
   node('p','',r.write?'Job Manager подтвердил ACCEPT. Правки начнутся от этого коммита после отдельного подтверждения в новой карточке.':
    'Для этого шага нет доступного продолжения правок. Можно подготовить чтение текущей версии со ссылкой на прежний коммит.'),
   node('p','muted','Исходная карточка и ветка сохранятся. Задание сейчас не запускается.'),
   btn(r.write?'Создать черновик правок':'Создать черновик чтения',()=>devSend('fork',{token:r.token},box),'primary'))
 })
}
function devSource(){
 const box=devDialog('Файл проекта');
 devSend('files',{},box,r=>{
  const q=node('input'),list=node('div','devPaths');
  q.type='search';q.placeholder='Поиск по пути или имени файла';
  box.append(node('b','',r.scope.repo+' · '+r.scope.sha.slice(0,12)),q,list,
   node('small','muted','Только отслеживаемые текстовые файлы до 256 КБ.'+(r.partial?' Получена часть дерева.':'')));
  q.oninput=()=>{
   const words=q.value.trim().toLowerCase().split(/\s+/);
   const hits=r.files.filter(x=>words.every(w=>x.toLowerCase().includes(w)));
   list.replaceChildren();
   for(const path of hits.slice(0,100)){
    list.append(btn(path,()=>devSend('file',{token:r.token,path},box,devLines),'nav'))
   }
   if(!hits.length)list.append(node('p','muted','Файл не найден'));
   if(hits.length>100)list.append(node('small','muted','Показаны первые 100. Уточните запрос.'))
  };
  q.onkeydown=e=>{if(e.key==='Enter')list.querySelector('button')?.click()};
  q.oninput();q.focus()
 })
}
function devLines(r,box){
 const lines=r.text.match(/[^\n]*\n|[^\n]+$/g)||[];
 const first=node('input'),last=node('input');
 for(const f of [first,last]){f.type='number';f.min=1;f.max=lines.length;f.step=1}
 first.value=1;last.value=Math.min(lines.length,40);
 const snippet=node('pre','devSnippet'),size=node('small'),save=btn('Приложить к задаче',()=>{
  devSend('excerpt',{token:r.token,first:first.valueAsNumber,last:last.valueAsNumber},box)
 },'primary');
 function refresh(){
  const a=first.valueAsNumber,b=last.valueAsNumber;
  const ok=first.validity.valid&&last.validity.valid&&a<=b;
  const chunk=ok?lines.slice(a-1,b):[],n=new TextEncoder().encode(chunk.join('')).length;
  save.disabled=!n||n>100000;
  snippet.textContent=chunk.map((x,i)=>String(a+i).padStart(4)+'  '+x).join('');
  const limit=S.ocLimits?.taskBytes||6000;
  size.textContent=ok?format(n)+' байт · в OpenCode максимум '+format(limit)+' на всё поручение':'Проверьте диапазон';
  size.className=n>limit-1000?'amber':'muted'
 }
 first.oninput=last.oninput=refresh;refresh();
 box.append(node('b','',r.path),node('small','',r.scope.sha.slice(0,12)+' · всего строк '+lines.length),
  row(node('span','','Строки с'),first,node('span','','по'),last),snippet,size,
  row(btn('Другой файл',devSource),save))
}
function devPlan(c,el){
 if(c.area!==DEV&&!c.workPlan)return;
 const box=node('div','stat'),plan=c.workPlan||{},s=plan.scope;
 const project=c.ocProject||S.settings.projects[c.project],linked=S.ocProjects.includes(project);
 box.append(node('b','',s?'План согласован':plan.text?'Черновик плана':'План работы'));
 if(s)box.append(node('p','accent',s.repo+' · '+(s.after?'после ACCEPT':s.base)+' · '+s.sha.slice(0,12)));
 if(plan.text)box.append(node('div','prose',plan.text));
 if(devCanEdit()){
  const last=allTurns(c).flatMap(answers).at(-1)?.answer;
  const editPlan=()=>{
   const form=devDialog('План работы'),t=node('textarea','devText'),counter=node('small');
   t.value=plan.text||'';t.placeholder='Цель, шаги, ограничения и критерии приёмки';
   const status=node('div');
   const save=btn('Сохранить черновик',()=>devSend('plan',{text:t.value},status));
   const approve=btn('Сверить версию',()=>{
    const text=t.value.trim();
    devSend('scope',{},status,r=>{
     if(t.value.trim()!==text){status.replaceChildren();return}
     const s=r.scope;
     status.append(node('p','accent',s.repo+' · '+(s.after?'после ACCEPT':s.base)+' · '+s.sha),
      btn('Согласовать план',()=>devSend('plan',{token:r.token,text},status),'primary'))
    })
   },'primary');
   t.oninput=()=>{
    status.replaceChildren();
    const n=new TextEncoder().encode(t.value.trim()).length;
    save.disabled=!n||n>4500;approve.disabled=save.disabled||!linked;
    counter.textContent=format(n)+' из 4 500 байт'
   };
   t.oninput();form.append(t,counter);
   if(last)form.append(btn('Вставить последний ответ',()=>{t.value+=(t.value?'\n':'')+last;t.oninput()},'bare accent'));
   form.append(node('small','muted','Согласованный план войдёт в следующие сообщения этой карточки. Черновик приостанавливает правки. Согласование не запускает задание.'),
    row(save,approve),status);
   if(plan.text)form.append(btn('Убрать план',()=>devSend('plan',{text:''},status),'bare danger'));
   t.focus()
  };
  const actions=row(btn(plan.text?'Изменить план':'Составить план',editPlan,'bare accent'));
  if(linked)actions.append(btn('@ Файл проекта',devSource,'bare accent'));
  else box.append(node('small','muted','Выберите репозиторий в режиме OpenCode.'));
  box.append(actions)
 }
 el.append(box)
}
function devMention(e){
 if(e.key!=='@'||e.ctrlKey||e.metaKey||!devCanEdit())return;
 const c=card();
 if(c.area!==DEV||!S.ocProjects.includes(c.ocProject||S.settings.projects[c.project]))return;
 const sel=getSelection();
 if(!sel.isCollapsed||!sel.rangeCount)return;
 const range=sel.getRangeAt(0).cloneRange();
 range.setStart($('input'),0);
 if(/\S$/.test(range.toString()))return;
 e.preventDefault();devSource()
}
