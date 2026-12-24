// The two sides, and the swipes that pull them in.
//
// Left is where to look: places, chats, filters. Right is about the thing in front of you: details, usage, one change.
// On a wide screen both stand beside the list. On a phone they slide in, and a swipe does what the button in that
// corner does. So a side without a button has no hidden swipe, and nothing can only be reached by swiping.
const SIDES = {
  files: { l: 'side', r: 'info' }, chat: { l: 'threads', r: 'usage' }, review: { l: 'rfilter', r: 'rdetail' },
  bridge: { r: 'bdetail' }, access: { r: 'adetail' }, prefs: { r: 'pdetail' }, terminal: {},
};
const sideEl = s => { const id = SIDES[S.ui.tab]?.[s]; return id ? $('#' + id) : null; };
// With less room, the parts you can do without start folded away.
const room = s => { const w = app.clientWidth, t = S.ui.tab; return s === 'l' ? t !== 'review' || w > 1560 : t === 'files' || t === 'chat' ? w > 1160 : true; };
const sideOpen = s => narrow() ? app.dataset.open === s : S.ui.sides[S.ui.tab + s] ?? room(s);
function openSide(s) {
  if (!sideEl(s)) return;
  if (narrow()) { closePanel(); app.dataset.open = s; document.activeElement?.blur?.(); } else { S.ui.sides[S.ui.tab + s] = true; persist(); }
  sidesDrawn();
}
function closeSide(s) {
  if (narrow()) delete app.dataset.open; else if (s) { S.ui.sides[S.ui.tab + s] = false; persist(); }
  sidesDrawn();
}
function sidesDrawn() {
  const v = $('#v-' + S.ui.tab);
  if (!v) return;
  v.classList.toggle('no-l', !narrow() && !sideOpen('l'));
  v.classList.toggle('no-r', !narrow() && !sideOpen('r'));
  for (const s of ['l', 'r']) { const el = sideEl(s); if (el) { el.inert = narrow() && !sideOpen(s); const w = S.ui.w[S.ui.tab + s]; el.style.width = !narrow() && w ? w + 'px' : ''; } }
  DRAW[S.ui.tab]?.();
}

