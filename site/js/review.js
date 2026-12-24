// Review: everything agents did, want to do, or were stopped from doing, in one list.
// An agent rarely changes one file, so the list is made of tasks. A task of 60 files is one row until you open it.
const KIND = {
  edit: ['Edited', 'pencil-simple'], create: ['Created', 'file-plus'], move: ['Moved', 'arrow-bend-up-right'], copy: ['Copied', 'copy'], delete: ['Deleted', 'trash'], handover: ['Gave to Linux', 'export'], fetch: ['Copied to Linux', 'export'],
  read: ['Read', 'eye'], search: ['Searched', 'magnifying-glass'], rule: ['Rules changed', 'shield-check'], pause: ['Paused agents', 'pause'], resume: ['Resumed agents', 'play'], connect: ['Connected', 'plugs-connected'],
};
const STATE = { wait: ['Waiting', 'hand-palm'], done: ['Saved', 'check'], undone: ['Undone', 'arrow-u-up-left'], declined: ['Declined', 'x'], stopped: ['Stopped', 'prohibit'], ok: ['Done', 'check'] };
const SHOW = { wait: 'Waiting', changes: 'Changes', stopped: 'Stopped', all: 'Everything' };
const GROUPS = { run: 'Task', day: 'Day', who: 'Agent', place: 'Place', path: 'File', none: 'Nothing' };
const R = { show: 'changes', q: '', who: new Set(), place: new Set(), kind: new Set(), day: null, run: null, path: null, open: new Set(), sel: new Set(), at: null, from: null, max: 300, more: new Set(), whole: false, last: null };
const EV_PAGE = 300;

