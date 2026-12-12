'use strict';

const STORE_KEY = 'buro-token';
const STORE_PROJECT = 'buro-project';
const el = (id) => document.getElementById(id);
const phone = window.UbuntuPhone;
const remote = phone || window.BuroRemote;

const state = {
    token: '',
    project: localStorage.getItem(STORE_PROJECT) || '',
    cardID: '',
    card: null,
    board: null,
    sending: false,
    localIssue: '',
    atBottom: true,
    poll: null
};

/* ---------- Подключение к Mac ---------- */

function readToken() {
    const asked = new URL(location.href).searchParams.get('token');
    if (asked) {
        localStorage.setItem(STORE_KEY, asked);
        history.replaceState({}, '', '/');
        return asked;
    }
    return localStorage.getItem(STORE_KEY) || '';
}

async function api(path, options = {}) {
    if (remote) return remote.api(path, options);
    const response = await fetch('/api' + path, {
        method: options.method || 'GET',
        headers: Object.assign({ Authorization: 'Bearer ' + state.token }, options.body ? { 'Content-Type': 'application/json' } : {}),
        body: options.body ? JSON.stringify(options.body) : undefined,
        cache: 'no-store'
    });
    const payload = await response.json().catch(() => ({}));
    if (response.status === 401) {
        state.token = '';
        localStorage.removeItem(STORE_KEY);
        screen('pairing');
        throw new Error(payload.error || 'Access code required.');
    }
    if (!response.ok) throw new Error(payload.error || 'Mac returned error ' + response.status);
    return payload;
}

function screen(name) {
    for (const id of ['pairing', 'board', 'card']) el(id).hidden = id !== name;
}

function link(status, online) {
    const node = el('link-state');
    node.textContent = status;
    node.classList.toggle('off', !online);
}

/* ---------- Разметка ответов ---------- */

function escaped(text) {
    return text.replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;').replace(/"/g, '&quot;');
}

function emphasis(text) {
    return text.replace(/\*\*([^*]+)\*\*/g, '<strong>$1</strong>')
        .replace(/(^|[\s(])\*([^*\n]+)\*/g, '$1<em>$2</em>');
}

const inlineTokens = /(?<code>\x60[^\x60]+\x60)|\[(?<label>[^\]\n]+)\]\((?:<(?<angle>[^>\n]+)>|(?<target>[^\s)]+))\)|https?:\/\/[^\s<>()]+|(?<path>(?<![\p{L}\p{N}_.@/%:\\-])\/?(?:[\p{L}\p{N}_%.-]+\/)*[\p{L}\p{N}_%.-]+\.[A-Za-z][A-Za-z0-9]*(?::\d+(?::\d+)?)?(?![\p{L}\p{N}_%/:-]|\.[\p{L}\p{N}]))/gu;
function fileLike(value) {
    const filename = /^(?:\/?(?:[^/:\n]+\/)*)[^/:\n]+\.[A-Za-z][A-Za-z0-9]*(?::\d+(?::\d+)?)?$/u;
    return filename.test(value) && (value.includes('/') || /:\d+$/.test(value));
}

function inline(text, highlightFiles) {
    let end = 0;
    let value = '';
    const fragments = [];
    for (const match of text.matchAll(inlineTokens)) {
        value += escaped(text.slice(end, match.index).replace(/\0/g, ''));
        end = match.index + match[0].length;
        const { code, label, angle, target, path } = match.groups;
        let html = escaped(match[0]);
        if (code) {
            const body = code.slice(1, -1);
            const attr = highlightFiles && fileLike(body) ? ' class="file-reference"' : '';
            html = '<code' + attr + '>' + escaped(body) + '</code>';
        } else if (label) {
            const url = angle || target;
            if (/^https?:\/\/[^\s]+$/i.test(url)) {
                html = '<a href="' + escaped(url) + '" target="_blank" rel="noreferrer">' + emphasis(escaped(label)) + '</a>';
            } else if (url.startsWith('/') || (highlightFiles && (url.startsWith('file:///') || fileLike(url)))) {
                const attr = highlightFiles ? ' class="file-reference"' : '';
                html = '<span' + attr + '>' + emphasis(escaped(label)) + '</span>';
            }
        } else if (highlightFiles && path && fileLike(path)) {
            html = '<span class="file-reference">' + html + '</span>';
        }
        value += '\0' + (fragments.push(html) - 1) + '\0';
    }
    value += escaped(text.slice(end).replace(/\0/g, ''));
    return emphasis(value).replace(/\0(\d+)\0/g, (_, index) => fragments[index]);
}

