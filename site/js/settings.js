// Settings. Every one of them does something in this model; none is only for show.
// Kinds: sw (on or off), seg (one of a few), pick (one of many), num (a step up or down), color, order (drag to arrange), html.
const X = { at: 'look', q: '' };
const COLORS = { iris: 'Iris', blue: 'Blue', green: 'Green', amber: 'Amber', red: 'Red' };
const PREFS = [
  { k: 'look', t: 'Look', i: 'palette', s: 'Theme, text size, rows', l: [
    { k: 'theme', t: 'Theme', kind: 'seg', o: { auto: 'Automatic', light: 'Light', dark: 'Dark' } },
    { k: 'accent', t: 'Accent', kind: 'color', o: { iris: 'Iris', blue: 'Blue', green: 'Green', graphite: 'Graphite' } },
    { k: 'text', t: 'Text size', kind: 'seg', o: { s: 'Small', m: 'Normal', l: 'Large' } },
    { k: 'rows', t: 'Row height', s: 'In every list', kind: 'seg', o: { compact: 'Tight', regular: 'Normal', roomy: 'Roomy' } },
    { k: 'zebra', t: 'Shade every other row', s: 'Like a spreadsheet, in every list', kind: 'sw' },
    { k: 'dates', t: 'Dates', kind: 'seg', o: { ago: '2 h ago', date: '24 Dec, 14:02' } },
  ] },
  { k: 'tabs', t: 'Tabs', i: 'squares-four', s: 'Order, what goes under More', l: [
    { k: 'tabs', t: 'Drag to arrange', s: 'On the phone, tabs below the line move under More. On a wide screen they sit at the bottom.', kind: 'order', name: k => TAB[k][0], icon: k => TAB[k][1], bar: 'Under More' },
    { k: 'start', t: 'Open the app on', kind: 'pick', o: () => ({ last: 'The last tab', ...Object.fromEntries(Object.entries(TAB).map(([k, v]) => [k, v[0]])) }) },
    { k: 'labels', t: 'Names under the icons', kind: 'sw' },
  ] },
  { k: 'files', t: 'Files', i: 'folders', s: 'Columns, views, sizes', l: [
    { k: 'view', t: 'Show folders as', kind: 'seg', o: { list: 'List', grid: 'Grid', columns: 'Columns' } },
    { k: 'cols', t: 'What each file shows', s: 'Columns on a wide screen, the second line on a phone. Drag above the line to show, below to hide. Drag the edge of a column in the list to change its width.', kind: 'order', name: k => COLS[k][0], bar: 'Not shown' },
    { k: 'views', t: 'Quick views in the filter bar', kind: 'order', name: k => VIEWS[k][0], icon: k => VIEWS[k][1], bar: 'Not shown' },
    { k: 'folders', t: 'Folders first', kind: 'sw' }, { k: 'dirSize', t: 'Sizes of folders', s: 'Adds up everything inside', kind: 'sw' }, { k: 'ext', t: 'Endings of file names', s: '“notes.md” or just “notes”', kind: 'sw' }, { k: 'hidden', t: 'Hidden files', s: 'Names that start with a dot', kind: 'sw' },
    { k: 'open', t: 'Tapping a file', kind: 'seg', o: { editor: 'Opens it', look: 'Quick look' } },
  ] },
  { k: 'marks', t: 'Activity colours', i: 'broadcast', s: 'Where agents are working', l: [
    { k: 'marks', t: 'Colour files and folders agents are busy with', kind: 'sw' },
    { k: 'cWork', t: 'Being worked on now', kind: 'color', o: COLORS }, { k: 'cWait', t: 'Waiting for your yes', kind: 'color', o: COLORS }, { k: 'cFresh', t: 'Just changed', kind: 'color', o: COLORS },
    { k: 'freshMin', t: '“Just changed” lasts', kind: 'seg', o: { 10: '10 min', 60: '1 hour', 1440: '1 day' }, num: 1 },
    { k: 'markUp', t: 'Mark the folders above too', s: 'So you see it from the top, and can follow it down', kind: 'sw' },
    { kind: 'html', k: 'demo', t: '', html: () => `<div class="demo rows">${[['work', 'src', 'Claude Code'], ['wait', '2026', '3 waiting'], ['fresh', 'data', '']].map(([k, n, w]) => `<div class="row hot h-${k}"><span class="fi k-folder"><i class="ph-fill ph-folder"></i></span><div class="who"><span class="nm">${n}</span></div><span class="hb"><i></i>${w}</span></div>`).join('')}</div>` },
  ] },
  { k: 'review', t: 'Review', i: 'list-checks', s: 'Grouping, comparing, Face ID', l: [
    { k: 'group', t: 'Group by', kind: 'pick', o: () => GROUPS }, { k: 'diff', t: 'Compare', s: 'Side by side needs a wide screen', kind: 'seg', o: { unified: 'Together', split: 'Side by side' } },
    { k: 'next', t: 'After a decision, go to the next', kind: 'sw' }, { k: 'hist', t: 'Timeline of the last two weeks', kind: 'sw' },
    { k: 'face', t: 'Ask for Face ID', kind: 'seg', o: { 0: 'Every time', 5: 'Every 5 min', 15: 'Every 15 min' }, num: 1 },
  ] },
  { k: 'chat', t: 'Chat', i: 'chats-circle', s: 'Model, mode, what replies show', l: [
    { k: '@model', t: 'Model for new chats', kind: 'seg', o: () => Object.fromEntries(Object.entries(MODELS).map(([k, m]) => [k, m.t])) }, { k: '@effort', t: 'Effort', kind: 'seg', o: () => EFFORT }, { k: '@mode', t: 'What it may do without asking', kind: 'pick', o: () => Object.fromEntries(Object.entries(MODES).map(([k, m]) => [k, m[0]])) },
    { k: 'thinking', t: 'Show its thinking', kind: 'sw' }, { k: 'tokens', t: 'Tokens and cost under each reply', kind: 'sw' },
  ] },
  { k: 'usage', t: 'Usage', i: 'gauge', s: 'Cost, limits, by day', l: [
    { kind: 'html', k: 'u', t: '', html: usageHTML },
    { k: 'budget', t: 'Limit for a month', s: 'For the API key. The chat stops there and asks.', kind: 'num', step: 5, min: 0, max: 500, fmt: v => v ? '$' + v : 'None' }, { k: 'warn', t: 'Warn when this much is used', kind: 'num', step: 5, min: 50, max: 95, fmt: v => v + '%' },
  ] },
  { k: 'agents', t: 'Agents', i: 'robot', s: 'Pause, limits for new ones', l: [
    { k: '@pause', t: 'Pause all agents', s: 'Stops every request at once. Nothing you do yourself is affected.', kind: 'sw' },
    { k: 'newMode', t: 'New computers start as', kind: 'pick', o: () => Object.fromEntries(Object.entries(MODES).map(([k, m]) => [k, m[0]])) }, { k: 'newPerm', t: 'New places start as', kind: 'pick', o: () => Object.fromEntries(Object.entries(LEVELS).map(([k, m]) => [k, m[0]])) },
    { k: 'askOver', t: 'Always ask when more files move at once than', kind: 'num', step: 1, min: 1, max: 100, fmt: v => v },
  ] },
  { k: 'swipe', t: 'Swiping', i: 'hand-swipe-right', s: 'What each direction does', l: [
    { kind: 'html', k: 'sw', t: '', html: () => `<table class="gest"><thead><tr><th></th><th>${ico('arrow-right')} Swipe right</th><th>${ico('arrow-left')} Swipe left</th></tr></thead><tbody>${[['Files', S.ui.swipeR === 'back' ? 'Back, then Places' : S.ui.swipeR === 'list' ? 'Places' : '', 'Details'], ['Chat', 'Chats', 'Usage'], ['Review', 'Back, then Filters', 'The change you last opened'], ['Bridge, Access', 'Back', 'The one you last opened']].map(([a, b, c]) => `<tr><th>${a}</th><td>${S.ui.swipeR === 'off' ? 'Off' : b}</td><td>${S.ui.swipeL ? c : 'Off'}</td></tr>`).join('')}</tbody></table><p class="mut">A swipe does what the button in that corner does. Going back from a file returns to the chat or the change you opened it from. Anything that scrolls sideways, such as a table, scrolls first; start at the very edge to swipe anyway.</p>` },
    { k: 'swipeR', t: 'Swipe right', s: 'On a phone', kind: 'pick', o: { back: 'Back, then the list at the side', list: 'Always the list at the side', off: 'Nothing' } }, { k: 'swipeL', t: 'Swipe left opens the right side', kind: 'sw' }, { k: 'swipeTabs', t: 'Swipe along the tabs to change tab', kind: 'sw' },
  ] },
  { k: 'edit', t: 'Editor and terminal', i: 'text-aa', s: 'Text, saving, cursor', l: [
    { k: 'font', t: 'Editor text', kind: 'num', step: 1, min: 10, max: 24, fmt: v => v + ' pt' }, { k: 'wrap', t: 'Wrap long lines', kind: 'sw' }, { k: 'autosave', t: 'Save as I type', kind: 'sw' },
    { k: 'tfont', t: 'Terminal text', kind: 'num', step: 1, min: 9, max: 22, fmt: v => v + ' pt' }, { k: 'tcursor', t: 'Terminal cursor', kind: 'seg', o: { bar: 'Bar', block: 'Block' } },
  ] },
  { k: 'data', t: 'This model', i: 'database', s: 'Copy settings, start over', l: [
    { kind: 'html', k: 'd', t: '', html: () => `<p>This is a model of File-Bridge with made-up files. The agent follows a script, and everything stays in this browser.</p><div class="stack"><button class="btn" data-act="copyprefs">${ico('copy')} Copy my settings</button><button class="btn" data-act="resetprefs">${ico('arrow-counter-clockwise')} Put the settings back</button><button class="btn bad" data-act="reset">${ico('trash')} Start the model over</button></div>` },
  ] },
];
const prefVal = k => k === '@pause' ? S.paused : k[0] === '@' ? S[k.slice(1)] : S.ui[k];
function setPref(k, v) {
  if (k === '@pause') return pause(v);
  if (k[0] === '@') S[k.slice(1)] = v; else S.ui[k] = v;
  if (k === 'dates') S.ui.colw = {};
  touchEvents(); look(); persist(); badges(); drawPrefs();
  E.cm?.refresh();
}
function control(p) {
  const v = prefVal(p.k), id = 'pf-' + p.k.replace('@', ''), o = typeof p.o === 'function' ? p.o() : p.o, name = `<div class="pl"><b>${p.t}</b>${p.s ? `<small>${p.s}</small>` : ''}</div>`;
  if (p.kind === 'html') return `<div class="pr free" data-key="${id}">${p.html()}</div>`;
  if (p.kind === 'sw') return `<label class="sw pr" data-key="${id}">${name}<input type="checkbox" role="switch" id="${id}" data-pref="${p.k}" ${v ? 'checked' : ''}><i></i></label>`;
  if (p.kind === 'seg') return `<div class="pr" data-key="${id}">${name}<span class="seg txt" role="group" aria-label="${p.t}">${Object.entries(o).map(([k, t]) => `<button data-act="pset" data-k="${p.k}" data-v="${k}" aria-pressed="${String(v) === k}">${t}</button>`).join('')}</span></div>`;
  if (p.kind === 'pick') return `<div class="pr" data-key="${id}">${name}<button class="pill" data-act="ppick" data-k="${p.k}">${o[v]}${ico('caret-down')}</button></div>`;
  if (p.kind === 'num') return `<div class="pr" data-key="${id}">${name}<span class="stepr"><button data-act="pnum" data-k="${p.k}" data-d="-1" ${v <= p.min ? 'disabled' : ''} aria-label="Less">${ico('minus')}</button><output>${p.fmt(v)}</output><button data-act="pnum" data-k="${p.k}" data-d="1" ${v >= p.max ? 'disabled' : ''} aria-label="More">${ico('plus')}</button></span></div>`;
  if (p.kind === 'color') return `<div class="pr" data-key="${id}">${name}<span class="sws" role="radiogroup" aria-label="${p.t}">${Object.entries(o).map(([k, t]) => `<button role="radio" aria-checked="${v === k}" class="t-${k}" data-act="pset" data-k="${p.k}" data-v="${k}" title="${t}" aria-label="${t}"></button>`).join('')}</span></div>`;
  if (p.kind === 'order') return `<div class="pr free" data-key="${id}">${name}<ul class="ord" data-list="${p.k}">${S.ui[p.k].map(k => k === '|' ? `<li class="barl" data-key="|"><span>${p.bar}</span></li>` : `<li data-key="${k}">${p.icon ? ico(p.icon(k)) : ''}<span>${p.name(k)}</span><button class="hdl" data-drag aria-label="Move ${p.name(k)}. Use the arrow keys">${ico('dots-six-vertical')}</button></li>`).join('')}</ul></div>`;
}
function drawPrefs() {
  if (S.ui.tab !== 'prefs') return;
  const q = X.q.trim().toLowerCase(), nar = narrow();
  const found = q ? PREFS.map(s => [s, s.l.filter(p => p.t && `${p.t} ${p.s || ''} ${s.t}`.toLowerCase().includes(q))]).filter(x => x[1].length) : null;
  morph($('#plist'), `<header class="top"><div class="ttl0"><b>Settings</b></div></header><div class="rbar"><label class="filter wide1">${ico('magnifying-glass')}<input id="pq" value="${esc(X.q)}" placeholder="Find a setting" aria-label="Find a setting" autocapitalize="off"></label></div><div class="list">${found ? found.map(([s, l]) => `<h3 class="sect">${s.t}</h3>${l.map(control).join('')}`).join('') || '<p class="mut pad">No setting is called that.</p>' : PREFS.map(s => `<button class="prow ${X.at === s.k && !nar ? 'on' : ''}" data-key="ps-${s.k}" data-act="prefs" data-k="${s.k}">${ico(s.i)}<span><b>${s.t}</b><small>${s.s}</small></span>${ico('caret-right', 'sep')}</button>`).join('')}</div>`);
  const s = PREFS.find(x => x.k === X.at);
  morph($('#pdetail'), `<header class="dhead">${nar ? `<button class="ib" data-act="closeside" aria-label="Back">${ico('caret-left')}</button>` : ''}<b>${s.t}</b></header><div class="dbody prefs">${s.l.map(control).join('')}</div>`);
}
function openPrefs(k) { X.at = k; X.q = ''; closePanel(); tabTo('prefs'); openSide('r'); $('#pdetail .dbody')?.scrollTo(0, 0); }

