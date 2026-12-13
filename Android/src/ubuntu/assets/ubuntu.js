'use strict';
// Direct Android transport. Only the native Activity sees the pairing key.
window.UbuntuPhone = (() => {
    const pending = new Map(), drafts = new Map(), sourceScopes = new Map();
    const names = {'chief-reviewer':'Ведущий','project-scout':'Анализ проекта','code-builder':'Разработчик',
        'independent-qa':'Независимая проверка','research-analyst':'Исследование','fact-checker':'Проверка фактов',
        'release-auditor':'Аудит выпуска'};
    const stages = {running:'Работает',completed:'Готово',interrupted:'Прервано',unknown:'Нет данных',
        failed:'Ошибка',cancelled:'Отменено',waiting:'В очереди',assigned:'Назначено',waiting_confirmation:'Ждёт подтверждения'};
    let alertTarget="";
    let port, paired=false, config, lastOptions, lastProof, loading=false, previewing=false;
    const node=id=>document.getElementById(id);
    function call(kind,values={}) {
        return new Promise((resolve,reject)=>{
            if (!port) return reject(new Error('Канал Android ещё не готов.'));
            const id=crypto.randomUUID();
            const timer=setTimeout(()=>{pending.delete(id);reject(new Error('Ubuntu не ответила. Обновите карточку.'))},values.path?.endsWith('/development')?70000:20000);
            pending.set(id,value=>{
                clearTimeout(timer);
                if (value.error) reject(new Error(value.error)); else resolve(value);
            });
            port.postMessage(JSON.stringify({kind,id,...values}));
        });
    }
    function issue(message) {
        node('pairing-issue').hidden=!message;
        node('pairing-issue').textContent=message;
    }
    function connection(value) {
        if (value.error) {issue(value.error);return}
        config=value;paired=value.paired;
        clearTimeout(state.poll);state.generation=(state.generation||0)+1;
        if (!paired) {
            alertTarget="";state.card=null;state.board=null;state.cardID='';drafts.clear();sourceScopes.clear();
            node('thread').replaceChildren();node('stages').replaceChildren();
            node('input').value='';node('report').replaceChildren();
            node('phone-modal').close();screen('pairing');return;
        }
        screen('board');
        node('network').textContent=config.options[config.selected]+' ▾';
        link('Подключение…',false);
        checkNotification();
        restartPoll();
    }
    window.addEventListener('message',async event=>{
        if (port || event.data!=='buro-android' || !event.ports[0]) return;
        port=event.ports[0];
        port.onmessage=event=>{
            const {id,value}=JSON.parse(event.data);
            if (id==='pair') {connection(value);return}
            if (id==='notification') {checkNotification();return}
            const done=pending.get(id);pending.delete(id);if(done)done(value);
        };
        node('remote-scan').disabled=false;
        try {connection(await call('status'))} catch(error){issue(error.message)}
    });
    async function request(path,options={}) {
        const response=await call('api',{path,method:options.method||'GET',body:options.body||{}});
        if(response.status===401){connection(await call('forget'));issue('Доступ отозван. Подключитесь по новому коду.')}
        if(response.status!==200)throw new Error(response.data?.error||'Нет ответа Ubuntu.');
        return response.data;
    }
    let interrupted='';
    function connected(){
        if(interrupted && state.localIssue===interrupted) showIssue('');
        interrupted='';
    }
    function offline(error){
        link('Нет связи',false);
        if (!paired) return;
        if (state.cardID) { interrupted=error.message;showIssue(interrupted); }
        else node('board-note').textContent='Нет связи с Ubuntu. Проверьте сеть и открыто ли приложение.';
    }
    function modal(title,html,action,accept) {
        const dlg=node('phone-modal');
        if(dlg.open)dlg.close();
        dlg.innerHTML='<h2>'+escaped(title)+'</h2>'+html+
            '<p class="issue" id="popup-error" hidden></p><div class="actions"><button id="dismiss" class="ghost">Назад</button>'+
            (action?'<button id="apply" class="solid">'+escaped(action)+'</button>':'')+'</div>';
        node('dismiss').onclick=()=>dlg.close();
        if(action)node('apply').onclick=async()=>{
            const button=node('apply');
            button.disabled=true;
            try {await accept(dlg)}
            catch(error){node('popup-error').hidden=false;node('popup-error').textContent=error.message}
            finally{button.disabled=false}
        };
        dlg.showModal();
    }
    function openAlert(){
        if(!alertTarget || !paired || !state.board)return;
        const id=alertTarget;alertTarget='';
        const dialog=node('phone-modal');
        if(dialog.open)dialog.close();
        if(state.cardID===id && !node('card').hidden){refresh();return}
        openCard(id);
    }
    async function checkNotification(){
        if(!paired)return;
        try{
            const info=await call('notifications');
            if(paired && /^card-[A-Za-z0-9_-]+$/.test(info.card||'')){
                alertTarget=info.card;openAlert();
            }
        }catch(e){ /* Board access remains independent of notifications. */ }
    }
    function network(){
        modal('Подключение к Ubuntu','<p class="note">Выберите сеть, доступную на обоих устройствах.</p>'+
            config.options.map((x,i)=>'<button class="wide ghost route" data-index="'+i+'">'+(i===config.selected?'✓ ':'')+escaped(x)+'</button>').join('')+
            '<label><input id="card-alerts" type="checkbox" disabled> Фоновые уведомления о задачах</label>'+
            '<p class="note">Готово к проверке, остановка или подтверждение OpenCode. Опрос раз в 3 минуты или реже, если Android экономит заряд.</p>'+
            '<p class="note" id="alerts-status"></p>'+
            '<p class="note">Для полного отзыва доступа откройте «Доступ с телефона» на Ubuntu.</p>',
            'Забыть привязку',async()=>connection(await call('forget')));
        const toggle=node('card-alerts'),note=node('alerts-status');
        async function settings(change={}){
            toggle.disabled=true;
            try{
                const info=await call('notifications',change);
                toggle.checked=info.enabled;
                note.textContent=info.upgrade?'Для уведомлений обновите Центр задач на Ubuntu.':
                    change.enabled && !info.enabled?'Разрешите уведомления в настройках Android и включите ещё раз.':
                    info.enabled && !info.ready?'Ждём первую проверку. Старая история не вызовет уведомлений.':'';
                toggle.disabled=false;
            }catch(e){note.textContent='Не удалось прочитать настройку. Откройте меню заново.'}
        }
        toggle.onchange=()=>settings({enabled:toggle.checked});
        settings();
        for (const b of document.querySelectorAll('.route')) b.onclick=async()=>{
            const status=await call('switch',{selected:Number(b.dataset.index)});
            node('phone-modal').close();connection(status);
        };
    }
    function create(){
        const project=state.project;
        const requestID=crypto.randomUUID();
        modal('Новая задача','<label>Название<input id="new-title" maxlength="100" placeholder="Например, проверить сборку"></label>'+
            '<label>Направление<select id="new-area"><option>Разработка</option><option>Редакция</option></select></label>'+
            '<p class="note">Создастся карточка на Ubuntu. Агенты запустятся только после подтверждения.</p>','Создать',async dlg=>{
            const title=node('new-title').value.trim();
            if (!title) throw new Error('Введите название задачи.');
            const result=await request('/cards',{method:'POST',body:{title,area:node('new-area').value,project,requestID}});
            dlg.close();await openCard(result.id);
        });
    }
    function init(){
        document.documentElement.lang='ru';
        document.title='Центр задач ИИ';
        node('pairing').querySelector('h1').textContent=document.title;
        node('pairing-hint').textContent='На Ubuntu откройте «Доступ с телефона», выберите сеть и нажмите «Показать QR-код».';
        node('pairing-send').hidden=true;node('pairing-input').hidden=true;
        const scan=node('remote-scan');scan.hidden=false;scan.textContent='Сканировать QR-код';
        scan.onclick=()=>{issue('');port.postMessage(JSON.stringify({kind:'scan'}))};
        node('board-empty').textContent='В этом проекте пока нет задач.';
        node('back').setAttribute('aria-label','К доске');
        node('project').setAttribute('aria-label','Выбор проекта');
        node('board-refresh').setAttribute('aria-label','Обновить');
        node('board').querySelector('header').insertAdjacentHTML('afterbegin',
            '<div class="bar-line"><h1>Центр задач ИИ</h1><button class="network" id="network">Сеть</button></div>');
        node('network').onclick=network;
        node('board-refresh').insertAdjacentHTML('beforebegin','<button class="solid" id="create-phone" disabled>＋ Задача</button>');
        node('create-phone').onclick=create;
        node('board').querySelector('header').insertAdjacentHTML('beforeend','<div id="monitor"></div>');
        node('input').placeholder='Поручение · @ для файла';
        node('card-stage').insertAdjacentHTML('afterend','<button class="ghost" hidden id="dev-actions">Разработка</button>');
        node('dev-actions').onclick=developmentMenu;
        node('input').addEventListener('input',()=>{
            const i=node('input');
            if(!i.value.trim()) sourceScopes.delete(state.cardID);
            if(i.value==='@'&&state.card?.development&&node('target').value){
                i.value='';developmentMenu(true);
            }
        });
        node('input').addEventListener('input',()=>{if(state.cardID)drafts.set(state.cardID,node('input').value)});
        node('thread').insertAdjacentHTML('afterend','<div id="report" hidden></div>');
        node('card').classList.add('ubuntu-card');
        node('input').insertAdjacentHTML('beforebegin','<div id="job-options"><div class="bar-line">'+
            '<select aria-label="Проект на Ubuntu" id="target"></select>'+
            '<select id="access" aria-label="Доступ"><option value="read">Чтение</option><option value="write">Правки</option></select></div>'+
            '<details id="settings"><summary id="mode-label"></summary>'+
            '<label>Исполнитель<select id="model"></select></label><label id="review-field">Независимая проверка <select id="review-choice"></select></label>'+
            '<p class="note" id="reviewer"></p></details><p class="note" id="job-cost"></p></div>');
        node('access').onchange=()=>models(state.card,node('model').value,node('review-choice').value);
        node('model').onchange=()=>reviewChoices(state.card,node('review-choice').value);
        node('review-choice').onchange=modeLabel;
        node('target').onchange=()=>{
            accessOptions(state.card,'read');
            models(state.card,node('model').value,node('review-choice').value);
        };
        node('send').insertAdjacentHTML('beforebegin','<button id="templates" class="ghost">Шаблоны</button>');
        node('templates').onclick=templates;
        node('input').addEventListener('focus',()=>{node('settings').open=false});
        document.body.insertAdjacentHTML('beforeend','<dialog id="phone-modal"></dialog>');
        window.phoneBack=()=>{
            if(node('phone-modal').open){node('phone-modal').close();return true}
            if(!node('card').hidden){node('back').click();return true}
            return false;
        };
        screen('pairing');
    }
    function board(data) {
        if(alertTarget)queueMicrotask(openAlert);
        node('create-phone').disabled=!state.project;
        const monitor=node('monitor');
        const live=data.cards.filter(c=>c.running);
        monitor.hidden=!live.length;
        monitor.innerHTML=live.length?'<strong>Выполняются на Ubuntu · '+live.length+'</strong>':'';
        for(const row of live) {
            const item=document.createElement('button');
            item.textContent=(data.projects.find(p=>p.id===row.project)?.name||'')+' · '+row.title+' →';
            item.onclick=()=>openCard(row.id);
            monitor.append(item);
        }
    }
    function open(id) {
        lastOptions='';lastProof='';state.atBottom=true;
        node('dev-actions').hidden=true;
        node('settings').open=false;
        node('input').value=drafts.get(id)||'';grow();
        node('input').hidden=node('templates').hidden=node('job-options').hidden=true;
        node('report').hidden=true;node('card-progress').hidden=true;
        node('send').disabled=true;node('access').value='read';
        node('card-stage').textContent='';node('card-agent').textContent='';node('card-meta').textContent='';
    }
    function templates(){
        const id=state.cardID,input=node('input');
        const start=input.selectionStart,end=input.selectionEnd;
        modal('Шаблоны','<p class="note">Фраза попадёт в черновик. Отправки не будет.</p><div id="phrases"></div>');
        for(const [name,text] of [
            ['Проверить результат','Сверь результат с заданием. Что проверено и что осталось?'],
            ['Объяснить проще','Объясни результат простыми словами по-русски. Приведи пример.'],
            ['Следующий шаг','Предложи следующий шаг и объясни, зачем он нужен.']
        ]){
            const b=document.createElement('button');
            b.className='wide ghost route';b.textContent=name;
            b.onclick=()=>{
                if(state.cardID!==id||!state.card?.canStart||input.readOnly)return;
                const spaceBefore=/\S$/.test(input.value.slice(0,start)),spaceAfter=/^\S/.test(input.value.slice(end));
                input.setRangeText((spaceBefore?' ':'')+text+(spaceAfter?' ':''),start,end,'end');
                input.dispatchEvent(new Event('input',{bubbles:true}));
                node('phone-modal').close();input.focus();
            };
            node('phrases').append(b);
        }
    }
    function accessOptions(c,selected){
        const access=node('access');
        access.options.length=2;
        if(c.continueFrom?.project===node('target').value)
            access.add(new Option('Продолжить правки','continue'));
        access.value=selected;
        if(!access.value)access.value='read';
    }
    function engineerName(id){
        const match=/^gpt-([\d.]+)-([a-z]+)$/.exec(id);
        return match?'GPT-'+match[1]+' '+match[2][0].toUpperCase()+match[2].slice(1):id;
    }
    function reviewName(id){
        const match=/^claude-([a-z]+)-(\d+)-(\d+)$/.exec(id);
        return match?match[1][0].toUpperCase()+match[1].slice(1)+' '+match[2]+'.'+match[3]:id;
    }
    function models(c,selected=c.model,qa=c.reviewer||'') {
        const writing=node('access').value!=='read';
        const options=[...new Set([...Object.keys(c.models),...(c.catalog?.engineers||[])])].filter(m=>!writing||m!=='gpt-6-luna');
        if(!selected||(writing&&selected==='gpt-6-luna'))selected=writing?'gpt-6.1-terra':'gpt-6-luna';
        node('model').replaceChildren(...options.map(m=>new Option(engineerName(m),m)));
        if(!options.includes(selected))node('model').add(new Option(selected+' · недоступна',selected));
        node('model').value=selected;
        reviewChoices(c,qa);
    }
    function reviewChoices(c,selected) {
        const model=node('model').value;
        const choices=c.catalog?.engineers.includes(model)?c.catalog.reviewers:[];
        const automatic=c.models[model];
        const picker=node('review-choice');
        picker.replaceChildren(new Option(automatic?'Авто · '+reviewName(automatic):'Выберите Claude',''),...choices.map(id=>new Option(reviewName(id),id)));
        if(selected&&!choices.includes(selected))picker.add(new Option(selected+' · недоступна',selected));
        picker.value=selected;
        node('review-field').hidden=!choices.length&&!selected;
        modeLabel();
    }
    function modeLabel(){
        const model=node('model').value,qa=node('review-choice').value,c=state.card;
        if(!c||state.cardID!==c.id)return;
        const access=node('access').value;
        const target=node('target').value;
        const valid=qa?c.catalog?.engineers.includes(model)&&c.catalog.reviewers.includes(qa):c.models[model];
        node('mode-label').textContent='Модели · '+engineerName(model)+' → '+reviewName(qa||c.models[model]||'Выберите Claude')+(valid?'':' · проверьте выбор');
        const basis=access==='continue'?'От '+c.continueFrom?.commit.slice(0,10)+' · ':'';
        node('job-cost').textContent=basis+(access==='read'?'Только чтение':'Ветка на GitHub без слияния')+' · возможна оплата API';
        node('reviewer').textContent='Проверка · '+(qa||c.models[model]||'выберите модель');
        node('reviewer').hidden=!node('review-field').hidden;
        node('send').disabled=!target||!valid||!c.canStart||previewing||node('input').readOnly;
    }
    function report(p,earlier=[]){
        const host=node('report'),stamp=JSON.stringify([p,earlier]);
        if(lastProof===stamp)return;
        lastProof=stamp;host.hidden=!p;
        if(!p){host.replaceChildren();return}
        const opened=new Set([...host.querySelectorAll('details[open]')].map(e=>e.dataset.id));
        const roles=p.sessions||[];
        host.replaceChildren();host.classList.toggle('in-chat',!!p.inChat);
        const text=(tag,value,cls='')=>{
            const e=document.createElement(tag);e.className=cls;e.textContent=value;host.append(e);
        };
        if(!p.inChat){
            text('strong',p.live?'Ход работы':p.reason?'Работа остановилась':'Отчёты команды');
            if(p.verdict)text('p',({ACCEPT:'Проверяющий принял правки',BLOCK:'Правки отклонены',REPAIR:'Требуется доработка'})[p.verdict]||'Нет вердикта');
        }
        if(p.error||p.reason)text('p',p.error||p.reason,'issue');
        const info=document.createElement('details'),caption=document.createElement('summary');
        info.dataset.id='details';info.open=opened.has(info.dataset.id);
        caption.textContent='Подробности и полные отчёты';
        const meta=document.createElement('div');
        meta.className='job-id';
        meta.textContent=[p.project,p.model,p.qa,p.id,p.branch,p.commit,p.verdict].filter(Boolean).join('\n');
        info.append(caption,meta);
        function role(id,name,state,model,report){
            if(!p.inChat){
                const part=(!state||state==='completed')&&report?.trim();
                const first=part?part.split(/\n\s*\n/)[0].replace(/\s+/g,' '):stages[state]||'Нет отчёта';
                text('p',(names[name]||name)+' · '+(first.length>170?first.slice(0,167)+'…':first));
            }
            const item=document.createElement('details');item.dataset.id=id;item.open=opened.has(id);
            const summary=document.createElement('summary');summary.textContent=[names[name]||name,stages[state]||state].filter(Boolean).join(' · ');
            item.append(summary);
            const body=document.createElement('div');body.textContent=[model,report].filter(Boolean).join('\n\n');
            item.append(body);info.append(item);
        }
        roles.forEach(r=>role(r.id,r.role,r.state,r.model,r.report));
        Object.entries(p.reports||{}).forEach(([name,body])=>role(name,name,'','',body));
        if(earlier.length){
            const history=document.createElement('details'),head=document.createElement('summary');
            history.dataset.id='history';history.open=opened.has('history');
            head.textContent='Предыдущие задания без результата';history.append(head);
            for(const r of earlier){
                const line=document.createElement('p');line.textContent=(names[r.role]||r.role)+' · '+r.text;
                history.append(line);
            }
            info.append(history);
        }
        host.append(info);
    }
    function card(c,previous){
        node('dev-actions').hidden=!c.development;
        node('dev-actions').textContent=c.workPlan?.scope?'План ✓ · Ещё':'Разработка';
        const list=node('messages');
        const agent=node('card-agent');
        if(c.development&&agent.lastChild?.nodeType===Node.TEXT_NODE){
            agent.lastChild.textContent=c.agent?.toLowerCase()==='opencode'?'OpenCode':c.agent||'Ubuntu';
        }
        node('card-meta').hidden=!!c.proof||!!c.running;
        node('card-meta').textContent=c.status||'Ubuntu';
        node('stop').hidden=true;
        node('input').hidden=node('send').hidden=node('job-options').hidden=node('templates').hidden=!c.canStart;
        node('send').textContent='Проверить перед запуском';
        const signature=JSON.stringify([c.id,c.models,c.catalog,c.projects,c.canStart,c.continueFrom,c.after]);
        if(lastOptions!==signature){
            const same=Boolean(lastOptions);
            const project=same?node('target').value:c.defaultProject;
            lastOptions=signature;
            node('target').replaceChildren(new Option('Выберите проект',''),...c.projects.map(p=>new Option(p,p)));
            if(c.projects.includes(project))node('target').value=project;
            const keep=same&&c.canStart&&previous?.canStart&&previous?.continueFrom?.job===c.continueFrom?.job;
            accessOptions(c,keep?node('access').value:'read');
            if(same)models(c,node('model').value,node('review-choice').value);else models(c);
            if(c.canStart)grow();
        }
        if(!c.canStart&&!c.running){node('card-progress').hidden=false;node('card-progress').textContent='На Ubuntu идёт работа с карточкой.'}
        if(c.hasDraft&&!c.running){node('card-progress').hidden=false;node('card-progress').textContent='Есть черновик на Ubuntu. Закончите его на компьютере.'}
        const bottom=state.atBottom;
        report(c.proof,c.earlierNotes);
        if(bottom||!previous)list.scrollTop=list.scrollHeight;
    }
    function developmentMenu(direct=false){
        if(!state.card?.development||state.card.id!==state.cardID)return;
        const c=state.card,id=state.cardID,project=node('target').value||c.defaultProject;
        const after=node('access').value==='continue'?c.continueFrom.job:node('access').value==='write'?c.after||'':'';
        const dialog=node('phone-modal');
        const el=(tag,text='',cls='')=>{
            const x=document.createElement(tag);x.textContent=text;x.className=cls;return x;
        };
        function panel(title){
            modal(title,'<div id="dev-content"></div>');
            return node('dev-content');
        }
        const alive=box=>dialog.open&&box.isConnected&&state.cardID===id;
        function button(label,fn,primary=false){
            const b=el('button',label,'wide route '+(primary?'solid':'ghost'));
            b.onclick=async()=>{
                if(state.cardID!==id||b.disabled)return;
                b.disabled=true;
                try{await fn()}
                catch(e){if(dialog.open&&state.cardID===id){
                    node('popup-error').hidden=false;node('popup-error').textContent=e.message;
                }}
                finally{b.disabled=false}
            };
            return b;
        }
        async function lookup(box,op,extra={}){
            const status=el('p','Читаем GitHub…','note');box.append(status);
            try{
                const r=await request('/cards/'+id+'/development',{method:'POST',body:{op,project,after,...extra}});
                return alive(box)?r:null;
            }finally{status.remove()}
        }
        function append(text,source){
            if(!state.card?.canStart)throw new Error('Проверьте доступность карточки.');
            if(source){
                const old=sourceScopes.get(id);
                if(old&&(old.project!==source.project||old.sha!==source.sha))throw new Error('Выберите ту же версию или очистите черновик.');
                sourceScopes.set(id,source);
            }
            const input=node('input');input.value+=(input.value.trim()?'\n\n':'')+text;
            drafts.set(id,input.value);dialog.close();grow();input.focus();
        }
        function plan(){
            const box=panel('План работы'),t=el('textarea'),controls=el('div');
            t.rows=7;t.value=c.workPlan?.text||'';
            t.placeholder='Цель, шаги и критерии приёмки';
            if(c.workPlan?.scope)box.append(el('p','Согласовано · '+c.workPlan.scope.project+' · '+c.workPlan.scope.sha.slice(0,12)));
            async function save(text,scope=null){
                const result=await request('/cards/'+id+'/plan',{method:'POST',
                    body:{project,text,scope,previous:c.workPlan||null}});
                if(alive(box)){dialog.close();renderCard(result.card)}
            }
            t.oninput=()=>controls.replaceChildren();
            box.append(t,el('p','План хранится в карточке на Ubuntu. Черновик приостанавливает правки. Согласованный текст войдёт в следующие сообщения.','note'),
                button('Сохранить черновик',()=>{if(!t.value.trim())throw new Error('Введите план.');return save(t.value)}),
                button('Сверить версию',async()=>{
                    const text=t.value.trim();if(!text)throw new Error('Введите план.');
                    const result=await lookup(box,'scope');
                    if(!result||text!==t.value.trim())return;
                    const s=result.scope;
                    controls.replaceChildren(el('p',s.repo+' · '+(s.after?'после ACCEPT':s.base)+' · '+s.sha),
                        button('Согласовать план',()=>save(text,s),true));
                }),controls);
            if(c.workPlan)box.append(button('Убрать план',()=>save('')));
        }
        async function files(query=''){
            const box=panel('Файл проекта');
            const r=await lookup(box,'files',{query});if(!r)return;
            const q=el('input'),list=el('div');q.type='search';q.placeholder='Название или путь';q.value=query;
            q.oninput=()=>{
                const hits=r.files.filter(x=>x.toLowerCase().includes(q.value.toLowerCase()));
                list.replaceChildren(...hits.slice(0,80).map(path=>button(path,async()=>{
                    const file=await lookup(box,'file',{path,scope:r.scope});if(!file)return;
                    const v=panel(path),a=el('input'),b=el('input'),pre=el('pre'),lines=file.text.match(/[^\n]*\n|[^\n]+$/g)||[];
                    for(const n of [a,b]){n.type='number';n.min=1;n.max=lines.length}
                    a.value=1;b.value=Math.min(lines.length,30);
                    const sample=()=>{
                        const valid=a.valueAsNumber<=b.valueAsNumber&&a.validity.valid&&b.validity.valid;
                        pre.textContent=valid?lines.slice(a.valueAsNumber-1,b.valueAsNumber).join(''):'';
                    };
                    a.oninput=b.oninput=sample;sample();
                    v.append(el('p',file.scope.project+' · '+file.scope.sha.slice(0,12)+' · строк '+lines.length),
                        el('small','Первая строка'),a,el('small','Последняя строка'),b,pre,
                        button('Вставить в черновик',()=>{
                            const limit=state.card?.limits?.taskBytes||6000;
                            if(!pre.textContent.trim()||new TextEncoder().encode(pre.textContent).length>limit)
                                throw new Error('Выберите непустой фрагмент до '+limit+' байт.');
                            append('Материал · '+path+' · '+a.value+'–'+b.value+' · '+file.scope.sha+'\n'+pre.textContent,file.scope);
                        },true));
                })));
                if(!hits.length)list.append(el('p','Нет совпадений.'));
                if(hits.length>80)list.append(el('p','Первые 80 из '+hits.length+'. Уточните поиск.','note'));
            };
            q.oninput();box.append(q);
            if(r.partial)box.append(button('Уточнить поиск в репозитории',()=>files(q.value)));
            box.append(list);
        }
        async function inspect(p){
            const box=panel('Изменения и проверки'),r=await lookup(box,'review',p);
            if(!r)return;
            const ci={failure:'ошибка',success:'пройдено',partial:'с пропусками',pending:'выполняются',unknown:'нет полных данных'};
            box.append(el('p',p.commit.slice(0,12)+' · QA '+p.verdict+' · CI '+ci[r.ci.state]));
            if(r.head!==r.sha)box.append(el('p',r.head?'Ветка изменилась после ревью.':'Текущая версия не подтверждена.','issue'));
            if(r.pr){
                const link=el('a','PR #'+r.pr.number+' · '+r.pr.state);
                link.href='https://github.com/'+r.repo+'/pull/'+r.pr.number;
                box.append(link);
            }
            if(r.truncated)box.append(el('p','Показано до 100 файлов. Полный список доступен на GitHub.','note'));
            for(const test of r.ci.items)box.append(el('p',test.name+' · '+test.state,'note'));
            if(r.ci.failed.length&&c.canStart)box.append(button('Разобрать ошибки в черновике',()=>append(
                'Разбери ошибки CI для '+p.commit+'\n'+[...r.ci.failed,...r.ci.items.flatMap(x=>x.notes||[])].join('\n'))));
            for(const f of r.files){
                const item=el('details');item.append(el('summary',f.path+'  +'+f.added+' −'+f.deleted),
                    el('pre',f.patch||'Содержимое недоступно или скрыто.'));
                if(c.canStart)item.append(button('Замечание к файлу',()=>append(f.path+' · '+p.commit.slice(0,12)+'\n')));
                box.append(item);
            }
        }
        async function images(p){
            const box=panel('Снимки CI'),r=await lookup(box,'artifacts',p);if(!r)return;
            if(!r.items.length)box.append(el('p','Нет доступных артефактов для этого коммита.'));
            for(const item of r.items)box.append(button(item.name,async()=>{
                const data=await lookup(box,'images',{...p,artifact:item.id});if(!data)return;
                const view=panel('Сравнение снимков');
                if(!data.images.length)view.append(el('p','В архиве нет подходящих PNG.'));
                for(const im of data.images){
                    const img=el('img');img.src=im.src;img.alt=im.name;
                    view.append(el('p',im.name+' · '+im.width+' × '+im.height),img);
                }
            }));
        }
        async function fork(p){
            const box=panel('Новая карточка'),r=await lookup(box,'continue',p);if(!r)return;
            const board=state.board.projects.find(x=>x.name===p.project);
            if(!board)throw new Error('На Ubuntu нет доски этого проекта.');
            box.append(el('p',r.write?'Можно продолжить после ACCEPT от '+p.commit.slice(0,12)+'. Выберите «Правки» в новой карточке.':
                'Доступно чтение текущей версии со ссылкой на предыдущую. Задание сейчас не запустится.'));
            const requestID=crypto.randomUUID();
            box.append(button('Создать черновик',async()=>{
                const result=await request('/cards',{method:'POST',body:{requestID,fromCard:id,project:board.id,area:'Разработка',
                    job:p.job,write:r.write,commit:r.commit,title:'Продолжение'}});
                if(!alive(box))return;
                drafts.set(result.id,(r.write?'Продолжи с принятой версии ':'Изучи текущую версию. Предыдущий коммит ')+p.commit+'. ');
                dialog.close();await openCard(result.id);
            },true));
        }
        const box=panel('Разработка');
        if(c.canStart){
            box.append(button('@ Файл проекта',()=>files()),button(c.workPlan?.scope?'Согласованный план':'План работы',plan));
            if(direct===true)box.querySelector('button').click();
        }
        if(!c.revisions?.length)box.append(el('p','Здесь появятся проверенные изменения OpenCode.','note'));
        for(const v of c.revisions||[]){
            const p=v,row=el('details');
            row.append(el('summary',v.project+' · '+v.commit.slice(0,10)+' · '+v.verdict),button('Файлы и проверки',()=>inspect(p)),
                button('Снимки CI',()=>images(p)),button('Продолжить в новой карточке',()=>fork(p)));
            box.append(row);
        }
    }
    async function preview() {
        const id=state.cardID,text=node('input').value.trim();
        if(!id||previewing||!state.card?.canStart||node('send').disabled)return;
        if(!text){showIssue('Введите поручение.');return}
        const options=()=>JSON.stringify([node('target').value,node('access').value,node('model').value,
            node('review-choice').value,state.card?.continueFrom?.job,state.card?.after,sourceScopes.get(id)]);
        const selected=options(),access=node('access').value,prior=access==='continue'?state.card.continueFrom:null;
        const valid=()=>state.cardID===id&&state.card?.canStart&&node('input').value.trim()===text&&options()===selected;
        showIssue('');previewing=true;node('send').disabled=true;
        try {
            if(access==='continue'){
                if(!prior||prior.project!==node('target').value)throw new Error('Снова выберите исходную правку.');
                const check=await request('/cards/'+id+'/development',{method:'POST',body:{op:'continue',...prior}});
                if(!valid())return;
                if(!check.write||check.commit!==prior.commit)throw new Error('Продолжение от этой версии недоступно. Проверьте историю заданий на Ubuntu.');
            }
            const p=await request('/cards/'+id+'/preview',{method:'POST',body:{text,write:access!=='read',continueFrom:prior,
                model:node('model').value,reviewer:node('review-choice').value,project:node('target').value,source:sourceScopes.get(id)}});
            if(!valid())return;
            if(p.project!==node('target').value||!!p.repo!==(access!=='read')||
                (prior&&(p.continueFrom?.job!==prior.job||p.base!==prior.commit)))
                throw new Error('Основа правок не подтверждена. Обновите карточку.');
            const cap=p.limits?.maxCalls;
            const canLimit=Number.isInteger(cap)&&cap>0;
            modal('Проверка задания','<p>'+escaped(p.project)+' · '+(prior?'Продолжение от '+escaped(prior.commit.slice(0,10)):p.repo?'Правки':'Только чтение')+'</p>'+
                '<p class="note">'+escaped(p.model)+' · проверка '+escaped(p.qa)+'</p><pre>'+escaped(p.task)+'</pre>'+
                '<p class="note">'+new TextEncoder().encode(p.task).length+' из '+(Number(p.limits?.taskBytes)||6000)+' байт</p>'+
                (canLimit?'<label>Максимум вызовов Anthropic <input id="max-calls" type="text" inputmode="numeric" placeholder="1–'+cap+'"></label><p class="note">Оставьте пустым для обычных лимитов. Введённый предел включает служебные вызовы и может остановить ревью.</p>':'')+
                (p.specialists?'<label><input id="jev" type="checkbox"> Разрешить рекомендацию Jev</label>':'')+
                (p.repo?'<label><input type="checkbox" id="publish"> Разрешаю публикацию отдельной ветки в '+escaped(p.repo)+' от '+escaped(p.base)+'. Без слияния.</label>':'')+
                '<label><input type="checkbox" id="paid"> Подтверждаю один запуск и возможные расходы API.</label>',
                'Запустить',async dlg=>{
                    const raw=canLimit?node('max-calls').value:'';
                    if(raw!==''&&(!/^[1-9][0-9]*$/.test(raw)||Number(raw)>cap))
                        throw new Error('Введите целое число от 1 до '+cap+' или оставьте поле пустым.');
                    if(!node('paid').checked || (p.repo&&!node('publish').checked))throw new Error('Подтвердите условия запуска.');
                    if(!valid())throw new Error('Состояние изменилось. Обновите задачу.');
                    dlg.close();node('send').disabled=true;node('input').readOnly=true;
                    try{
                        const response=await request('/cards/'+id+'/start',{method:'POST',body:{paid:true,token:p.token,
                            publish:p.repo,jev:!!node('jev')?.checked,maxCalls:raw?Number(raw):undefined}});
                        drafts.delete(id);sourceScopes.delete(id);
                        if(state.cardID===id){node('input').value='';renderCard(response.card)}
                    }catch(error){
                        if(state.cardID===id){showIssue(error.message+' Проверьте результат перед новым запуском.');refresh()}
                    }finally{node('input').readOnly=false;if(state.cardID===id)modeLabel()}
                });
        } catch(error){if(state.cardID===id)showIssue(error.message)}
        finally{previewing=false;if(state.cardID===id)modeLabel()}
    }
    return {init,api:request,online:()=>paired && document.visibilityState==='visible',open,board,card,preview,offline,connected};
})();