function markdown(source, highlightFiles = false) {
    const parts = String(source || '').split('```');
    let html = '';
    parts.forEach((part, index) => {
        if (index % 2) {
            html += '<pre><code>' + escaped(part.replace(/^[\w-]*\n/, '')) + '</code></pre>';
            return;
        }
        const lines = part.split('\n');
        let list = '';
        let paragraph = [];
        const flushParagraph = () => {
            if (paragraph.length) html += '<p>' + inline(paragraph.join('\n'), highlightFiles).replace(/\n/g, '<br>') + '</p>';
            paragraph = [];
        };
        const flushList = () => {
            if (list) { html += '</' + list + '>'; list = ''; }
        };
        for (const line of lines) {
            const heading = line.match(/^(#{1,6})\s+(.*)$/);
            const bullet = line.match(/^\s*[-*+]\s+(.*)$/);
            const numbered = line.match(/^\s*\d+[.)]\s+(.*)$/);
            const quote = line.match(/^>\s?(.*)$/);
            if (heading) {
                flushParagraph(); flushList();
                html += '<h3>' + inline(heading[2], highlightFiles) + '</h3>';
            } else if (bullet || numbered) {
                flushParagraph();
                const kind = bullet ? 'ul' : 'ol';
                if (list !== kind) { flushList(); list = kind; html += '<' + kind + '>'; }
                html += '<li>' + inline((bullet || numbered)[1], highlightFiles) + '</li>';
            } else if (quote) {
                flushParagraph(); flushList();
                const text = quote[1].replace(/^\[!\s*[^\]]+\]\s*/, '');
                if (text.trim()) html += '<blockquote>' + inline(text, highlightFiles) + '</blockquote>';
            } else if (!line.trim()) {
                flushParagraph(); flushList();
            } else {
                flushList();
                paragraph.push(line);
            }
        }
        flushParagraph();
        flushList();
    });
    return html;
}

/* ---------- Доска ---------- */

function moment(value) {
    if (!value) return '';
    const date = new Date(value);
    const today = new Date();
    const sameDay = date.toDateString() === today.toDateString();
    return date.toLocaleString(phone ? 'ru' : 'en', sameDay
        ? { hour: '2-digit', minute: '2-digit' }
        : { day: 'numeric', month: 'short', hour: '2-digit', minute: '2-digit' });
}

function clock(seconds) {
    const total = Math.max(0, Math.round(seconds));
    const minutes = Math.floor(total / 60);
    if (minutes < 60) return minutes + ' мин ' + String(total % 60).padStart(2, '0') + ' с';
    return Math.floor(minutes / 60) + ' ч ' + String(minutes % 60).padStart(2, '0') + ' мин';
}

function avatar(photo, color) {
    if (!photo) return '<span class="avatar" style="background:' + (color || 'var(--panel)') + '"></span>';
    return '<img class="avatar" src="/portrait/' + encodeURIComponent(photo) + '" alt="">';
}

function runClock(card, className = '') {
    const styling = className ? ' class="' + className + '"' : '';
    if (card.paused) return '<span' + styling + '>Пауза ' + clock(card.run ?? 0) + '</span>';
    if (!card.started) return '';
    const time = clock((Date.now() - new Date(card.started).getTime()) / 1000);
    return '<span' + styling + ' data-started="' + escaped(card.started) + '">' + time + '</span>';
}

