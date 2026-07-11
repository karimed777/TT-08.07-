// ══════════════════════════════════════════════════════════════════════════
//  UI-хелперы: тосты, модалки, confirm, prompt
// ══════════════════════════════════════════════════════════════════════════
const UI = (() => {
  const host = () => document.getElementById('overlay-host');

  function toast(text, kind = '') {
    let box = document.getElementById('toasts');
    if (!box) { box = document.createElement('div'); box.id = 'toasts'; document.body.appendChild(box); }
    const t = document.createElement('div');
    t.className = 'toast ' + kind; t.textContent = text;
    box.appendChild(t);
    setTimeout(() => t.remove(), 2600);
  }

  function modal({ title, body, okText = 'ОК', cancelText = 'Отмена', onOk, onMount }) {
    const back = document.createElement('div');
    back.className = 'modal-backdrop';
    back.innerHTML = `
      <div class="modal">
        <h3>${title}</h3>
        <div class="modal-body">${body || ''}</div>
        <div class="modal-actions">
          <button class="btn btn-ghost" data-cancel>${cancelText}</button>
          <button class="btn btn-primary" data-ok>${okText}</button>
        </div>
      </div>`;
    host().appendChild(back);
    const root = back.querySelector('.modal');
    const close = () => back.remove();
    back.querySelector('[data-cancel]').onclick = close;
    back.onclick = (e) => { if (e.target === back) close(); };
    back.querySelector('[data-ok]').onclick = () => {
      const keep = onOk ? onOk(root) : true;
      if (keep !== false) close();
    };
    if (onMount) onMount(root);
    return { close, root };
  }

  function confirm(text, onYes) {
    modal({
      title: 'Подтверждение', body: `<p style="margin:0;color:#555">${text}</p>`,
      okText: 'Да', onOk: () => { onYes(); return true; }
    });
  }

  function prompt(title, value, onOk) {
    modal({
      title,
      body: `<div class="row"><input id="prompt-input" type="text" value="${(value || '').replace(/"/g, '&quot;')}" style="flex:1"></div>`,
      onMount: (r) => { const i = r.querySelector('#prompt-input'); i.focus(); i.select(); i.onkeydown = (e) => { if (e.key === 'Enter') r.querySelector('[data-ok]').click(); }; },
      onOk: (r) => { onOk(r.querySelector('#prompt-input').value.trim()); return true; }
    });
  }

  return { toast, modal, confirm, prompt };
})();

// ══════════════════════════════════════════════════════════════════════════
//  Роутер
// ══════════════════════════════════════════════════════════════════════════
const view = () => document.getElementById('view');
let VENUES = [];

async function ensureVenues() {
  if (VENUES.length) return VENUES;
  try { VENUES = await API.venues(); } catch { VENUES = []; }
  return VENUES;
}

function setActiveTab(tab) {
  document.querySelectorAll('.topnav a').forEach(a => a.classList.toggle('active', a.dataset.tab === tab));
}

async function route() {
  const hash = location.hash || '#/layouts';
  view().classList.toggle('editor-view', hash.startsWith('#/editor') || hash.startsWith('#/event-editor'));

  if (hash.startsWith('#/editor')) {
    setActiveTab('layouts');
    const id = hash.split('/')[2];
    await openLayoutEditor(id);
  } else if (hash.startsWith('#/event-editor/')) {
    setActiveTab('events');
    const eventId = hash.split('/')[2];
    await openEventEditor(eventId);
  } else if (hash.startsWith('#/event-form')) {
    setActiveTab('events');
    const id = hash.split('/')[2];
    await renderEventForm(id);
  } else if (hash.startsWith('#/events')) {
    setActiveTab('events');
    await renderEvents();
  } else if (hash.startsWith('#/validators')) {
    setActiveTab('validators');
    await renderValidators();
  } else {
    setActiveTab('layouts');
    await renderLayouts();
  }
}

