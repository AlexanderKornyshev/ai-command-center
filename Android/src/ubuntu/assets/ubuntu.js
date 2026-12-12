'use strict';
// Direct Android transport. Only the native Activity sees the pairing key.
window.UbuntuPhone = (() => {
    const pending = new Map(), drafts = new Map();
    const names = {'chief-reviewer':'Ведущий','project-scout':'Анализ проекта','code-builder':'Разработка',
        'independent-qa':'Независимая проверка','research-analyst':'Исследование','fact-checker':'Проверка фактов',
        'release-auditor':'Аудит выпуска'};
    const stages = {running:'Работает',completed:'Готово',interrupted:'Прервано',unknown:'Нет данных',
        failed:'Ошибка',cancelled:'Отменено',waiting:'В очереди',assigned:'Назначено',waiting_confirmation:'Ждёт подтверждения'};
    let port, paired=false, config, lastOptions, lastProof, loading=false, previewing=false;
    const node=id=>document.getElementById(id);
    function call(kind,values={}) {
        return new Promise((resolve,reject)=>{
            if (!port) return reject(new Error('Канал Android ещё не готов.'));
            const id=crypto.randomUUID();
            const timer=setTimeout(()=>{pending.delete(id);reject(new Error('Ubuntu не ответила. Обновите карточку.'))},20000);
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
            state.card=null;state.board=null;state.cardID='';drafts.clear();
            node('thread').replaceChildren();node('stages').replaceChildren();
            node('input').value='';node('report').replaceChildren();
            node('phone-modal').close();screen('pairing');return;
        }
        screen('board');
        node('network').textContent=config.options[config.selected]+' ▾';
        link('Подключение…',false);
        restartPoll();
    }
    window.addEventListener('message',async event=>{
        if (port || event.data!=='buro-android' || !event.ports[0]) return;
        port=event.ports[0];
        port.onmessage=event=>{
            const {id,value}=JSON.parse(event.data);
            if (id==='pair') {connection(value);return}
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
    function network(){
        modal('Подключение к Ubuntu','<p class="note">Выберите сеть, доступную на обоих устройствах.</p>'+
            config.options.map((x,i)=>'<button class="wide ghost route" data-index="'+i+'">'+(i===config.selected?'✓ ':'')+escaped(x)+'</button>').join('')+
            '<p class="note">Для полного отзыва доступа откройте «Доступ с телефона» на Ubuntu.</p>',
            'Забыть привязку',async()=>connection(await call('forget')));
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
        node('input').placeholder='Поручение для OpenCode';
        node('input').addEventListener('input',()=>{if(state.cardID)drafts.set(state.cardID,node('input').value)});
        node('thread').insertAdjacentHTML('afterend','<div id="report" hidden></div>');
        node('input').insertAdjacentHTML('beforebegin','<details id="settings"><summary id="mode-label"></summary>'+
            '<label>Проект на Ubuntu<select id="target"></select></label><div class="bar-line">'+
            '<select id="access" aria-label="Доступ"><option value="read">Чтение</option><option value="write">Правки</option></select>'+
            '<select aria-label="Модель" id="model"></select></div><label id="review-field">Claude для ревью <select id="review-choice"></select></label><p class="note" id="reviewer"></p></details>');
        node('access').onchange=()=>models(state.card,node('model').value,node('review-choice').value);
        node('model').onchange=()=>reviewChoices(state.card,node('review-choice').value);
        node('review-choice').onchange=modeLabel;node('target').onchange=modeLabel;
        node('send').textContent='Проверить задание';
        document.body.insertAdjacentHTML('beforeend','<dialog id="phone-modal"></dialog>');
        window.phoneBack=()=>{
            if(node('phone-modal').open){node('phone-modal').close();return true}
            if(!node('card').hidden){node('back').click();return true}
            return false;
        };
        screen('pairing');
    }
    function board(data) {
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
        node('settings').open=false;
        node('input').value=drafts.get(id)||'';grow();
        node('input').hidden=true;node('settings').hidden=true;
        node('report').hidden=true;node('card-progress').hidden=true;
        node('send').disabled=true;node('access').value='read';
        node('card-stage').textContent='';node('card-agent').textContent='';node('card-meta').textContent='';
    }
    function models(c,selected=c.model,qa=c.reviewer||'') {
        const writing=node('access').value==='write';
        const options=[...new Set([...Object.keys(c.models),...(c.catalog?.engineers||[])])].filter(m=>!writing||m!=='gpt-6-luna');
        if(!selected||(writing&&selected==='gpt-6-luna'))selected=writing?'gpt-6.1-terra':'gpt-6-luna';
        node('model').replaceChildren(...options.map(m=>new Option(m,m)));
        if(!options.includes(selected))node('model').add(new Option(selected+' · недоступна',selected));
        node('model').value=selected;
        reviewChoices(c,qa);
    }
    function reviewChoices(c,selected) {
        const model=node('model').value;
        const choices=c.catalog?.engineers.includes(model)?c.catalog.reviewers:[];
        const automatic=c.models[model];
        const picker=node('review-choice');
        picker.replaceChildren(new Option(automatic?'Авто · '+automatic:'Выберите Claude',''),...choices.map(id=>new Option(id,id)));
        if(selected&&!choices.includes(selected))picker.add(new Option(selected+' · недоступна',selected));
        picker.value=selected;
        node('review-field').hidden=!choices.length&&!selected;
        modeLabel();
    }
    function modeLabel(){
        const model=node('model').value,qa=node('review-choice').value,c=state.card;
        const access=node('access').selectedOptions[0].textContent;
        const target=node('target').value;
        const valid=qa?c.catalog?.engineers.includes(model)&&c.catalog.reviewers.includes(qa):c.models[model];
        node('mode-label').textContent=['OpenCode',access,target||'Выберите проект',model].filter(Boolean).join(' · ');
        node('reviewer').textContent='Проверка · '+(qa||c.models[model]||'выберите модель');
        node('reviewer').hidden=!node('review-field').hidden;
        node('send').disabled=!target||!valid||!c.canStart||previewing;
    }
    function report(p){
        const host=node('report'),stamp=JSON.stringify(p);
        if(lastProof===stamp)return;
        lastProof=stamp;host.hidden=!p;
        if(!p){host.replaceChildren();return}
        const opened=new Set([...host.querySelectorAll('details[open]')].map(e=>e.dataset.id));
        const roles=p.sessions||[];
        host.replaceChildren();
        const text=(tag,value,cls='')=>{
            const e=document.createElement(tag);e.className=cls;e.textContent=value;host.append(e);
        };
        text('strong',p.live?'Выполнение на Ubuntu':'Результат OpenCode');
        text('p',[p.project,p.model,p.qa].filter(Boolean).join(' · '),'note');
        if(p.id)text('p','Задание · '+p.id,'job-id');
        if(p.verdict)text('b',({ACCEPT:'Правки приняты',BLOCK:'Правки отклонены',REPAIR:'Требуется доработка'})[p.verdict]+' · '+p.verdict);
        if(p.branch)text('p',p.branch,'job-id');
        if(p.error||p.reason)text('p',p.error||p.reason,'issue');
        if(roles.length)text('p','Роли · завершено '+roles.filter(r=>r.state==='completed').length+' из '+roles.length,'note');
        function role(id,name,state,model,report){
            const item=document.createElement('details');item.dataset.id=id;item.open=opened.has(id);
            const summary=document.createElement('summary');summary.textContent=[names[name]||name,stages[state]||state].filter(Boolean).join(' · ');
            item.append(summary);
            const body=document.createElement('div');body.textContent=[model,report].filter(Boolean).join('\n\n');
            item.append(body);host.append(item);
        }
        roles.forEach(r=>role(r.id,r.role,r.state,r.model,r.report));
        Object.entries(p.reports||{}).forEach(([name,body])=>role(name,name,'','',body));
    }
    function card(c,previous){
        const list=node('messages');
        node('card-meta').textContent=c.status||'Ubuntu';
        node('stop').hidden=true;
        node('input').hidden=node('send').hidden=node('settings').hidden=!c.canStart;
        node('send').textContent='Проверить задание';
        const signature=JSON.stringify([c.id,c.models,c.catalog,c.projects,c.canStart]);
        if(lastOptions!==signature){
            const same=Boolean(lastOptions);
            const project=same?node('target').value:c.defaultProject;
            lastOptions=signature;
            node('target').replaceChildren(new Option('Выберите проект',''),...c.projects.map(p=>new Option(p,p)));
            if(c.projects.includes(project))node('target').value=project;
            if(!node('target').value&&c.canStart)node('settings').open=true;
            if(same)models(c,node('model').value,node('review-choice').value);else models(c);
        }
        if(!c.canStart&&!c.running){node('card-progress').hidden=false;node('card-progress').textContent='На Ubuntu идёт работа с карточкой.'}
        if(c.hasDraft&&!c.running){node('card-progress').hidden=false;node('card-progress').textContent='Есть черновик на Ubuntu. Закончите его на компьютере.'}
        const bottom=state.atBottom;
        report(c.proof);
        if(bottom||!previous)list.scrollTop=list.scrollHeight;
    }
    async function preview() {
        const id=state.cardID,text=node('input').value.trim();
        if(!id||previewing||!state.card?.canStart)return;
        if(!text){showIssue('Введите поручение.');return}
        showIssue('');previewing=true;node('send').disabled=true;
        try {
            const p=await request('/cards/'+id+'/preview',{method:'POST',body:{text,write:node('access').value==='write',
                model:node('model').value,reviewer:node('review-choice').value,project:node('target').value}});
            if(state.cardID!==id||node('input').value.trim()!==text)return;
            modal('Проверка задания','<p>'+escaped(p.project)+' · '+(p.repo?'Правки':'Только чтение')+'</p>'+
                '<p class="note">'+escaped(p.model)+' · проверка '+escaped(p.qa)+'</p><pre>'+escaped(p.task)+'</pre>'+
                (p.specialists?'<label><input id="jev" type="checkbox"> Разрешить рекомендацию Jev</label>':'')+
                (p.repo?'<label><input type="checkbox" id="publish"> Разрешаю публикацию отдельной ветки в '+escaped(p.repo)+' от '+escaped(p.base)+'. Без слияния.</label>':'')+
                '<label><input type="checkbox" id="paid"> Подтверждаю один запуск и возможные расходы API.</label>',
                'Запустить',async dlg=>{
                    if(!node('paid').checked || (p.repo&&!node('publish').checked))throw new Error('Подтвердите условия запуска.');
                    if(state.cardID!==id||!state.card?.canStart)throw new Error('Состояние изменилось. Обновите задачу.');
                    dlg.close();node('send').disabled=true;node('input').readOnly=true;
                    try{
                        const response=await request('/cards/'+id+'/start',{method:'POST',body:{paid:true,token:p.token,
                            publish:p.repo,jev:!!node('jev')?.checked}});
                        drafts.delete(id);
                        if(state.cardID===id){node('input').value='';renderCard(response.card)}
                    }catch(error){
                        if(state.cardID===id){showIssue(error.message+' Проверьте результат перед новым запуском.');refresh()}
                    }finally{node('input').readOnly=false;if(state.cardID===id)modeLabel()}
                });
        } catch(error){if(state.cardID===id)showIssue(error.message)}
        finally{previewing=false;if(state.cardID===id)modeLabel()}
    }
    return {init,api:request,online:()=>paired,open,board,card,preview,offline,connected};
})();