// ---------- Filtering
/** Words to look for, plus agent: in: kind: is: and ext: for the exact ones. */
function parseQ(q) {
  const o = { words: [], keys: [] };
  for (const w of q.match(/(\w+:)?"[^"]*"|\S+/g) || []) { const m = w.match(/^(agent|in|kind|is|ext|task):"?([^"]*)"?$/i); m ? m[2] && o.keys.push([m[1].toLowerCase(), m[2].toLowerCase()]) : o.words.push(w.replace(/"/g, '').toLowerCase()); }
  return o;
}
const titleRun = e => S.runs[e.run]?.title || '';
function matches(e, but) {
  if (but !== 'show') { if (R.show === 'wait' ? e.st !== 'wait' : R.show === 'changes' ? !isChange(e) || e.st === 'stopped' : R.show === 'stopped' ? e.st !== 'stopped' : false) return false; }
  if (but !== 'who' && R.who.size && !R.who.has(e.who)) return false;
  if (but !== 'place' && R.place.size && !R.place.has(place1(e)) && !e.moves?.some(m => R.place.has(P.place(m[1])))) return false;
  if (but !== 'kind' && R.kind.size && !R.kind.has(e.kind)) return false;
  if (but !== 'day' && R.day && dayStart(e.at) !== R.day) return false;
  if (R.run && e.run !== R.run) return false;
  if (R.path && !P.under(e.path || '', R.path) && !e.moves?.some(m => P.under(m[1], R.path) || P.under(m[0], R.path))) return false;
  if (R.q) {
    const { words, keys } = R.pq;
    for (const [k, v] of keys) if (!({ agent: e.who, in: e.path || '', kind: KIND[e.kind][0] + ' ' + e.kind, is: STATE[e.st][0] + ' ' + e.st, ext: P.ext(e.path || ''), task: titleRun(e) }[k] || '').toLowerCase().includes(v)) return false;
    if (words.length) { const hay = `${e.path} ${e.moves ? e.moves.flat().join(' ') : ''} ${e.who} ${titleRun(e)} ${e.note || ''} ${e.text || ''} ${KIND[e.kind][0]}`.toLowerCase(); if (!words.every(w => hay.includes(w) || (w.length > 2 && ((e.after || '').toLowerCase().includes(w) || (e.before || '').toLowerCase().includes(w))))) return false; }
  }
  return true;
}
const filtered = but => S.events.filter(e => matches(e, but));
const anyFilter = () => !!(R.who.size || R.place.size || R.kind.size || R.day || R.run || R.path || R.q);
function clearReview() { R.who.clear(); R.place.clear(); R.kind.clear(); Object.assign(R, { day: null, run: null, path: null, q: '', pq: null, max: EV_PAGE }); const i = $('#rq'); if (i) i.value = ''; }
function reviewWith(f, show = 'changes') { clearReview(); R.sel.clear(); R.show = show; R.at = R.from = null; f(); tabTo('review'); }
const reviewRun = run => { const l = S.events.filter(e => e.run === run); reviewWith(() => { R.run = run; R.at = 'run:' + run; }, l.some(isChange) ? 'changes' : 'all'); };
const reviewPath = p => reviewWith(() => { R.path = p; });
const reviewWho = w => reviewWith(() => R.who.add(w), 'all');

// ---------- Words and marks for one entry
const titleOf = e => e.kind === 'move' && e.moves.length > 1 ? `${e.moves.length} files moved` : P.name(e.path || '') || KIND[e.kind][0];
const stateIcon = e => `<span class="sti s-${e.st}" title="${KIND[e.kind][0]}, ${STATE[e.st][0].toLowerCase()}">${ico(KIND[e.kind][1])}</span>`;
const plusMinus = (a, d) => `<span class="esz">${a ? `<b class="plus">+${a.toLocaleString()}</b>` : ''}${d ? `<b class="minus">−${d.toLocaleString()}</b>` : ''}</span>`;
const sizeOf = e => e.add != null ? plusMinus(e.add, e.del) : e.kind === 'move' && e.moves.length > 1 ? `<span class="esz mut">${e.moves.length}</span>` : '<span class="esz"></span>';
const statePill = (e, row) => ['done', 'ok'].includes(e.st) || (row && e.st === 'wait') ? '' : `<span class="stp s-${e.st}">${STATE[e.st][0]}</span>`;
const sum = l => { const o = { add: 0, del: 0, n: 0, wait: 0, done: 0, undone: 0, declined: 0, stopped: 0, read: 0, places: new Set() }; for (const e of l) { if (e.st !== 'ok') o[e.st]++; if (isChange(e) && e.st !== 'stopped') { o.n += e.moves?.length || 1; o.add += e.add || 0; o.del += e.del || 0; o.places.add(place1(e)); } else if (e.st === 'ok') o.read++; } return o; };

// ---------- The list
function groupsOf(l) {
  const key = { run: e => e.run, day: e => dayStart(e.at), who: e => e.who, place: e => place1(e) || 'No place', path: e => e.moves?.length > 1 ? P.dir(e.path) : e.path || 'No file', none: () => '' }[S.ui.group], m = new Map();
  for (const e of l) { const k = key(e); m.has(k) ? m.get(k).push(e) : m.set(k, [e]); }
  return [...m].map(([k, a]) => ({ k: String(k), a, w: a.filter(e => e.st === 'wait').length, at: a[0].at }));
}
const groupTitle = g => S.ui.group === 'run' ? titleRun(g.a[0]) || 'Without a task name' : S.ui.group === 'day' ? dayName(g.at) : g.k;
function evRow(e, inRun) {
  const sel = R.sel.has(e.id), sub = [P.dir(e.path || '') || (e.text ? `${e.kind === 'search' ? '“' + e.text + '”' : e.text}` : ''), !inRun && S.ui.group === 'run' ? titleRun(e) : ''].filter(Boolean);
  const quick = e.st === 'wait' ? `<button class="ib sm" data-act="decline" data-id="${e.id}" title="Decline" aria-label="Decline">${ico('x')}</button><button class="ib sm okb" data-act="approve" data-id="${e.id}" title="Approve" aria-label="Approve">${ico('check')}</button>` : e.st === 'done' ? `<button class="ib sm" data-act="undoev" data-id="${e.id}" title="Undo" aria-label="Undo">${ico('arrow-u-up-left')}</button>` : '';
  return `<div class="ev ${inRun ? 'in' : ''} ${R.at === e.id ? 'on' : ''} ${sel ? 'sel' : ''} e-${e.st}" data-key="${e.id}" data-ev="${e.id}" role="option" aria-selected="${R.at === e.id}"><button class="ck" data-act="evtick" data-id="${e.id}" aria-label="Select ${esc(titleOf(e))}" aria-pressed="${sel}">${ico(sel ? 'check-square' : 'square')}</button>${stateIcon(e)}<div class="who"><span class="nm">${esc(titleOf(e))}</span><small>${sub.map(s => `<span>${esc(s)}</span>`).join('')}${inRun ? '' : `<span class="seat">${esc(seat(e.who))}</span>`}</small></div>${statePill(e, 1)}${sizeOf(e)}<span class="eby">${inRun && S.ui.group !== 'who' ? '' : esc(seat(e.who))}</span><time title="${when(e.at, 1)}">${S.ui.group === 'day' || dayStart(e.at) === dayStart(Date.now()) || inRun ? clock(e.at) : new Date(e.at).toLocaleDateString([], { day: 'numeric', month: 'short' })}</time><span class="qk">${quick}</span></div>`;
}
function groupRow(g, open) {
  const s = sum(g.a), e = g.a[0], id = 'run:' + g.k, run = S.ui.group === 'run', on = run && R.at === id, all = g.a.every(x => R.sel.has(x.id)), some = !all && g.a.some(x => R.sel.has(x.id));
  const where = [...s.places].filter(Boolean), seats = S.ui.group === 'who' ? '' : [...new Set(g.a.map(x => seat(x.who)))].slice(0, 2).join(', '), sub = [s.n ? plural(s.n, 'file') : `${g.a.length} entries`, S.ui.group === 'place' ? '' : where.slice(0, 2).join(', ') + (where.length > 2 ? ` and ${where.length - 2} more` : '')].filter(Boolean);
  const ic = run ? agentIcon(e.who) : S.ui.group === 'day' ? 'calendar-blank' : S.ui.group === 'who' ? agentIcon(g.k) : S.ui.group === 'place' ? placeOf(g.k)?.icon || 'folder' : node(g.k) ? kind(g.k)[1] : 'file';
  return `<div class="ev grpr ${on ? 'on' : ''} ${g.w ? 'e-wait' : ''}" data-key="g-${esc(g.k)}" data-grp="${esc(g.k)}" role="option" aria-selected="${on}" aria-expanded="${open}"><button class="ck" data-act="grptick" data-k="${esc(g.k)}" aria-label="Select all of ${esc(groupTitle(g))}" aria-pressed="${all}">${ico(all ? 'check-square' : some ? 'minus-square' : 'square')}</button><button class="tw" data-act="grpopen" data-k="${esc(g.k)}" aria-label="${open ? 'Fold' : 'Unfold'} ${esc(groupTitle(g))}">${ico(open ? 'caret-down' : 'caret-right')}</button><div class="who"><span class="nm">${ico(ic)} ${esc(groupTitle(g))}</span><small>${sub.map(x => `<span>${esc(x)}</span>`).join('')}${seats ? `<span class="seat">${esc(seats)}</span>` : ''}</small></div>${g.w ? `<span class="stp s-wait">${g.w} waiting</span>` : s.stopped ? `<span class="stp s-stopped">${s.stopped} stopped</span>` : s.undone ? `<span class="stp s-undone">${s.undone} undone</span>` : ''}${s.add || s.del ? plusMinus(s.add, s.del) : '<span class="esz"></span>'}<span class="eby">${esc(seats)}</span><time title="${when(g.at, 1)}">${dayStart(g.at) === dayStart(Date.now()) ? clock(g.at) : new Date(g.at).toLocaleDateString([], { day: 'numeric', month: 'short' })}</time><span class="qk">${g.w ? `<button class="btn sm ink" data-act="grpok" data-k="${esc(g.k)}" title="Approve ${g.w === 1 ? 'it' : 'all ' + g.w}">${ico('check')}<span>${g.w}</span></button>` : ''}</span></div>`;
}
const isOpen = g => R.open.has(g.k) !== (S.ui.group === 'day' || !!R.path);
function listRows() {
  const l = filtered().reverse(), gs = groupsOf(l);
  R.flat = l; R.groups = gs;
  if (S.ui.group === 'run' || S.ui.group === 'none') gs.sort((a, b) => !!b.w - !!a.w || b.at - a.at); else if (S.ui.group === 'place' || S.ui.group === 'who') gs.sort((a, b) => b.w - a.w || b.a.length - a.a.length);
  let out = '', n = 0, sect = null;
  R.order = [];
  const head = t => { if (t !== sect) { sect = t; out += `<h3 class="sect ${t === 'Waiting for you' ? 'wt' : ''}" data-key="s-${esc(t)}">${esc(t)}</h3>`; } };
  const put = (e, inRun) => { if (n++ < R.max) { out += evRow(e, inRun); R.order.push(e.id); } };
  if (S.ui.group === 'none') { l.sort((a, b) => (b.st === 'wait') - (a.st === 'wait') || b.at - a.at).forEach(e => { if (n < R.max) head(e.st === 'wait' ? 'Waiting for you' : dayName(e.at)); put(e); }); }
  else for (const g of gs) {
    if (n >= R.max) { n += g.a.length; continue; }
    if (S.ui.group === 'run') head(g.w ? 'Waiting for you' : dayName(g.at));
    if (g.a.length === 1 && S.ui.group === 'run') { put(g.a[0]); continue; }
    const open = isOpen(g);
    out += groupRow(g, open); n++; if (S.ui.group === 'run') R.order.push('run:' + g.k);
    if (open) { const cap = R.more.has(g.k) ? 1e9 : 50; g.a.slice(0, cap).forEach(e => put(e, true)); if (g.a.length > cap) out += `<button class="more in" data-key="m-${esc(g.k)}" data-act="grpmore" data-k="${esc(g.k)}">${g.a.length - cap} more in this ${S.ui.group === 'run' ? 'task' : 'group'}</button>`; }
  }
  if (n > R.max) out += '<button class="more" data-key="more" data-act="rmore">Show older entries</button>';
  return out;
}
/** Two weeks at a glance. A tap on a day shows only that day. */
function histogram() {
  const days = 14, today = dayStart(Date.now()), b = Array.from({ length: days }, (_, i) => ({ d: dayStart(today - (days - 1 - i) * DAY + 36e5 * 3), done: 0, wait: 0, stopped: 0 })), at = new Map(b.map(x => [x.d, x]));
  for (const e of filtered('day')) { const x = at.get(dayStart(e.at)); if (x) x[e.st === 'wait' ? 'wait' : e.st === 'stopped' ? 'stopped' : 'done'] += e.moves?.length || 1; }
  const max = Math.max(4, ...b.map(x => x.done + x.wait + x.stopped)), h = n => n ? Math.max(3, n / max * 36) : 0;
  const lab = x => `${dayName(x.d)}: ${[x.done && `${x.done} ${R.show === 'all' ? 'done' : 'changed'}`, x.wait && `${x.wait} waiting`, x.stopped && `${x.stopped} stopped`].filter(Boolean).join(', ') || 'nothing'}`;
  return `<div class="hist14" role="group" aria-label="Entries per day, the last two weeks"><div class="bars">${b.map(x => `<button data-act="rday" data-d="${x.d}" aria-pressed="${R.day === x.d}" aria-label="${lab(x)}" data-tip="${lab(x)}"><i class="b-stopped" style="height:${h(x.stopped)}px"></i><i class="b-wait" style="height:${h(x.wait)}px"></i><i class="b-done" style="height:${h(x.done)}px"></i></button>`).join('')}</div><div class="axis"><span>${new Date(b[0].d).toLocaleDateString([], { day: 'numeric', month: 'short' })}</span><span class="legend"><i class="b-done"></i>${R.show === 'all' ? 'Done' : 'Changed'}<i class="b-wait"></i>Waiting<i class="b-stopped"></i>Stopped</span><span>Today</span></div></div>`;
}
function chipsOn() {
  const c = (t, k, v) => `<button class="chip on" data-act="rdrop" data-k="${k}" data-v="${esc(v)}">${esc(t)}${ico('x')}</button>`, l = [];
  if (R.run) l.push(c(S.runs[R.run]?.title || 'One task', 'run', ''));
  if (R.path) l.push(c((isDir(R.path) ? 'In ' : '') + P.name(R.path), 'path', ''));
  if (R.day) l.push(c(dayName(R.day), 'day', ''));
  R.who.forEach(w => l.push(c(w, 'who', w))); R.place.forEach(p => l.push(c(p, 'place', p))); R.kind.forEach(k => l.push(c(KIND[k][0], 'kind', k)));
  return l.length ? `<div class="chips onl">${l.join('')}<button class="chip clear" data-act="rclear">Clear</button></div>` : '';
}
function drawReview() {
  if (S.ui.tab !== 'review') return;
  R.pq = R.q ? parseQ(R.q) : null;
  const w = waiting().length, stop = S.events.filter(e => e.st === 'stopped').length, nar = narrow();
  let rows = listRows();
  // On a wide screen something is always open beside the list.
  if (!nar && !R.at && R.flat.length) { R.at = R.order[0] || (R.flat.find(e => e.st === 'wait') || R.flat[0]).id; rows = listRows(); }
  const l = R.flat, s = sum(l), picked = l.filter(e => R.sel.has(e.id));
  const nf = R.who.size + R.place.size + R.kind.size, sel = { w: picked.filter(e => e.st === 'wait').length, d: picked.filter(e => e.st === 'done').length };
  morph($('#rlist'), `<header class="top"><button class="ib ${nf ? 'on' : ''}" data-act="side" data-s="l" aria-label="Filters" title="Filters" ${nar ? '' : `aria-pressed="${sideOpen('l')}"`}>${ico('funnel-simple')}</button><div class="ttl0"><b>Review</b><small>${w ? `${w} waiting for you` : 'Nothing is waiting'}</small></div><i class="sp"></i>${s.wait > 1 && !nar ? `<button class="btn sm" data-act="approveshown">${ico('scan-smiley')} Approve ${anyFilter() ? s.wait : 'all ' + w}</button>` : ''}<button class="ib" data-act="reviewmenu" aria-label="Group and more" title="Group and more">${ico('dots-three-circle')}</button></header>
    <div class="rbar"><span class="seg txt" role="group" aria-label="Show">${Object.entries(SHOW).map(([k, t]) => `<button data-act="rshow" data-k="${k}" aria-pressed="${R.show === k}">${t}${k === 'wait' && w ? `<em class="s-wait">${w}</em>` : k === 'stopped' && stop && !nar ? `<em>${stop}</em>` : ''}</button>`).join('')}</span><label class="filter wide1">${ico('magnifying-glass')}<input id="rq" value="${esc(R.q)}" placeholder="${nar ? 'Search files, tasks and text' : 'Search files, tasks and changed text. Or in:Atlas kind:deleted ext:md'}" aria-label="Search" autocapitalize="off" spellcheck="false"></label></div>
    ${S.ui.hist ? histogram() : ''}${chipsOn()}
    <div class="list evs" id="evs" role="listbox" tabindex="0" aria-label="Changes">${rows || `<div class="empty">${ico(R.show === 'wait' ? 'checks' : 'list-checks')}<b>${anyFilter() ? 'Nothing matches' : R.show === 'wait' ? 'All caught up' : 'Nothing here yet'}</b><p>${anyFilter() ? '' : 'What agents ask for and do shows up here.'}</p>${anyFilter() ? '<button class="btn" data-act="rclear">Clear the filters</button>' : ''}</div>`}</div>
    ${picked.length ? `<div class="selbar"><b>${picked.length} selected</b><i class="sp"></i>${sel.w ? `<button class="btn sm" data-act="bulkno">Decline ${sel.w}</button><button class="btn sm ink" data-act="bulkok">${ico('scan-smiley')} Approve ${sel.w}</button>` : ''}${sel.d ? `<button class="btn sm" data-act="bulkundo">${ico('arrow-u-up-left')} Undo ${sel.d}</button>` : ''}<button class="ib" data-act="bulknone" aria-label="Clear the selection">${ico('x')}</button></div>` : `<div class="foot"><span>${s.n ? `${s.n.toLocaleString()} files` : `${l.length} entries`}${s.add || s.del ? `, +${s.add.toLocaleString()} −${s.del.toLocaleString()} lines` : ''}</span><i class="sp"></i><span title="Each entry seals the one before it, so none can be changed or removed unnoticed">${ico('seal-check')} ${S.events.length.toLocaleString()} ${nar ? 'logged' : 'in the log'}, intact</span></div>`}`);
  drawFacets(); drawDetail();
}
function drawFacets() {
  const row = (f, v, t, i, n) => `<button class="fr ${R[f].has(v) ? 'on' : ''}" data-act="rfacet" data-f="${f}" data-v="${esc(v)}" aria-pressed="${R[f].has(v)}">${ico(i)}<span>${esc(t)}</span><em>${n.toLocaleString()}</em></button>`;
  const facet = (f, title, key, name, icn) => {
    const m = new Map(); filtered(f).forEach(e => { const k = key(e); if (k) m.set(k, (m.get(k) || 0) + 1); }); R[f].forEach(k => m.has(k) || m.set(k, 0));
    const l = [...m].sort((a, b) => R[f].has(b[0]) - R[f].has(a[0]) || b[1] - a[1]), cap = R.more.has('f' + f) ? 1e9 : 8;
    return l.length ? `<h4>${title}</h4>${l.slice(0, cap).map(([k, n]) => row(f, k, name(k), icn(k), n)).join('')}${l.length > cap ? `<button class="moreb" data-act="facetmore" data-f="${f}">${l.length - cap} more</button>` : ''}` : '';
  };
  morph($('#rfilter'), `<i class="grip"></i><div class="sh"><b>Filters</b>${anyFilter() ? '<button class="link" data-act="rclear">Clear</button>' : ''}</div><div class="sidel">${facet('who', 'Who', e => e.who, k => k, agentIcon)}${facet('place', 'Place', place1, k => k, k => placeOf(k)?.icon || 'folder')}${facet('kind', 'What', e => e.kind, k => KIND[k][0], k => KIND[k][1])}</div>`);
}

// ---------- One entry, or one task
const diffs = new Map();
function bodyOf(e, o = {}) {
  if (e.kind === 'edit' || e.kind === 'create') {
    const skip = new Set(SKIP[e.id] || []), split = o.split ?? (S.ui.diff === 'split' && !narrow()), key = [e.id, e.st, [...skip], split, R.whole, e.after.length].join();
    if (!diffs.has(key)) { if (diffs.size > 60) diffs.clear(); const d = diff(e.kind === 'create' ? '' : mask(e.before).text, mask(e.after).text); diffs.set(key, diffHTML(d, { split, whole: R.whole, ...(e.st === 'wait' && e.kind === 'edit' && hunks(d) > 1 ? { skip, pick: e.id } : {}) })); }
    return diffs.get(key);
  }
  if (e.kind === 'move') { const cap = R.more.has(e.id) ? 1e9 : 40; return `<div class="mv">${e.moves.slice(0, cap).map(([a, b]) => { const same = P.dir(a) === P.dir(b); return `<div><span>${esc(P.name(a))}<small>${esc(P.dir(a))}</small></span>${ico('arrow-right')}<b>${esc(same ? P.name(b) : P.name(b) === P.name(a) ? P.dir(b) + '/' : b)}</b></div>`; }).join('')}</div>${e.moves.length > cap ? `<button class="more" data-act="movemore" data-id="${e.id}">${e.moves.length - cap} more</button>` : ''}`; }
  if (e.kind === 'delete') { const n = e.gone || node(e.path), t = n && n.t === 'f' && !n.bin && !n.db && n.c; return `<p class="mut">${n ? fmtSize(bytes(n)) + '. ' : ''}${e.st === 'wait' ? 'A copy is kept, so you can put it back.' : e.st === 'done' ? 'A copy is kept. Undo puts it back.' : ''}</p>${t ? diffHTML(diff(mask(t).text, '').slice(0, 60).filter(l => l.k !== '+')) : ''}`; }
  if (e.kind === 'handover') return `<p>Linux gets its own copy of ${esc(P.name(e.path))}${node(e.path) ? `, ${fmtSize(size(e.path))}` : ''}. The original stays as it is.</p>`;
  if (e.st === 'stopped') return `<p>${esc({ PATH_EXCLUDED: 'Your rules block this path, so the agent got an error and no content.', READ_ONLY: 'This place is read only for agents, so nothing was changed.', DELETE_OFF: 'Deleting is turned off for this place.', BRIDGE_PAUSED: 'Agents were paused at the time.' }[e.code] || 'A rule stopped this.')}</p><p class="mut">The agent was told <code>${esc(e.code)}</code></p>`;
  const h = node(e.path) ? secretsIn(e.path).length : 0;
  return `<p>${e.kind === 'read' ? 'Nothing was changed. The agent read this.' : e.kind === 'search' ? `Nothing was changed. The agent looked ${e.text ? `for “${esc(e.text)}”` : 'through it'}.` : e.text ? `Set to: ${esc(e.text)}` : ''}</p>${h ? `<p class="mut">${ico('eye-slash')} ${plural(h, 'private value')} in it stayed hidden.</p>` : ''}`;
}
const allSkipped = e => { const n = (SKIP[e.id] || []).length; return n > 0 && n === hunks(diff(mask(e.before).text, mask(e.after).text)); };
const approveWord = e => { const n = (SKIP[e.id] || []).length; return n ? `Approve ${hunks(diff(mask(e.before).text, mask(e.after).text)) - n} parts` : 'Approve'; };
function drawDetail() {
  const el = $('#rdetail'), at = R.at, nar = narrow();
  const e = at && !at.startsWith('run:') && S.events.find(x => x.id === at), run = at?.startsWith('run:') && S.events.filter(x => x.run === at.slice(4));
  if (!e && !run?.length) { morph(el, `<i class="grip"></i><div class="empty">${ico('list-checks')}<b>Pick a change to see it</b></div>`); return; }
  const i = R.order?.indexOf(at) ?? -1, k = t => nar ? '' : `<kbd>${t}</kbd>`;
  const bar = `<header class="dhead">${nar ? `<button class="ib" data-act="rback" aria-label="Back">${ico('caret-left')}</button>` : ''}<span class="mut">${R.from && nar ? esc(S.runs[R.from.slice(4)]?.title || '') : i >= 0 ? `${i + 1} of ${R.order.length}` : ''}</span><i class="sp"></i><button class="ib sm" data-act="rstep" data-d="-1" title="Previous" aria-label="Previous">${ico('caret-up')}</button><button class="ib sm" data-act="rstep" data-d="1" title="Next" aria-label="Next">${ico('caret-down')}</button><button class="ib sm" data-act="evmenu" aria-label="More">${ico('dots-three')}</button></header>`;
  morph(el, `<i class="grip"></i>${bar}${e ? oneHTML(e, k) : runHTML(at.slice(4), run)}`);
  if (R.last !== at) { R.last = at; const b = $('.dbody', el); if (b) b.scrollTop = 0; }
}
function oneHTML(e, k) {
  const run = S.runs[e.run], mates = S.events.filter(x => x.run === e.run && isChange(x)), left = mates.filter(x => x.st === 'wait' && x !== e), why = e.st === 'done' ? stuck(e) : null, d = e.kind === 'edit' || e.kind === 'create';
  return `<div class="dbody"><div class="dt">${stateIcon(e)}<div><h2>${esc(titleOf(e))}</h2><button class="link pathl" data-act="revealev" data-id="${e.id}">${esc(e.moves?.length > 1 ? P.dir(e.path) : e.path || '')}</button></div>${sizeOf(e)}</div>
    <p class="dmeta">${ico(agentIcon(e.who))} ${esc(e.who)}<span>${when(e.at, 1)}</span>${statePill(e)}</p>
    ${e.st === 'wait' ? `<ul class="why">${e.why.map(w => `<li class="${/private|Delet/.test(w) ? 'bad' : ''}">${ico('hand-palm')} ${esc(w)}</li>`).join('')}</ul>` : ''}${e.note ? `<blockquote class="note">${esc(e.note)}</blockquote>` : ''}${e.failed ? `<p class="acc no">${ico('warning')} ${esc(e.failed)}</p>` : ''}${e.answer ? `<p class="mut">You said: ${esc(e.answer)}</p>` : ''}
    ${run && mates.length > 1 && !R.run ? `<button class="taskl" data-act="torun" data-k="${e.run}">${ico('stack')}<span>${esc(run.title)}</span><em>${mates.length} changes</em>${ico('caret-right')}</button>` : ''}
    ${d ? `<div class="dtools"><span class="seg txt ${narrow() ? 'nope' : ''}" role="group" aria-label="Compare"><button data-act="dmode" data-k="unified" aria-pressed="${S.ui.diff === 'unified'}">Together</button><button data-act="dmode" data-k="split" aria-pressed="${S.ui.diff === 'split'}">Side by side</button></span><button class="chip ${R.whole ? 'on' : ''}" data-act="dwhole" aria-pressed="${R.whole}">Whole file</button></div>` : ''}${bodyOf(e)}</div>
    ${e.st === 'wait' ? `<footer class="act"><input class="in" id="note-${e.id}" data-note="${e.id}" value="${esc(NOTE[e.id] || '')}" placeholder="Say what to do instead" aria-label="Say what to do instead"><div class="two">${left.length ? `<button class="btn" data-act="approverun" data-k="${e.run}" title="Everything still waiting in this task">All ${left.length + 1}</button>` : ''}<button class="btn grow1" data-act="decline" data-id="${e.id}">Decline ${k('D')}</button><button class="btn ink grow1" data-act="approve" data-id="${e.id}" ${allSkipped(e) ? 'disabled' : ''}>${ico('scan-smiley')} ${approveWord(e)} ${k('A')}</button></div></footer>`
      : e.st === 'done' ? `<footer class="act"><div class="two">${why ? `<span class="mut grow1">${esc(why)}</span>` : ''}<button class="btn ${why ? '' : 'grow1'}" data-act="undoev" data-id="${e.id}" ${why ? 'disabled' : ''}>${ico('arrow-u-up-left')} Undo ${k('U')}</button></div></footer>`
      : e.st === 'stopped' && placeOf(e.path) ? `<footer class="act"><div class="two"><button class="btn grow1" data-act="rules" data-p="${esc(e.path)}">${ico('shield-check')} Change the rules</button></div></footer>` : ''}`;
}
/** A whole task: what was asked, what came of it, and every file by folder. */
function runHTML(id, l) {
  const r = S.runs[id], s = sum(l), ch = l.filter(isChange), dirs = new Map(), live = S.work.find(w => w.run === id && w.total);
  ch.forEach(e => { const d = P.dir(e.path) || 'Top'; dirs.has(d) ? dirs.get(d).push(e) : dirs.set(d, [e]); });
  // One file in each folder: the folder goes beside the name instead of above it.
  const cap = R.more.has('r' + id) ? 1e9 : 80, thin = dirs.size > 3 && dirs.size > ch.length * .5; let n = 0;
  const tile = (v, t, c = '') => v ? `<div class="${c}"><b>${v.toLocaleString()}</b><span>${t}</span></div>` : '';
  return `<div class="dbody"><div class="dt"><span class="sti s-run">${ico(agentIcon(r.who))}</span><div><h2>${esc(r.title)}</h2><p class="dmeta">${esc(r.who)}<span>${when(l[0].at, 1)}${l.at(-1).at - l[0].at > 6e4 ? ` to ${clock(l.at(-1).at)}` : ''}</span></p></div></div>
    ${live ? `<div class="lim h-work"><div><b>Working now</b><span>${live.done} of ${live.total}</span></div><div class="bar3"><i style="width:${live.done / live.total * 100}%"></i></div></div>` : ''}
    <div class="tot">${tile(s.wait, 'waiting', 's-wait')}${tile(s.n - s.wait - s.undone - s.declined > 0 ? s.n - ch.filter(e => e.st !== 'done').reduce((a, e) => a + (e.moves?.length || 1), 0) : 0, 'files changed')}${tile(s.undone, 'undone')}${tile(s.declined, 'declined')}${tile(s.stopped, 'stopped', 's-stopped')}${tile(s.read, 'looked at')}${s.add || s.del ? `<div><b class="pm">${s.add ? `<i class="plus">+${s.add}</i> ` : ''}${s.del ? `<i class="minus">−${s.del}</i>` : ''}</b><span>lines</span></div>` : ''}</div>
    ${[...dirs].map(([d, a]) => n >= cap ? '' : `${thin ? '' : `<h4>${esc(d)} <em>${a.length}</em></h4>`}${a.map(e => n++ < cap ? `<button class="fl e-${e.st}" data-act="fromrun" data-id="${e.id}" data-key="fl-${e.id}">${stateIcon(e)}<span>${esc(titleOf(e))}${thin ? `<small>${esc(P.dir(e.path))}</small>` : ''}</span>${statePill(e, 1)}${sizeOf(e)}</button>` : '').join('')}`).join('')}${ch.length > cap ? `<button class="more" data-act="runmore" data-k="${id}">${ch.length - cap} more</button>` : ''}
    ${s.stopped ? `<h4>Stopped by your rules <em>${s.stopped}</em></h4>${l.filter(e => e.st === 'stopped').slice(0, 20).map(e => `<button class="fl" data-act="fromrun" data-id="${e.id}">${stateIcon(e)}<span>${esc(e.path)}</span></button>`).join('')}` : ''}${s.read ? `<details><summary>Looked at ${s.read}</summary>${l.filter(e => e.st === 'ok').slice(0, 60).map(e => `<button class="fl" data-act="fromrun" data-id="${e.id}">${stateIcon(e)}<span>${esc(e.path || 'places')}</span></button>`).join('')}</details>` : ''}</div>
    ${s.wait ? `<footer class="act"><div class="two"><button class="btn grow1" data-act="declinerun" data-k="${id}">Decline ${s.wait > 1 ? 'all' : ''}</button><button class="btn ink grow1" data-act="approverun" data-k="${id}">${ico('scan-smiley')} Approve ${s.wait > 1 ? 'all ' + s.wait : ''}</button></div></footer>` : s.done ? `<footer class="act"><div class="two"><button class="btn grow1" data-act="undorun" data-k="${id}">${ico('arrow-u-up-left')} Undo ${s.done > 1 ? `all ${s.done} changes` : 'this change'}</button></div></footer>` : ''}`;
}

// ---------- Doing things
function showEv(id, from = null) { R.at = id; R.from = from; if (narrow()) openSide('r'); else { S.ui.sides.reviewr = true; sidesDrawn(); } }
/** After a decision, on to the next one that waits. */
function nextWait(ids) {
  const l = R.order || [], i = Math.max(0, l.indexOf(R.at));
  const still = id => id.startsWith('run:') ? S.events.some(e => e.run === id.slice(4) && e.st === 'wait') : S.events.find(e => e.id === id)?.st === 'wait';
  if (!S.ui.next || !(ids.includes(R.at) || (R.at?.startsWith('run:') && !still(R.at)))) return drawReview();
  const runOf1 = R.from?.slice(4), inRun = runOf1 && S.events.find(e => e.run === runOf1 && e.st === 'wait');
  const nx = inRun ? inRun.id : [...l.slice(i + 1), ...l.slice(0, i)].find(still);
  if (nx) { R.at = nx; if (!inRun) R.from = null; } else if (narrow() && app.dataset.open) { R.at = null; closeSide(); }
  drawReview();
}
const decide = (ids, yes) => yes ? approve(ids, () => nextWait(ids)) : (decline(ids, ids.length === 1 ? NOTE[ids[0]] : ''), nextWait(ids));
const waitIn = run => S.events.filter(e => e.run === run && e.st === 'wait').map(e => e.id);
const grp = k => R.groups.find(g => g.k === k);
function stepEv(d) { const l = R.order || [], i = l.indexOf(R.at), n = l[Math.max(0, Math.min(l.length - 1, i + d))]; if (!n) return; R.at = n; R.from = null; drawReview(); $(`#evs .on`)?.scrollIntoView({ block: 'nearest' }); }
function reviewKey(e) {
  const k = e.key.toLowerCase(), cur = R.at && !R.at.startsWith('run:') ? S.events.find(x => x.id === R.at) : null, run = R.at?.startsWith('run:') ? R.at.slice(4) : null;
  if (k === 'j' || k === 'arrowdown') stepEv(1); else if (k === 'k' || k === 'arrowup') stepEv(-1);
  else if (run && (k === 'arrowright' || k === 'arrowleft' || k === 'enter' || k === ' ')) { const g = grp(run); if (g && (k[0] !== 'a' || isOpen(g) === (k === 'arrowleft'))) ACT.grpopen({ dataset: { k: run } }); }
  else if (k === 'a') { const l = run ? waitIn(run) : cur?.st === 'wait' ? [cur.id] : []; if (l.length) decide(l, true); }
  else if (k === 'd') { const l = run ? waitIn(run) : cur?.st === 'wait' ? [cur.id] : []; if (l.length) decide(l, false); }
  else if (k === 'u') { if (run) ACT.undorun({ dataset: { k: run } }); else if (cur?.st === 'done') undoEvents([cur]); }
  else if (k === 'x' && cur) { R.sel.has(cur.id) ? R.sel.delete(cur.id) : R.sel.add(cur.id); drawReview(); }
  else if (k === '/') $('#rq').focus(); else return false;
  return true;
}
function setIn(set, v) { set.has(v) ? set.delete(v) : set.add(v); }

Object.assign(ACT, {
  approve: el => decide([el.dataset.id], true), decline: el => decide([el.dataset.id], false), approveall: () => decide(waiting().map(e => e.id), true), approveshown: () => decide(R.flat.filter(e => e.st === 'wait').map(e => e.id), true),
  approverun: el => decide(waitIn(el.dataset.k), true), declinerun: el => decide(waitIn(el.dataset.k), false), grpok: el => decide(grp(el.dataset.k).a.filter(e => e.st === 'wait').map(e => e.id), true),
  undoev: el => undoEvents(S.events.filter(e => e.id === el.dataset.id)), undorun: el => { const l = S.events.filter(e => e.run === el.dataset.k && e.st === 'done'); if (l.length) undoEvents(l); },
  hunk: el => { const s = new Set(SKIP[el.dataset.id] || []), h = +el.dataset.h; setIn(s, h); SKIP[el.dataset.id] = [...s]; DRAW[S.ui.tab](); },
  rshow: el => { R.show = el.dataset.k; R.max = EV_PAGE; if (!narrow()) R.at = null; R.sel.clear(); drawReview(); $('#evs').scrollTop = 0; }, rday: el => { const d = +el.dataset.d; R.day = R.day === d ? null : d; if (!narrow()) R.at = null; drawReview(); },
  rfacet: el => { setIn(R[el.dataset.f], el.dataset.v); R.max = EV_PAGE; if (!narrow()) R.at = null; drawReview(); }, facetmore: el => { R.more.add('f' + el.dataset.f); drawFacets(); }, rdrop: el => { const { k, v } = el.dataset; v ? R[k].delete(v) : (R[k] = null); drawReview(); }, rclear: () => { clearReview(); drawReview(); },
  grpopen: el => { setIn(R.open, el.dataset.k); drawReview(); }, grpmore: el => { R.more.add(el.dataset.k); drawReview(); }, movemore: el => { R.more.add(el.dataset.id); drawReview(); }, runmore: el => { R.more.add('r' + el.dataset.k); drawReview(); }, rmore: () => { R.max += EV_PAGE; drawReview(); },
  evtick: (el, ev) => { const id = el.dataset.id, l = (R.order || []).filter(x => !x.startsWith('run:')); if (ev?.shiftKey && R.tick) { const [a, b] = [l.indexOf(R.tick), l.indexOf(id)].sort((x, y) => x - y); l.slice(a, b + 1).forEach(x => R.sel.add(x)); } else setIn(R.sel, id); R.tick = id; drawReview(); }, grptick: el => { const a = grp(el.dataset.k).a, all = a.every(e => R.sel.has(e.id)); a.forEach(e => all ? R.sel.delete(e.id) : R.sel.add(e.id)); drawReview(); },
  bulkok: () => { const l = R.flat.filter(e => R.sel.has(e.id) && e.st === 'wait').map(e => e.id); R.sel.clear(); decide(l, true); }, bulkno: () => { const l = R.flat.filter(e => R.sel.has(e.id) && e.st === 'wait').map(e => e.id); R.sel.clear(); decide(l, false); }, bulkundo: () => { const l = R.flat.filter(e => R.sel.has(e.id)); R.sel.clear(); undoEvents(l.filter(e => e.st === 'done')); }, bulknone: () => { R.sel.clear(); drawReview(); },
  rback: () => { if (R.from) { R.at = R.from; R.from = null; drawReview(); } else closeSide(); }, rstep: el => stepEv(+el.dataset.d), torun: el => { R.at = 'run:' + el.dataset.k; R.from = null; drawReview(); }, fromrun: el => showEv(el.dataset.id, R.at),
  dmode: el => { S.ui.diff = el.dataset.k; persist(); drawReview(); }, dwhole: () => { R.whole = !R.whole; drawReview(); },
  revent: el => { const e = S.events.find(x => x.id === el.dataset.id); reviewWith(() => { R.path = isDir(e.path) ? null : e.path; }, isChange(e) && e.st !== 'stopped' ? 'changes' : 'all'); showEv(e.id); }, rpath: el => reviewPath(el.dataset.p), rrun: el => reviewRun(el.dataset.k), rwho: el => reviewWho(el.dataset.v),
  revealev: el => { const e = S.events.find(x => x.id === el.dataset.id), p = e.moves && e.st === 'done' ? e.moves[0][1] : e.path; node(p) ? isDir(p) ? go(p) : openFile(p) : toast(`${P.name(p)} is no longer there`); },
  reviewmenu: el => menu(el, [{ h: 'Group by' }, ...Object.entries(GROUPS).map(([k, t]) => ({ t, on: S.ui.group === k, f: () => { S.ui.group = k; R.open.clear(); persist(); drawReview(); } })), '-', narrow() && waiting().length > 1 && { t: `Approve all ${waiting().length} waiting`, i: 'scan-smiley', f: () => ACT.approveall() }, { t: 'Unfold everything', i: 'arrows-out-line-vertical', f: () => { R.groups.forEach(g => isOpen(g) || setIn(R.open, g.k)); drawReview(); } }, { t: 'Fold everything', i: 'arrows-in-line-vertical', f: () => { R.groups.forEach(g => isOpen(g) && setIn(R.open, g.k)); drawReview(); } }, { t: 'Timeline', on: S.ui.hist, f: () => { S.ui.hist = !S.ui.hist; persist(); drawReview(); } }, { t: 'Copy this list as a table', i: 'copy', f: () => copyText(['time\tagent\ttask\twhat\tstate\tpath\tadded\tremoved', ...R.flat.map(e => [new Date(e.at).toISOString(), e.who, titleRun(e), e.kind, e.code || e.st, e.path, e.add ?? '', e.del ?? ''].join('\t'))].join('\n')) }, '-', { t: 'Review settings', i: 'gear-six', f: () => openPrefs('review') }]),
  evmenu: el => {
    const e = S.events.find(x => x.id === R.at), run = e ? e.run : R.at.slice(4), first = S.events.find(x => x.run === run), from = e || first, since = S.events.filter(x => x.st === 'done' && x.at >= from.at && x.who !== 'You');
    menu(el, [e && node(e.path) && { t: 'Open the file', i: 'arrow-square-out', f: () => openPath(e.path) }, e && { t: 'Everything on this file', i: 'clock-counter-clockwise', f: () => reviewPath(e.path) }, { t: 'Only this task', i: 'stack', f: () => reviewRun(run) }, { t: `Only ${short(from.who)}${from.who.replace(short(from.who), '')}`, i: agentIcon(from.who), f: () => reviewWho(from.who) }, '-', e?.after != null && { t: 'Copy the new text', i: 'copy', f: () => copyText(e.after) }, since.length > 1 && { t: `Undo this and all ${since.length - 1} changes after it`, i: 'clock-counter-clockwise', bad: 1, f: () => sure(`Undo ${since.length} changes`, () => undoEvents(since)) }]);
  },
});