// ── Контролёры (аккаунты для приложения-сканера tt_scan) ────────────────
async function renderValidators() {
  const v = view();
  v.innerHTML = `
    <div class="page">
      <div class="page-head">
        <h1>Контролёры</h1>
        <button class="btn btn-primary" id="new-validator">＋ Создать контролёра</button>
      </div>
      <p class="muted" style="margin:-8px 0 20px;color:var(--ink-2)">
        Аккаунты для приложения-сканера (проверка билетов на входе). Выдайте контролёру
        его email и пароль — он войдёт в приложение-сканер и будет сканировать QR билетов
        своего мероприятия.
      </p>
      <div id="validators-list"><div class="empty">Загрузка…</div></div>

      <h2 style="margin:32px 0 6px;font-size:19px">Двойные проходы</h2>
      <p class="muted" style="margin:0 0 16px;color:var(--ink-2)">
        Один билет отсканирован двумя устройствами (обычно из-за офлайн-режима).
        Действует правило first-scan-wins: проход засчитан тому, кто отсканировал раньше,
        второй скан фиксируется здесь для разбора.
      </p>
      <div id="conflicts-list"><div class="empty">Загрузка…</div></div>
    </div>`;

  v.querySelector('#new-validator').onclick = () => openValidatorForm();

  renderScanConflicts(v.querySelector('#conflicts-list'));

  const list = v.querySelector('#validators-list');
  try {
    const items = await API.listValidators();
    if (!items.length) {
      list.innerHTML = `<div class="empty">Контролёров пока нет. Создайте первого.</div>`;
      return;
    }
    // Группируем по мероприятию.
    const byEvent = {};
    for (const x of items) (byEvent[x.eventTitle] ||= []).push(x);
    list.innerHTML = Object.entries(byEvent).map(([title, arr]) => `
      <div style="margin-bottom:24px">
        <div style="font-weight:700;font-size:15px;margin-bottom:10px">${title}</div>
        ${arr.map(x => `
          <div class="event-row" data-id="${x.id}">
            <div>
              <div class="ev-title">${x.displayName}</div>
              <div class="ev-meta">${x.email}</div>
            </div>
            <button class="btn btn-outline btn-sm" data-del="${x.id}">Удалить</button>
          </div>`).join('')}
      </div>`).join('');
    list.querySelectorAll('[data-del]').forEach(b => b.onclick = () => {
      UI.confirm('Удалить контролёра? Он больше не сможет войти в сканер.', async () => {
        try { await API.deleteValidator(b.dataset.del); renderValidators(); }
        catch (e) { UI.toast(e.message, 'err'); }
      });
    });
  } catch (e) {
    list.innerHTML = `<div class="empty">Ошибка: ${e.message}</div>`;
  }
}

// Список конфликтов двойного прохода (first-scan-wins).
async function renderScanConflicts(box) {
  const fmt = (iso) => new Date(iso).toLocaleString('ru-RU', {
    day: '2-digit', month: '2-digit', hour: '2-digit', minute: '2-digit', second: '2-digit'
  });
  try {
    const items = await API.listScanConflicts();
    if (!items.length) {
      box.innerHTML = `<div class="empty">Конфликтов нет — двойных проходов не зафиксировано.</div>`;
      return;
    }
    box.innerHTML = items.map(c => `
      <div class="event-row" style="${c.resolved ? 'opacity:.55' : ''}">
        <div>
          <div class="ev-title">${c.eventTitle} · ${c.seat}${c.holder ? ' · ' + c.holder : ''}</div>
          <div class="ev-meta">
            ✅ ${c.winnerValidator} — ${fmt(c.winnerScannedAt)} (проход засчитан) &nbsp;·&nbsp;
            ⛔ ${c.loserValidator} — ${fmt(c.loserScannedAt)} (отклонён)
          </div>
        </div>
        ${c.resolved
          ? `<span class="ev-meta">Разобран</span>`
          : `<button class="btn btn-outline btn-sm" data-resolve="${c.id}">Пометить разобранным</button>`}
      </div>`).join('');
    box.querySelectorAll('[data-resolve]').forEach(b => b.onclick = async () => {
      try { await API.resolveScanConflict(b.dataset.resolve); renderScanConflicts(box); }
      catch (e) { UI.toast(e.message, 'err'); }
    });
  } catch (e) {
    box.innerHTML = `<div class="empty">Ошибка: ${e.message}</div>`;
  }
}