/** Where a swipe to the right goes back to, if anywhere. */
function backStep() {
  if (S.ui.tab !== 'files') return null;
  if (E.path) return () => ACT.edback();
  if (S.ui.swipeR === 'list') return null;
  return pane().back.length || cameFrom() ? () => ACT.back() : pane().dir ? () => ACT.up() : null;
}
const swipe = { on: null };
/** True when something under the finger scrolls sideways in that direction, or wants the drag for itself. */
function taken(t, dx) {
  if (t.closest('input[type=range], .rz, .grip, [data-drag], .CodeMirror-focused, input:focus, textarea:focus, [contenteditable]:focus')) return true;
  for (let e = t; e && e !== app; e = e.parentElement) if (e.scrollWidth > e.clientWidth + 2 && /auto|scroll/.test(getComputedStyle(e).overflowX) && (dx > 0 ? e.scrollLeft > 0 : e.scrollLeft < e.scrollWidth - e.clientWidth - 1)) return true;
  return false;
}
function swipeStart(x, y, t) {
  const a = app.getBoundingClientRect();
  swipe.on = narrow() && $('#menu').hidden && $('#pal').hidden && t.closest('#main, #tabs, #panel') ? { x, y, t, edge: x - a.left < 24, tabs: !!t.closest('#tabs'), panel: !!t.closest('#panel'), at: performance.now(), w: a.width } : null;
}
function swipeMove(x, y) {
  const s = swipe.on;
  if (!s) return false;
  const dx = x - s.x, dy = y - s.y;
  if (!s.kind) {
    if (Math.abs(dx) < 9 && Math.abs(dy) < 9) return false;
    if (Math.abs(dx) < Math.abs(dy) * 1.4) { swipe.on = null; return false; }
    if (!s.edge && taken(s.t, dx)) { swipe.on = null; return false; }
    const open = app.dataset.open;
    if (s.tabs) s.kind = S.ui.swipeTabs ? 'tabs' : '';
    else if (PANEL.kind) { s.kind = dx > 0 ? 'panel' : ''; s.el = $('#panel'); }
    else if (open === 'r' && dx > 0 && S.ui.tab === 'review' && R.from) { s.kind = 'back'; s.go = () => ACT.rback(); s.el = $('#rdetail .dbody'); }
    else if (open) { s.kind = (open === 'l') === (dx < 0) ? 'close' : ''; s.el = sideEl(open); s.s = open; }
    else if (dx > 0) { s.go = S.ui.swipeR !== 'off' && backStep(); s.kind = s.go ? 'back' : S.ui.swipeR !== 'off' && sideEl('l') ? 'open' : ''; s.el = s.go ? $('#v-files .work') : sideEl('l'); s.s = 'l'; }
    else { s.kind = S.ui.swipeL && sideEl('r') && !(S.ui.tab === 'review' && !R.at) && !(S.ui.tab === 'access' && !A.at) && !(S.ui.tab === 'bridge' && !B.at) && S.ui.tab !== 'prefs' ? 'open' : ''; s.el = sideEl('r'); s.s = 'r'; }
    if (!s.kind) { swipe.on = null; return false; }
    clearTimeout(holdTimer);
    s.size = s.el?.offsetWidth || s.w;
    s.el?.classList.add('drag');
    $('#veil').classList.add('drag');
  }
  s.dx = dx;
  const p = Math.min(1, Math.abs(dx) / s.size);
  if (s.kind === 'open') { s.el.style.transform = `translateX(${(s.s === 'l' ? -1 : 1) * (1 - p) * 100}%)`; $('#veil').style.opacity = p; }
  if (s.kind === 'close') { const d = s.s === 'l' ? Math.min(0, dx) : Math.max(0, dx); s.el.style.transform = `translateX(${d}px)`; $('#veil').style.opacity = 1 - Math.abs(d) / s.size; }
  if (s.kind === 'panel') s.el.style.transform = `translateX(${Math.max(0, dx)}px)`;
  if (s.kind === 'back') { const d = Math.max(0, dx); s.el.style.transform = `translateX(${d * .5}px)`; s.el.style.opacity = 1 - Math.min(.5, d / s.w); }
  return true;
}
function swipeEnd() {
  const s = swipe.on;
  swipe.on = null;
  if (!s?.kind) return false;
  // A quick flick counts as much as a long drag.
  const v = s.dx / Math.max(1, performance.now() - s.at), rest = s.dx + v * 150, far = Math.abs(rest) > s.size * .36 && Math.sign(rest) === Math.sign(s.dx);
  s.el?.classList.remove('drag');
  $('#veil').classList.remove('drag');
  if (s.el) { s.el.style.transform = ''; s.el.style.opacity = ''; }
  $('#veil').style.opacity = '';
  if (s.kind === 'tabs' && Math.abs(rest) > 60) { const l = shown('tabs'), i = l.indexOf(S.ui.tab), n = l[i + (rest < 0 ? 1 : -1)]; if (i >= 0 && n) tabTo(n); }
  if (far) ({ open: () => openSide(s.s), close: () => closeSide(), panel: closePanel, back: () => s.go() })[s.kind]?.();
  return true;
}
document.addEventListener('touchstart', e => { if (e.touches.length === 1) swipeStart(e.touches[0].clientX, e.touches[0].clientY, e.target); else swipe.on = null; }, { passive: true });
document.addEventListener('touchmove', e => {
  // The veil behind an open menu takes no drags, so the browser cannot turn one into its own "back".
  const mine = swipe.on ? swipeMove(e.touches[0].clientX, e.touches[0].clientY) : e.target.id === 'shade';
  if (mine && e.cancelable) e.preventDefault();
}, { passive: false });
document.addEventListener('touchend', () => swipeEnd());
document.addEventListener('touchcancel', () => { if (swipe.on) { swipe.on.dx = 0; swipeEnd(); } });
// At phone size on a computer the mouse swipes too.
let swallow = false;
document.addEventListener('pointerdown', e => { swallow = false; if (e.pointerType === 'mouse' && e.button === 0) swipeStart(e.clientX, e.clientY, e.target); });
document.addEventListener('pointermove', e => { if (e.pointerType === 'mouse' && swipe.on && swipeMove(e.clientX, e.clientY)) { swallow = true; getSelection()?.removeAllRanges(); } });
document.addEventListener('pointerup', e => { if (e.pointerType === 'mouse') swipeEnd(); });
document.addEventListener('click', e => { if (swallow) { swallow = false; e.stopPropagation(); e.preventDefault(); } }, true);