function usageHTML() {
  const by = {}, days = 28, today = dayStart(Date.now()), bars = Array.from({ length: days }, (_, i) => ({ d: dayStart(today - (days - 1 - i) * DAY + 36e5 * 3), c: 0 })), at = new Map(bars.map(b => [b.d, b]));
  S.usage.forEach(u => { const c = costOf(u), b = by[u.m] ||= { in: 0, out: 0, c: 0 }; b.in += u.in; b.out += u.out; b.c += c; const x = at.get(dayStart(u.d)); if (x) x.c += c; });
  const max = Math.max(.01, ...bars.map(b => b.c)), m = monthCost(), top = bars.reduce((a, b) => b.c > a.c ? b : a);
  return `<div class="tot"><div><b>${money(m)}</b><span>this month${S.ui.budget ? ` of $${S.ui.budget}` : ''}</span></div><div><b>${money(bars.reduce((a, b) => a + b.c, 0))}</b><span>last 4 weeks</span></div><div><b>${money(at.get(today)?.c || 0)}</b><span>today</span></div></div>
    <div class="hist14 tall" role="img" aria-label="Cost per day over four weeks, highest ${money(top.c)} on ${dayName(top.d)}"><div class="bars">${bars.map(b => `<span data-tip="${dayName(b.d)}: ${money(b.c)}"><i class="b-one" style="height:${b.c ? Math.max(3, b.c / max * 64) : 0}px"></i></span>`).join('')}</div><div class="axis"><span>${new Date(bars[0].d).toLocaleDateString([], { day: 'numeric', month: 'short' })}</span><span>Highest day ${money(top.c)}</span><span>Today</span></div></div>
    <div class="scroll"><table class="ut"><thead><tr><th>Model</th><th class="num">Read</th><th class="num">Written</th><th class="num">Cost</th></tr></thead><tbody>${Object.entries(by).sort((a, b) => b[1].c - a[1].c).map(([k, b]) => `<tr><td>${MODELS[k].t}</td><td class="num">${fmtTok(b.in)}</td><td class="num">${fmtTok(b.out)}</td><td class="num">${money(b.c)}</td></tr>`).join('')}</tbody></table></div>`;
}