// Форма создания контролёра: выбрать мероприятие + данные → показать логин/пароль.
async function openValidatorForm() {
  let events = [];
  try { events = await API.listEvents(); } catch {}
  if (!events.length) { UI.toast('Сначала добавьте мероприятия', 'err'); return; }

  const rndPass = 'sk' + Math.random().toString(36).slice(2, 8);
  UI.modal({
    title: 'Новый контролёр',
    okText: 'Создать',
    body: `
      <div class="row"><label>Мероприятие</label>
        <select id="vf-event">${events.map(e => `<option value="${e.id}">${e.title}</option>`).join('')}</select>
      </div>
      <div class="row"><label>Имя контролёра</label><input id="vf-name" type="text" placeholder="Напр. Вход №1"></div>
      <div class="row"><label>Email (логин)</label><input id="vf-email" type="text" placeholder="control1@telcell.am"></div>
      <div class="row"><label>Пароль</label><input id="vf-pass" type="text" value="${rndPass}"></div>`,
    onOk: async (root) => {
      const eventId = root.querySelector('#vf-event').value;
      const displayName = root.querySelector('#vf-name').value.trim();
      const email = root.querySelector('#vf-email').value.trim();
      const password = root.querySelector('#vf-pass').value.trim();
      if (!displayName || !email || password.length < 6) {
        UI.toast('Заполните имя, email и пароль (от 6 символов)', 'err');
        return false;
      }
      try {
        await API.createValidator(eventId, { email, password, displayName });
        showValidatorCreds(email, password);
        renderValidators();
        return true;
      } catch (e) { UI.toast(e.message, 'err'); return false; }
    }
  });
}

// Показать выданные учётные данные (один раз — пароль в открытом виде).
function showValidatorCreds(email, password) {
  UI.modal({
    title: 'Контролёр создан',
    okText: 'Готово',
    body: `
      <p style="margin:0 0 14px;color:var(--ink-2)">Передайте эти данные контролёру для входа
      в приложение-сканер. Пароль показывается только сейчас.</p>
      <div class="creds">
        <div class="creds-row"><span>Email</span><b>${email}</b></div>
        <div class="creds-row"><span>Пароль</span><b>${password}</b></div>
      </div>`,
    onMount: (r) => { const c = r.querySelector('[data-cancel]'); if (c) c.style.display = 'none'; }
  });
}

// ── Список шаблонов ─────────────────────────────────────────────────────
async function renderLayouts() {
  const v = view();
  v.innerHTML = `
    <div class="page">
      <div class="page-head">
        <h1>Шаблоны залов</h1>
        <button class="btn btn-primary" id="new-layout">＋ Создать новый зал</button>
      </div>
      <div class="searchbar"><input id="layout-search" placeholder="Поиск по названию…"></div>
      <div class="cards" id="layout-cards"><div class="empty">Загрузка…</div></div>
    </div>`;
  v.querySelector('#new-layout').onclick = () => location.hash = '#/editor';

  const cards = v.querySelector('#layout-cards');
  const load = async (search) => {
    try {
      const list = await API.listLayouts(search || '');
      if (!list.length) { cards.innerHTML = `<div class="empty">Шаблонов пока нет. Создайте первый зал.</div>`; return; }
      cards.innerHTML = list.map(l => `
        <div class="card" data-id="${l.id}">
          <div class="card-title">${l.name}</div>
          <div class="card-meta"><span><b>${l.floorCount}</b> эт.</span><span><b>${l.seatCount}</b> мест</span><span>${l.venueName || ''}</span></div>
          <div class="card-date">Создан ${new Date(l.createdAt).toLocaleDateString('ru-RU')}</div>
        </div>`).join('');
      cards.querySelectorAll('.card').forEach(c => c.onclick = () => location.hash = '#/editor/' + c.dataset.id);
    } catch (e) { cards.innerHTML = `<div class="empty">Ошибка: ${e.message}</div>`; }
  };
  let timer;
  v.querySelector('#layout-search').oninput = (e) => { clearTimeout(timer); timer = setTimeout(() => load(e.target.value), 250); };
  load('');
}

// ── Редактор шаблона ────────────────────────────────────────────────────
async function openLayoutEditor(id) {
  await ensureVenues();
  if (!VENUES.length) { view().innerHTML = `<div class="page"><div class="empty">Нет площадок в базе — сначала добавьте Venue.</div></div>`; return; }

  let layout = null;
  if (id) {
    try { layout = await API.getLayout(id); }
    catch (e) { UI.toast('Не удалось загрузить шаблон', 'err'); location.hash = '#/layouts'; return; }
  }

  Editor.open(view(), {
    mode: 'venue',
    venues: VENUES,
    layout,
    onSave: async (data) => {
      const dto = { venueId: data.venueId, name: data.name, floors: data.floors };
      if (id) { await API.updateLayout(id, dto); }
      else {
        const created = await API.createLayout(dto);
        location.hash = '#/editor/' + created.id; // перейти в режим редактирования
      }
    }
  });
}