function renderBoard(board) {
    state.board = board;
    document.documentElement.dataset.theme = board.app.theme || 'dark';
    const projects = board.projects;
    if (!projects.some((item) => item.id === state.project)) state.project = projects.length ? projects[0].id : '';
    const picker = el('project');
    picker.innerHTML = projects.map((item) => '<option value="' + item.id + '">' + escaped(item.name) + '</option>').join('');
    picker.value = state.project;
    const cards = board.cards.filter((card) => card.project === state.project);
    const notes = [];
    if (board.waiting) notes.push('Ждут ответа · ' + board.waiting);
    const pending = projects.find((item) => item.id === state.project)?.pending ?? board.pending;
    if (pending) notes.push('В очереди · ' + pending);
    const running = cards.filter((card) => card.running).length;
    if (running) notes.push('В работе · ' + running);
    el('board-note').textContent = notes.join(' · ') || (phone ? 'Задач в проекте · ' + cards.length : 'Version ' + board.app.version + ' on Mac');
    if (phone) phone.board(board);
    el('board-empty').hidden = cards.length > 0;

    let html = '';
    for (const stage of board.stages) {
        const group = cards.filter((card) => card.stage === stage.name);
        if (!group.length) continue;
        html += '<div class="stage-title" style="color:' + stage.color + '">' + escaped(stage.name) +
            '<span class="stage-count">' + group.length + '</span></div>';
        html += group.map(taskCard).join('');
    }
    el('stages').innerHTML = html;
    for (const node of el('stages').querySelectorAll('.task')) {
        node.onclick = () => openCard(node.dataset.id);
    }
}


function taskCard(card) {
    const marks = [];
    if (Number(card.approvals)>0) marks.push('<span class="mark ask">Нужно подтверждение</span>');
    if (card.waitingForAnswer && !card.approvals) marks.push('<span class="mark ask">Вопрос для вас</span>');
    if (card.starred) marks.push('<span class="mark">★</span>');
    if (card.running) marks.push('<span class="mark live">' + escaped(card.progress || 'В работе') + '</span>');
    if (card.liveRoles) marks.push('<span class="mark">Роли · ' + Number(card.doneRoles) + ' из ' + Number(card.liveRoles) + '</span>');
    const timer = runClock(card, 'mark');
    if (timer) marks.push(timer);
    if (card.unread) marks.push('<span class="mark">Не прочитано</span>');
    if (card.reference) marks.push('<span class="mark">' + escaped(card.reference) + '</span>');
    const button = '<button class="task' + (card.unread ? ' unread' : '') + '" data-id="' + card.id + '">' +
        '<span class="task-head">' + avatar(card.photo, card.color) +
        '<span class="chip">' + escaped(card.agent) + ' · ' + escaped(card.area) + '</span>' +
        '<span class="note" style="margin-left:auto">' + moment(card.updated) + '</span></span>' +
        '<div class="task-title">' + escaped(card.title) + '</div>' +
        (card.preview ? '<div class="task-preview">' + escaped(card.preview) + '</div>' : '') +
        (marks.length ? '<div class="marks">' + marks.join('') + '</div>' : '') +
        '</button>';
    return button;
}

/* ---------- Карточка ---------- */

function renderCard(card) {
    const previous = state.card;
    state.card = card;
    state.cardID = card.id;
    el('card-title').textContent = card.title;
    el('card-agent').innerHTML = avatar(card.photo, card.color) + escaped(card.agent + ' · ' + card.area);
    const stage = (state.board?.stages || []).find((item) => item.name === card.stage);
    const badge = el('card-stage');
    badge.textContent = card.stage;
    badge.style.color = stage ? stage.color : 'var(--muted)';
    el('card-meta').textContent = [card.engine, card.model, card.mode, card.access,
        card.worked ? 'Всего ' + clock(card.worked) : ''].filter(Boolean).join(' · ');

    const progress = el('card-progress');
    progress.hidden = !card.running && !card.paused && !card.queued.length;
    progress.innerHTML = [card.running ? escaped(card.progress || 'В работе') : '',
        runClock(card),
        card.queued.length ? 'В очереди · ' + card.queued.length : ''].filter(Boolean).join(' · ');
    el('stop').hidden = !card.running;
    el('send').textContent = card.waitingAnswer ? 'Reply' : (card.running ? 'Queue' : 'Send');
    const issue = el('card-issue');
    issue.hidden = !card.issue && !state.localIssue;
    issue.textContent = state.localIssue || card.issue || '';

    const changed = !previous || previous.id !== card.id ||
        previous.messages.length !== card.messages.length ||
        previous.messages.at(-1)?.text !== card.messages.at(-1)?.text ||
        previous.detail !== card.detail;
    if (changed) {
        let html = card.detail ? '<div class="msg system"><div class="msg-head">Описание задачи</div><div class="bubble">' +
            markdown(card.detail) + '</div></div>' : '';
        html += card.messages.map(bubble).join('');
        el('thread').innerHTML = html;
        if (state.atBottom || !previous || previous.id !== card.id) toBottom();
    }
    if (phone) phone.card(card, previous);
    renderApproval(card);
    if (card.unread) api('/cards/' + card.id + '/viewed', { method: 'POST', body: { resultID: card.resultID } }).catch(() => {});
}