Object.assign(ACT, {
  prefs: el => { X.at = el.dataset.k; if (S.ui.tab !== 'prefs') return openPrefs(X.at); openSide('r'); $('#pdetail .dbody')?.scrollTo(0, 0); },
  pset: el => { const { k, v } = el.dataset, p = PREFS.flatMap(s => s.l).find(x => x.k === k); setPref(k, p.num ? +v : v); },
  ppick: el => { const k = el.dataset.k, p = PREFS.flatMap(s => s.l).find(x => x.k === k), o = typeof p.o === 'function' ? p.o() : p.o; menu(el, Object.entries(o).map(([v, t]) => ({ t, on: prefVal(k) === v, f: () => setPref(k, v) }))); },
  pnum: el => { const p = PREFS.flatMap(s => s.l).find(x => x.k === el.dataset.k); setPref(p.k, Math.max(p.min, Math.min(p.max, prefVal(p.k) + p.step * +el.dataset.d))); },
  copyprefs: () => copyText(JSON.stringify(S.ui, null, 2)), resetprefs: () => { const was = S.ui; S.ui = Object.assign(clone(SEED.ui), { tab: 'prefs' }); look(); persist(); badges(); drawPrefs(); toast('Settings are back to the start', { label: 'Undo', fn: () => { S.ui = was; look(); badges(); drawPrefs(); } }); },
  reset: el => { if (!el.dataset.sure) { el.dataset.sure = 1; el.lastChild.textContent = ' Tap again to throw away your changes'; return; } try { localStorage.removeItem(KEY); } catch { } const tab = S.ui.tab; S = clone(SEED); S.ui.tab = tab; undoStack = []; redoStack = []; E.tabs = []; E.path = null; F.panes = [newPane('')]; F.on = 0; F.split = false; clearReview(); R.at = A.at = B.at = null; touchFiles(); touchEvents(); look(); badges(); drawPrefs(); toast('Everything is back to the start'); },
});
document.addEventListener('change', e => { const k = e.target.dataset?.pref; if (k) setPref(k, e.target.checked); });