/** Drags the edge of a side to make it wider, or a column in the file list. */
document.addEventListener('pointerdown', e => {
  const g = e.target.closest('.grip'), c = e.target.closest('.rz');
  if (!g && !c) return;
  e.preventDefault(); e.stopPropagation();
  const x0 = e.clientX, k = c?.dataset.rz, el = g?.parentElement, right = el?.classList.contains('rside'), w0 = k ? colW(k) : el.offsetWidth;
  const move = m => {
    const d = m.clientX - x0;
    if (k) { S.ui.colw[k] = Math.max(48, Math.min(420, Math.round(w0 - d))); drawFiles(); }
    else { const w = Math.max(190, Math.min(app.clientWidth * .62, w0 + (right ? -d : d))); el.style.width = w + 'px'; S.ui.w[S.ui.tab + (right ? 'r' : 'l')] = Math.round(w); }
  };
  const up = () => { removeEventListener('pointermove', move); removeEventListener('pointerup', up); persist(); E.cm?.refresh(); };
  addEventListener('pointermove', move); addEventListener('pointerup', up);
}, true);

/** A list whose rows are dragged into order by their handle, or moved with the arrow keys. */
document.addEventListener('pointerdown', e => {
  const h = e.target.closest('[data-drag]');
  if (!h) return;
  e.preventDefault();
  const li = h.closest('li'), ul = li.parentElement, y0 = e.clientY, tops = [...ul.children].map(x => x.offsetTop), from = [...ul.children].indexOf(li), hgt = li.offsetHeight;
  let to = from;
  li.classList.add('lift');
  const move = m => {
    const d = m.clientY - y0, mid = tops[from] + d + hgt / 2;
    to = tops.reduce((a, t, i) => mid > t ? i : a, 0);
    [...ul.children].forEach((x, i) => { x.style.transform = x === li ? `translateY(${d}px)` : i > from && i <= to ? `translateY(${-hgt}px)` : i < from && i >= to ? `translateY(${hgt}px)` : ''; });
  };
  const up = () => {
    removeEventListener('pointermove', move); removeEventListener('pointerup', up); removeEventListener('pointercancel', up);
    li.classList.remove('lift'); [...ul.children].forEach(x => (x.style.transform = ''));
    if (to !== from) reorder(ul.dataset.list, from, to);
  };
  addEventListener('pointermove', move); addEventListener('pointerup', up); addEventListener('pointercancel', up);
});
document.addEventListener('keydown', e => {
  const h = e.target.closest?.('[data-drag]');
  if (!h || !/^Arrow(Up|Down)$/.test(e.key)) return;
  e.preventDefault(); e.stopPropagation();
  const li = h.closest('li'), ul = li.parentElement, i = [...ul.children].indexOf(li), to = i + (e.key === 'ArrowUp' ? -1 : 1);
  if (to >= 0 && to < ul.children.length) { const k = li.dataset.key; reorder(ul.dataset.list, i, to); $(`[data-list="${ul.dataset.list}"] [data-key="${k}"] [data-drag]`)?.focus(); }
}, true);
function reorder(list, from, to) {
  const l = S.ui[list];
  l.splice(to, 0, l.splice(from, 1)[0]);
  persist(); badges(); DRAW[S.ui.tab]();
}