function bubble(message) {
    const head = [escaped(message.author), escaped(message.details), moment(message.time)].filter(Boolean).join(' · ');
    const files = message.files.length ? '<div class="files">Вложения · ' + escaped(message.files.join(', ')) + '</div>' : '';
    return '<div class="msg ' + message.kind + '">' +
        '<div class="msg-head">' + (message.kind === 'agent' && message.photo ? avatar(message.photo) : '') + head + '</div>' +
        '<div class="bubble' + (message.question ? ' question' : '') + '">' + markdown(message.text, message.kind === 'agent') + files + '</div></div>';
}

function renderApproval(card) {
    const panel = el('approval');
    const request = card.approvals[0];
    panel.hidden = !request;
    if (!request) return;
    panel.innerHTML = '<h3>' + escaped(request.engine + ' · ' + request.title) + '</h3>' +
        (request.reason ? '<p>' + escaped(request.reason) + '</p>' : '') +
        '<pre>' + escaped(request.details) + '</pre>' +
        (card.approvals.length > 1 ? '<p>More requests: ' + (card.approvals.length - 1) + '</p>' : '') +
        '<div class="row"><button class="no">Decline</button><button class="yes">Allow</button></div>';
    panel.querySelector('.yes').onclick = () => decide(request.token, true);
    panel.querySelector('.no').onclick = () => decide(request.token, false);
}

async function decide(token, allow) {
    const id = state.cardID;
    for (const node of el('approval').querySelectorAll('button')) node.disabled = true;
    try {
        const answer = await api('/cards/' + id + '/approval', { method: 'POST', body: { token, allow } });
        if (state.cardID === id && answer.card) renderCard(answer.card);
        if (state.cardID === id && !answer.card) refresh();
    } catch (error) {
        if (state.cardID === id) showIssue(error.message);
    }
}

function showIssue(text) {
    state.localIssue = text || '';
    const issue = el('card-issue');
    issue.hidden = !text;
    issue.textContent = text || '';
}

function toBottom() {
    const list = el('messages');
    list.scrollTop = list.scrollHeight;
    state.atBottom = true;
}

async function openCard(id) {
    state.cardID = id;
    state.card = null;
    screen('card');
    el('thread').innerHTML = '';
    el('card-title').textContent = state.board?.cards.find((card) => card.id === id)?.title || '';
    el('approval').hidden = true;
    el('stop').hidden = true;
    showIssue('');
    if (phone) phone.open(id);
    else if (remote) {
        const pending = pendingMessage(id);
        el('input').value = pending?.text || '';
        el('input').readOnly = Boolean(pending);
        if (pending) showIssue('Delivery unconfirmed. Tap Send to retry the same message.');
        grow();
    }
    try {
        const card = await api('/cards/' + id);
        if (state.cardID === id) renderCard(card);
    } catch (error) {
        showIssue(error.message);
    }
    restartPoll();
}

function pendingKey(id) { return 'buro-pending-' + id; }
function pendingMessage(id) { return JSON.parse(localStorage.getItem(pendingKey(id)) || 'null'); }

async function send() {
    if (phone) return phone.preview();
    const field = el('input');
    const text = field.value.trim();
    const id = state.cardID;
    if (!id || !text || state.sending) return;
    if (remote && !remote.online()) {
        showIssue('Mac offline. Your message has not been sent.');
        return;
    }
    state.sending = true;
    el('send').disabled = true;
    showIssue('');
    try {
        let body = { text };
        if (remote) {
            body = pendingMessage(id) || { text, requestID: crypto.randomUUID() };
            localStorage.setItem(pendingKey(id), JSON.stringify(body));
            field.readOnly = true;
        }
        const answer = await api('/cards/' + id + '/message', { method: 'POST', body });
        if (remote) localStorage.removeItem(pendingKey(id));
        if (state.cardID !== id) return;
        field.readOnly = false;
        field.value = '';
        grow();
        state.atBottom = true;
        if (answer.card) renderCard(answer.card);
        else refresh();
        toBottom();
    } catch (error) {
        if (remote && error.received) localStorage.removeItem(pendingKey(id));
        if (state.cardID === id) {
            if (remote) field.readOnly = Boolean(pendingMessage(id));
            showIssue(error.message);
        }
    } finally {
        state.sending = false;
        el('send').disabled = false;
    }
}