// ══════════════════════════════════════════════════════════════════════════
//  Мероприятия (3.3)
// ════════════════════════════��═════════════════════════════════════════════
async function renderEvents() {
  const v = view();
  v.innerHTML = `
    <div class="page">
      <div class="page-head">
        <h1>Мероприятия</h1>
        <button class="btn btn-primary" id="new-event">＋ Создать мероприятие</button>
      </div>
      <div id="events-list"><div class="empty">Загрузка…</div></div>
    </div>`;
  v.querySelector('#new-event').onclick = () => location.hash = '#/event-form';

  const list = v.querySelector('#events-list');
  try {
    const events = await API.adminListEvents();
    if (!events.length) { list.innerHTML = `<div class="empty">Мероприятий нет. Создайте первое.</div>`; return; }
    // Подтягиваем статус схемы по каждому событию
    const layouts = await Promise.all(events.map(e => API.getEventLayout(e.id)));
    list.innerHTML = events.map((e, i) => {
      const lay = layouts[i];
      const hasPlan = lay && lay.hasSeatingPlan;
      const st = e.status || 'Active';
      const stBadge = st === 'Cancelled'
        ? `<span class="badge" style="background:#fdecea;color:#c0392b">Отменено</span>`
        : st === 'Rescheduled'
          ? `<span class="badge" style="background:#fef5e7;color:#b9770e">Перенесено → ${e.newStartsAt ? new Date(e.newStartsAt).toLocaleDateString('ru-RU') : ''}</span>`
          : '';
      return `
        <div class="event-row" data-id="${e.id}">
          <div>
            <div class="ev-title">${e.title}</div>
            <div class="ev-meta">${e.venue?.name || ''} · ${new Date(e.startsAt).toLocaleDateString('ru-RU')}</div>
          </div>
          <div style="display:flex;align-items:center;gap:12px;flex-wrap:wrap">
            ${stBadge}
            <span class="badge ${hasPlan ? 'plan' : 'plus'}">${hasPlan ? 'Схема зала' : 'Плюсики'}</span>
            <button class="btn btn-outline btn-sm" data-edit="${e.id}">Редактировать</button>
            <button class="btn btn-outline btn-sm" data-config="${e.id}">Схема зала…</button>
            ${st !== 'Cancelled' ? `<button class="btn btn-outline btn-sm" data-reschedule="${e.id}">Перенести…</button>
            <button class="btn btn-outline btn-sm" style="color:#c0392b;border-color:#c0392b" data-cancel="${e.id}">Отменить…</button>` : ''}
          </div>
        </div>`;
    }).join('');
    list.querySelectorAll('[data-edit]').forEach(btn => btn.onclick = () => location.hash = '#/event-form/' + btn.dataset.edit);
    list.querySelectorAll('[data-config]').forEach(btn => btn.onclick = () => {
      const ev = events.find(x => x.id === btn.dataset.config);
      configureEventSeating(ev, layouts[events.indexOf(ev)]);
    });
    list.querySelectorAll('[data-cancel]').forEach(btn => btn.onclick = () => {
      const ev = events.find(x => x.id === btn.dataset.cancel);
      cancelEventDialog(ev);
    });
    list.querySelectorAll('[data-reschedule]').forEach(btn => btn.onclick = () => {
      const ev = events.find(x => x.id === btn.dataset.reschedule);
      rescheduleEventDialog(ev);
    });
  } catch (e) { list.innerHTML = `<div class="empty">Ошибка: ${e.message}</div>`; }
}

// Диалог отмены события: все активные билеты → авто-возврат.
function cancelEventDialog(ev) {
  UI.modal({
    title: `Отменить событие — ${ev.title}`,
    okText: 'Отменить событие',
    body: `<p style="margin:0;color:#555">Все активные билеты будут аннулированы, покупателям начислен автоматический возврат средств. Действие необратимо.</p>`,
    onOk: async () => {
      try {
        const r = await API.cancelEvent(ev.id);
        UI.toast(`Событие отменено, возвратов: ${r.refundedTickets}`, 'ok');
        renderEvents();
      } catch (e) { UI.toast(e.message, 'err'); }
    },
  });
}