function grow() {
    const field = el('input');
    field.style.height = 'auto';
    field.style.height = Math.min(field.scrollHeight, Math.round(window.innerHeight * 0.4)) + 'px';
}

/* ---------- Обновление ---------- */

async function refresh() {
    try {
        if (!el('card').hidden && state.cardID) {
            const id = state.cardID;
            const card = await api('/cards/' + id);
            if (state.cardID === id) renderCard(card);
        } else if (!el('board').hidden) {
            const data = await api('/board');
            if (!el('board').hidden) renderBoard(data);
        }
        if (phone) phone.connected();
        link(phone ? 'Ubuntu в сети' : 'Mac online', true);
    } catch (error) {
        if (phone) { phone.offline(error); return; }
        link(error.message.includes('access code') ? 'Access code required' : 'Mac offline', false);
    }
}

function restartPoll() {
    const generation = state.generation = (state.generation || 0) + 1;
    clearTimeout(state.poll);
    const tick = async () => {
        // Пока доску ни разу не показали, обновляем и в фоне: иначе экран останется пустым.
        if ((state.token || remote?.online()) && (document.visibilityState === 'visible' || !state.board)) await refresh();
        if (generation !== state.generation) return;
        const quick = state.card?.running || state.board?.cards?.some((card) => card.running);
        state.poll = setTimeout(tick, quick ? 1500 : 3000);
    };
    state.poll = setTimeout(tick, 400);
}

setInterval(() => {
    for (const node of document.querySelectorAll('[data-started]')) {
        node.textContent = clock((Date.now() - new Date(node.dataset.started).getTime()) / 1000);
    }
}, 1000);

/* ---------- Запуск ---------- */

el('project').onchange = (event) => {
    state.project = event.target.value;
    localStorage.setItem(STORE_PROJECT, state.project);
    if (state.board) renderBoard(state.board);
};
el('board-refresh').onclick = refresh;
el('back').onclick = () => {
    state.cardID = '';
    state.card = null;
    screen('board');
    refresh();
    restartPoll();
};
el('send').onclick = send;
el('stop').onclick = async () => {
    try {
        const id = state.cardID;
        const answer = await api('/cards/' + id + '/stop', { method: 'POST', body: { runID: state.card?.runID } });
        if (state.cardID === id && answer.card) renderCard(answer.card);
        if (state.cardID === id && !answer.card) refresh();
    } catch (error) {
        showIssue(error.message);
    }
};
el('input').oninput = grow;
el('messages').onscroll = () => {
    const list = el('messages');
    state.atBottom = list.scrollHeight - list.scrollTop - list.clientHeight < 80;
};
if (!remote) el('pairing-send').onclick = () => {
    const value = el('pairing-input').value.trim();
    const found = value.match(/[0-9a-f]{32,}/i);
    const issue = el('pairing-issue');
    if (!found) {
        issue.hidden = false;
        issue.textContent = 'The link has no access code. Copy the full link from your Mac.';
        return;
    }
    issue.hidden = true;
    state.token = found[0];
    localStorage.setItem(STORE_KEY, state.token);
    screen('board');
    restartPoll();
};
document.addEventListener('visibilitychange', () => {
    if (document.visibilityState === 'visible') refresh();
});

if (phone) phone.init();
else if (remote) {
    el('pairing-hint').textContent = 'On the Mac open Mobile access, choose Internet, then Connect Android.';
    el('pairing-input').placeholder = 'Or paste the pairing link from your Mac';
    el('pairing-send').textContent = 'Connect using link';
    el('pairing-send').disabled = true;
    el('remote-scan').hidden = false;
    window.addEventListener('buro-remote-status', (event) => {
        const { approved, online, message } = event.detail;
        if (!approved) {
            state.cardID = '';
            state.card = null;
            state.board = null;
            screen('pairing');
        } else if (!el('pairing').hidden) {
            screen('board');
        }
        link(online ? 'Mac online' : 'Mac offline', online);
        el('board-note').textContent = message || '';
        if (online) restartPoll();
    });
    screen('pairing');
} else {
    state.token = readToken();
    screen(state.token ? 'board' : 'pairing');
    if (state.token) restartPoll();
}