// Диалог переноса события: новая дата + дедлайн решения покупателя (72ч по умолчанию).
function rescheduleEventDialog(ev) {
  UI.modal({
    title: `Перенести событие — ${ev.title}`,
    okText: 'Перенести',
    body: `
      <p style="margin:0 0 12px;color:#555">Билеты перейдут в статус «ожидает решения»: покупатель подтверждает участие или получает возврат (72 часа на решение).</p>
      <label style="display:block;margin-bottom:6px;font-weight:600">Новая дата и время</label>
      <input type="datetime-local" id="resched-date" style="width:100%;padding:8px;border:1px solid #ccc;border-radius:8px" />`,
    onOk: async () => {
      const val = document.getElementById('resched-date')?.value;
      if (!val) { UI.toast('Укажите новую дату', 'err'); return; }
      try {
        const r = await API.rescheduleEvent(ev.id, { newStartsAt: new Date(val).toISOString() });
        UI.toast(`Перенесено, билетов в ожидании: ${r.pendingTickets}`, 'ok');
        renderEvents();
      } catch (e) { UI.toast(e.message, 'err'); }
    },
  });
}

// Диалог настройки схемы для мероприятия
function configureEventSeating(ev, currentLayout) {
  const hasPlan = currentLayout && currentLayout.hasSeatingPlan;
  UI.modal({
    title: `Схема зала — ${ev.title}`,
    okText: 'Готово',
    body: `
      <p style="margin:0 0 14px;color:#555">Выберите способ продажи билетов:</p>
      <div class="seg" id="seat-seg" style="margin-bottom:16px">
        <button data-mode="plus" class="${!hasPlan ? 'active' : ''}">Без схемы (плюсики)</button>
        <button data-mode="plan" class="${hasPlan ? 'active' : ''}">Со схемой зала</button>
      </div>
      <div id="plan-actions" style="display:${hasPlan ? 'flex' : 'none'};gap:10px">
        <button class="btn btn-ghost" id="ev-new">Создать новый зал</button>
        <button class="btn btn-ghost" id="ev-pick">Выбрать из созданных</button>
        ${currentLayout && currentLayout.floors?.length ? `<button class="btn btn-outline" id="ev-edit">Редактировать схему</button>` : ''}
      </div>`,
    onMount: (root) => {
      let mode = hasPlan ? 'plan' : 'plus';
      const actions = root.querySelector('#plan-actions');
      root.querySelectorAll('#seat-seg button').forEach(b => b.onclick = async () => {
        root.querySelectorAll('#seat-seg button').forEach(x => x.classList.remove('active'));
        b.classList.add('active'); mode = b.dataset.mode;
        actions.style.display = mode === 'plan' ? 'flex' : 'none';
        if (mode === 'plus') {
          try { await API.saveEventLayout(ev.id, { venueLayoutId: null, hasSeatingPlan: false, floors: null }); UI.toast('Режим «плюсики» сохранён', 'ok'); }
          catch (e) { UI.toast(e.message, 'err'); }
        }
      });
      const ne = root.querySelector('#ev-new'); if (ne) ne.onclick = () => { root.closest('.modal-backdrop').remove(); location.hash = '#/event-editor/' + ev.id; };
      const ed = root.querySelector('#ev-edit'); if (ed) ed.onclick = () => { root.closest('.modal-backdrop').remove(); location.hash = '#/event-editor/' + ev.id; };
      const pk = root.querySelector('#ev-pick'); if (pk) pk.onclick = () => pickTemplate(ev, () => root.closest('.modal-backdrop').remove());
    }
  });
}

// Попап выбора готового шаблона
async function pickTemplate(ev, closeParent) {
  const templates = await API.listLayouts('');
  let selected = null;
  const m = UI.modal({
    title: 'Выбрать зал из созданных',
    okText: 'Добавить этот зал',
    body: `
      <div class="searchbar" style="margin-bottom:12px"><input id="tpl-search" placeholder="Поиск по названию…"></div>
      <div class="tpl-list" id="tpl-list"></div>`,
    onOk: async () => {
      if (!selected) { UI.toast('Выберите шаблон', 'err'); return false; }
      try {
        await API.saveEventLayout(ev.id, { venueLayoutId: selected, hasSeatingPlan: true, floors: null });
        UI.toast('Зал добавлен к мероприятию', 'ok');
        if (closeParent) closeParent();
        setTimeout(() => location.hash = '#/event-editor/' + ev.id, 200);
        return true;
      } catch (e) { UI.toast(e.message, 'err'); return false; }
    },
    onMount: (root) => {
      const listEl = root.querySelector('#tpl-list');
      const draw = (arr) => {
        listEl.innerHTML = arr.length ? arr.map(t => `
          <div class="tpl-row" data-id="${t.id}">
            <div><div class="t">${t.name}</div><div class="m">${t.floorCount} эт. · ${t.seatCount} мест · ${t.venueName || ''}</div></div>
            <div class="m">${new Date(t.createdAt).toLocaleDateString('ru-RU')}</div>
          </div>`).join('') : `<div class="empty">Ничего не найдено</div>`;
        listEl.querySelectorAll('.tpl-row').forEach(r => r.onclick = () => {
          listEl.querySelectorAll('.tpl-row').forEach(x => x.classList.remove('sel'));
          r.classList.add('sel'); selected = r.dataset.id;
        });
      };
      draw(templates);
      root.querySelector('#tpl-search').oninput = (e) => {
        const q = e.target.value.toLowerCase();
        draw(templates.filter(t => t.name.toLowerCase().includes(q)));
      };
    }
  });
}

// ── Форма создания/редактирования мероприятия ──────────────────────────
const EVENT_CATEGORIES = [
  ['Concert', 'Концерт'], ['Theatre', 'Театр'], ['Festival', 'Фестиваль'],
  ['Conference', 'Конференция'], ['Exhibition', 'Выставка'], ['Sport', 'Спорт'], ['Other', 'Другое'],
];
const EVENT_STATUSES = [['Draft', 'Черновик'], ['Published', 'Опубликовано']];

function toLocalDateTimeInput(iso) {
  const d = new Date(iso);
  const pad = (n) => String(n).padStart(2, '0');
  return `${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())}T${pad(d.getHours())}:${pad(d.getMinutes())}`;
}

async function renderEventForm(id) {
  await ensureVenues();
  if (!VENUES.length) {
    view().innerHTML = `<div class="page"><div class="empty">Нет площадок в базе — сначала добавьте Venue.</div></div>`;
    return;
  }

  let ev = null;
  if (id) {
    try { ev = await API.adminEvent(id); }
    catch (e) { UI.toast('Не удалось загрузить мероприятие', 'err'); location.hash = '#/events'; return; }
  }

  const v = view();
  v.innerHTML = `
    <div class="page">
      <div class="page-head">
        <h1>${ev ? 'Редактировать мероприятие' : 'Новое мероприятие'}</h1>
        <button class="btn btn-ghost" id="ev-back">← К списку</button>
      </div>
      <div class="event-form-card">
        <div class="ff-row">
          <div class="ff-field">
            <label>Название</label>
            <input type="text" id="f-title" placeholder="Например, System of a Down · Yerevan">
          </div>
          <div class="ff-field">
            <label>Название (арм., опционально)</label>
            <input type="text" id="f-titleAm">
          </div>
        </div>
        <div class="ff-row">
          <div class="ff-field">
            <label>Описание</label>
            <textarea id="f-desc" rows="3"></textarea>
          </div>
          <div class="ff-field">
            <label>Описание (арм., опционально)</label>
            <textarea id="f-descAm" rows="3"></textarea>
          </div>
        </div>
        <div class="ff-row">
          <div class="ff-field">
            <label>Категория</label>
            <select id="f-category">${EVENT_CATEGORIES.map(([k, l]) => `<option value="${k}">${l}</option>`).join('')}</select>
          </div>
          <div class="ff-field">
            <label>Площадка</label>
            <select id="f-venue">${VENUES.map(x => `<option value="${x.id}">${x.name}</option>`).join('')}</select>
          </div>
        </div>
        <div class="ff-row">
          <div class="ff-field">
            <label>Дата и время начала</label>
            <input type="datetime-local" id="f-startsAt">
          </div>
          <div class="ff-field">
            <label>Статус</label>
            <select id="f-status"></select>
          </div>
        </div>
        <div class="ff-row">
          <div class="ff-field">
            <label>Обложка — фото</label>
            <div class="cover-upload">
              <div class="cover-preview" id="cover-preview"><span>Нет фото</span></div>
              <div>
                <input type="file" id="f-cover-file" accept=".jpg,.jpeg,.png,.webp" style="display:none">
                <button type="button" class="btn btn-outline btn-sm" id="cover-pick">Загрузить фото…</button>
                <button type="button" class="btn btn-ghost btn-sm" id="cover-clear">Убрать</button>
                <div class="ff-hint">JPG, PNG или WEBP, до 5 МБ. Без фото используется цветная обложка.</div>
              </div>
            </div>
          </div>
          <div class="ff-field">
            <label>Цвет обложки (если без фото)</label>
            <input type="color" id="f-color" class="bp-color">
          </div>
        </div>
        <div class="ff-row">
          <label class="ff-checkbox"><input type="checkbox" id="f-featured"> Рекомендуемое (Featured)</label>
        </div>

        <h3 class="ff-subhead">Типы билетов</h3>
        <div id="ticket-types"></div>
        <button type="button" class="btn btn-ghost btn-sm" id="add-ticket-type">＋ Добавить тип билета</button>

        <div class="ff-actions">
          <button class="btn btn-ghost" id="ev-cancel">Отмена</button>
          <button class="btn btn-primary" id="ev-save">${ev ? 'Сохранить' : 'Создать мероприятие'}</button>
        </div>
      </div>
    </div>`;

  const $ = (sel) => v.querySelector(sel);

  // ── Статус: временный option, если текущий статус вне Draft/Published
  // (например Cancelled/Rescheduled) — чтобы сохранение без изменения поля
  // не сбрасывало жизненный цикл события.
  const statusSel = $('#f-status');
  statusSel.innerHTML = EVENT_STATUSES.map(([k, l]) => `<option value="${k}">${l}</option>`).join('');
  if (ev && !EVENT_STATUSES.some(([k]) => k === ev.status)) {
    const opt = document.createElement('option');
    opt.value = ev.status; opt.textContent = `${ev.status} (текущий)`;
    statusSel.appendChild(opt);
  }
  statusSel.value = ev?.status || 'Published';

  $('#f-title').value = ev?.title || '';
  $('#f-titleAm').value = ev?.titleAm || '';
  $('#f-desc').value = ev?.description || '';
  $('#f-descAm').value = ev?.descriptionAm || '';
  $('#f-category').value = ev?.category || 'Concert';
  $('#f-venue').value = ev?.venueId || VENUES[0].id;
  $('#f-color').value = ev?.coverColorHex || '#361268';
  $('#f-featured').checked = !!ev?.isFeatured;
  $('#f-startsAt').value = ev?.startsAt ? toLocalDateTimeInput(ev.startsAt) : '';

  let coverUrl = ev?.coverImageUrl || null;
  const preview = $('#cover-preview');
  const renderCoverPreview = () => {
    preview.innerHTML = coverUrl ? `<img src="${coverUrl}" alt="">` : `<span>Нет фото</span>`;
  };
  renderCoverPreview();

  $('#cover-pick').onclick = () => $('#f-cover-file').click();
  $('#cover-clear').onclick = () => { coverUrl = null; renderCoverPreview(); };
  $('#f-cover-file').onchange = async (e) => {
    const file = e.target.files[0];
    if (!file) return;
    try {
      const r = await API.upload(file);
      coverUrl = r.url;
      renderCoverPreview();
      UI.toast('Фото загружено', 'ok');
    } catch (err) { UI.toast(err.message, 'err'); }
    e.target.value = '';
  };

  // ── Типы билетов ────────────────────────────────────────────────────
  const rowsHost = $('#ticket-types');
  const types = ev ? ev.ticketTypes.map(t => ({ ...t })) : [];

  function drawTypes() {
    rowsHost.innerHTML = types.map((_, i) => `
      <div class="tt-row" data-i="${i}">
        <input type="text" class="tt-name" placeholder="Название (например, VIP)">
        <input type="text" class="tt-nameAm" placeholder="Арм. (опционально)">
        <input type="number" class="tt-price" placeholder="Цена, AMD" min="0" step="100">
        <input type="number" class="tt-qty" placeholder="Количество" min="0" step="1">
        <button type="button" class="btn btn-ghost btn-sm tt-remove">✕</button>
      </div>`).join('');
    rowsHost.querySelectorAll('.tt-row').forEach((row) => {
      const i = Number(row.dataset.i);
      const t = types[i];
      row.querySelector('.tt-name').value = t.name || '';
      row.querySelector('.tt-nameAm').value = t.nameAm || '';
      row.querySelector('.tt-price').value = t.price ?? '';
      row.querySelector('.tt-qty').value = t.quantity ?? '';
      if (t.sold) {
        const s = document.createElement('span');
        s.className = 'tt-sold'; s.textContent = `Продано: ${t.sold}`;
        row.insertBefore(s, row.querySelector('.tt-remove'));
      }
      row.querySelector('.tt-name').oninput = (e) => t.name = e.target.value;
      row.querySelector('.tt-nameAm').oninput = (e) => t.nameAm = e.target.value;
      row.querySelector('.tt-price').oninput = (e) => t.price = e.target.value;
      row.querySelector('.tt-qty').oninput = (e) => t.quantity = e.target.value;
      row.querySelector('.tt-remove').onclick = () => {
        if (t.sold) { UI.toast('Нельзя удалить тип билета — уже есть проданные билеты.', 'err'); return; }
        types.splice(i, 1);
        drawTypes();
      };
    });
  }
  drawTypes();
  $('#add-ticket-type').onclick = () => { types.push({ id: null, name: '', nameAm: '', price: 0, quantity: 0, sold: 0 }); drawTypes(); };

  $('#ev-back').onclick = $('#ev-cancel').onclick = () => location.hash = '#/events';

  $('#ev-save').onclick = async () => {
    const title = $('#f-title').value.trim();
    if (title.length < 2) { UI.toast('Укажите название мероприятия.', 'err'); return; }
    const venueId = $('#f-venue').value;
    const startsAtRaw = $('#f-startsAt').value;
    if (!startsAtRaw) { UI.toast('Укажите дату и время начала.', 'err'); return; }
    if (types.some(t => !(t.name || '').trim())) { UI.toast('У каждого типа билета должно быть название (или удалите пустую строку).', 'err'); return; }

    const dto = {
      title,
      titleAm: $('#f-titleAm').value.trim() || null,
      description: $('#f-desc').value.trim(),
      descriptionAm: $('#f-descAm').value.trim() || null,
      category: $('#f-category').value,
      startsAt: new Date(startsAtRaw).toISOString(),
      venueId,
      coverImageUrl: coverUrl,
      coverColorHex: $('#f-color').value,
      isFeatured: $('#f-featured').checked,
      status: statusSel.value,
      ticketTypes: types.map(t => ({
        id: t.id || null,
        name: t.name.trim(),
        nameAm: (t.nameAm || '').trim() || null,
        price: Number(t.price) || 0,
        quantity: Math.max(0, parseInt(t.quantity, 10) || 0),
      })),
    };

    try {
      if (ev) { await API.updateAdminEvent(ev.id, dto); UI.toast('Мероприятие сохранено', 'ok'); }
      else { await API.createAdminEvent(dto); UI.toast('Мероприятие создано', 'ok'); }
      location.hash = '#/events';
    } catch (e) { UI.toast(e.message, 'err'); }
  };
}

// Редактор схемы конкретного мероприятия
async function openEventEditor(eventId) {
  let layout = null;
  try { layout = await API.getEventLayout(eventId); } catch {}

  // Приводим схему события к формату редактора (seatBlocks/seats уже те же имена)
  const editable = layout ? { name: '', venueId: null, floors: layout.floors } : null;

  Editor.open(view(), {
    mode: 'event',
    layout: editable,
    onSave: async (data) => {
      // POST заменяет/создаёт схему события (работает и когда схемы ещё не было).
      await API.saveEventLayout(eventId, { venueLayoutId: null, hasSeatingPlan: true, floors: data.floors });
    }
  });
}

// ── навигация ────────────────────────────────────────────────────────
document.addEventListener('click', (e) => {
  const nav = e.target.closest('[data-nav]');
  if (nav) location.hash = nav.dataset.nav;
});
window.addEventListener('hashchange', route);
window.addEventListener('DOMContentLoaded', route);
route();
