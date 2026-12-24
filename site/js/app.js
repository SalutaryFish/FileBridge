// The shell: tabs, menus, panels, the command palette, dragging, shortcuts.
const TABS = [['files', 'Files', 'folders'], ['chat', 'Chat', 'chats-circle'], ['terminal', 'Terminal', 'terminal-window'], ['review', 'Review', 'list-checks'], ['bridge', 'Bridge', 'laptop'], ['access', 'Access', 'shield-check']];
const app = $('#app');
const narrow = () => app.clientWidth < 760, touch = () => matchMedia('(pointer: coarse)').matches;
const DRAW = { files: () => { drawFiles(); E.path && drawEditor(); }, chat: () => drawChat(), terminal: () => drawTerm(!touch()), review: () => drawReview(), bridge: () => drawBridge(), access: () => drawAccess() };
function showTab(k) {
  S.ui.tab = k; persist(); TABS.forEach(([t]) => $('#v-' + t).hidden = t !== k); badges(); closeMenu();
  if (k !== 'files') { closeSide(); DRAW[k](); }
  if (location.hash.slice(1) !== k) try { history.replaceState(null, '', '#' + k); } catch { }
}
function badges() {
  const n = S.proposals.length;
  $('#tabs').innerHTML = `<div class="brand">${ico('bridge')}<b>File-Bridge</b><small>model</small></div>` + TABS.map(([k, t, i]) => `<button data-act="tab" data-t="${k}" aria-current="${S.ui.tab === k ? 'page' : 'false'}" aria-label="${t}${k === 'review' && n ? `, ${n} waiting` : ''}">${ico(i)}<span>${t}</span>${k === 'review' && n ? `<em>${n}</em>` : k === 'bridge' && S.bridge ? '<i class="on"></i>' : ''}</button>`).join('') + `<i class="sp"></i><button class="only-wide" data-act="palette">${ico('command')}<span>Find anything</span></button><button class="only-wide" data-act="frame">${ico('device-mobile')}<span>Phone size</span></button>`;
}
function look() {
  const t = S.ui.theme, r = document.documentElement;
  if (t === 'auto') { if (look.host == null) r.removeAttribute('data-theme'); else r.setAttribute('data-theme', look.host); } else r.setAttribute('data-theme', t);
  app.classList.toggle('dense', S.ui.dense);
}

// ---------- Menus: a list by the button, or a sheet from below on a phone
let menuItems = [];
function menu(at, list) {
  menuItems = list.filter((x, i, l) => x && !(x === '-' && (!i || !l.slice(i + 1).some(Boolean)))).filter((x, i, l) => !(x === '-' && l[i - 1] === '-'));
  const m = $('#menu'), sheet = narrow();
  m.className = sheet ? 'sheet' : ''; m.innerHTML = `${sheet ? '<i class="grab"></i>' : ''}` + menuItems.map((x, i) => x === '-' ? '<hr>' : x.h ? `<h4>${esc(x.h)}</h4>` : `<button role="menuitem" data-i="${i}" class="${x.bad ? 'bad' : ''}">${x.dot ? `<span class="dot t-${x.dot}"></span>` : x.i ? ico(x.i) : ico('check', x.on ? '' : 'none')}<span>${esc(x.t)}${x.s ? `<small>${esc(x.s)}</small>` : ''}</span>${x.on && (x.i || x.dot) ? ico('check') : ''}${x.k && !sheet ? `<kbd>${esc(x.k)}</kbd>` : ''}</button>`).join('');
  $('#shade').hidden = false; m.hidden = false; $('#shade').className = sheet ? 'dim' : '';
  if (!sheet) { const a = app.getBoundingClientRect(), r = at instanceof Element && at.isConnected ? at.getBoundingClientRect() : { left: at.x ?? a.left + 40, right: at.x ?? a.left + 40, bottom: at.y ?? a.top + 80, top: at.y ?? a.top + 80 }; const w = m.offsetWidth, h = m.offsetHeight; m.style.left = Math.max(8, Math.min(r.left - a.left, a.width - w - 8)) + 'px'; const y = r.bottom - a.top + 4; m.style.top = Math.max(8, y + h > a.height - 8 ? Math.min(r.top - a.top - h - 4, a.height - h - 8) : y) + 'px'; } else m.style.left = m.style.top = '';
  $('button', m)?.focus({ preventScroll: true });
}
function closeMenu() { $('#menu').hidden = true; $('#shade').hidden = true; }

// ---------- Panels slide in beside the work. Nothing has to be dismissed first.
const PANEL = { kind: null };
function panel(k, title, html, arg) { PANEL.kind = k; PANEL.arg = arg; const p = $('#panel'); p.onclick = p.oninput = null; p.hidden = false; p.dataset.k = k; $('#ptitle').textContent = title; $('#pbody').innerHTML = html; $('#pbody').scrollTop = 0; if (k === 'look' && isText(arg)) fillFrames(p, node(arg).c); }
function closePanel() { PANEL.kind = null; const p = $('#panel'); p.hidden = true; p.onclick = p.oninput = null; $('#pbody').innerHTML = ''; }
const closeSide = () => app.classList.remove('drawer');

let toastTimer, toastFn;
function toast(t, a) { const el = $('#toast'); toastFn = a?.fn; el.innerHTML = `<span>${esc(t)}</span>${a ? `<button data-act="${a.fn ? 'toastfn' : a.act}">${esc(a.label)}</button>` : ''}`; el.hidden = false; el.classList.remove('show'); void el.offsetWidth; el.classList.add('show'); clearTimeout(toastTimer); toastTimer = setTimeout(() => el.hidden = true, a ? 6000 : 3000); }
async function face(why, then) { const f = $('#face'); f.innerHTML = `<i class="ph ph-scan-smiley"></i><span>${esc(why)}</span>`; f.className = 'go'; f.hidden = false; await wait(720); f.className = 'go ok'; f.firstChild.className = 'ph ph-check-circle'; await wait(320); f.hidden = true; then(); }
async function copyText(t) { try { await navigator.clipboard.writeText(t); toast('Copied'); } catch { panel('copy', 'Copy this', `<textarea class="in" id="copybox" rows="12" readonly aria-label="Text to copy">${esc(t)}</textarea>`); $('#copybox').select(); } }

// ---------- Find anything: files, commands (>), lines (:), text (#)
const COMMANDS = [['New file', 'file-plus', () => ACT.newfile()], ['New folder', 'folder-plus', () => { const p = newItem(target(), 'New folder', null); reveal(p); F.rename = p; drawFiles(); }], ['Bring in files from this device', 'upload-simple', () => ACT.upload()], ['Search inside files', 'magnifying-glass', () => { showTab('files'); searchPanel(); }], ['Rename many files', 'textbox', () => { E.path = null; showTab('files'); if (!pane().sel.size) pane().sel = new Set(items().filter(p => !isDir(p))); drawFiles(); pane().sel.size ? batchPanel() : toast('Open a folder with files in it first'); }], ['Two folders side by side', 'square-split-horizontal', () => { E.path = null; showTab('files'); ACT.split(); }], ['What takes up space', 'treasure-chest', () => { showTab('files'); mapPanel(); }], ['Find duplicates', 'copy-simple', () => go('@dups')], ['Files with private values', 'eye-slash', () => go('@private')], ['See only what agents see', 'robot', () => { showTab('files'); ACT.eyes(); }], ['Undo', 'arrow-u-up-left', () => ACT.undo()], ['Redo', 'arrow-u-up-right', () => ACT.redo()], ['Outline of this file', 'list-dashes', () => E.path && isText(E.path) ? outlinePanel() : toast('Open a text file first')], ['Versions of this file', 'clock-counter-clockwise', () => E.path ? openFile(E.path, 'history') : toast('Open a file first')], ['Approve everything waiting', 'scan-smiley', () => S.proposals.length ? ACT.approveall() : toast('Nothing is waiting')], ['Pause all agents', 'pause', () => { S.paused = !S.paused; persist(); bus('rules'); toast(S.paused ? 'All agents are paused' : 'Agents can work again'); }], ['Light or dark', 'circle-half', () => { const d = getComputedStyle(document.documentElement).colorScheme.includes('dark'); S.ui.theme = d ? 'light' : 'dark'; look(); persist(); }], ['Close all open files', 'x', () => { E.tabs.forEach(t => saveNow(t)); E.tabs = []; E.path = null; drawFiles(); }], ['Keyboard shortcuts', 'keyboard', () => keysPanel()], ...TABS.map(([k, t, i]) => ['Go to ' + t, i, () => { showTab(k); DRAW[k](); }])];
let palPick = null, palAt = 0, palList = [];
function palette(q = '', pick) { palPick = pick || null; const p = $('#pal'); p.hidden = false; $('#shade').hidden = false; $('#shade').className = 'dim'; const i = $('#palq'); i.value = q; i.placeholder = pick ? 'Pick a file' : 'Find a file.  > commands   # text   : line'; palDraw(); i.focus(); i.setSelectionRange(99, 99); }
function closePal() { $('#pal').hidden = true; $('#shade').hidden = true; }
function palDraw() {
  const q = $('#palq').value, k = palPick ? '' : q[0], r = q.slice(1).trim(); palAt = 0;
  if (k === '>') palList = COMMANDS.map(([t, i, f]) => ({ t, i, f, m: r ? fuzzy(r, t) : { score: 0, at: [] } })).filter(x => x.m).sort((a, b) => b.m.score - a.m.score);
  else if (k === '#') { const re = r.length > 1 && makeRe(r, {}); palList = re ? grep(re).flatMap(f => f.hits.slice(0, 3).map(h => ({ t: h.l.trim().slice(0, 90), i: kind(f.p)[1], s: `${P.name(f.p)}, line ${h.n}`, f: () => openFile(f.p, 'edit', h.n) }))).slice(0, 40) : []; }
  else if (k === ':') { const n = parseInt(r); palList = E.path && isText(E.path) ? [{ t: n ? `Go to line ${n}` : `Type a line, 1 to ${textOf(tab()).split('\n').length}`, i: 'hash', f: () => { if (n) { const t = tab(); if (t.mode !== 'split') t.mode = 'edit'; drawEditor(); goLine(Math.min(n, t.doc?.lineCount() || n)); } } }] : [{ t: 'Open a text file first', i: 'hash', f: () => { } }]; }
  else { const all = Object.keys(S.nodes).filter(p => !inTrash(p) && (S.ui.hidden || q[0] === '.' || !P.name(p).startsWith('.'))); palList = (q ? all.map(p => ({ p, m: fuzzy(q, p) })).filter(x => x.m).sort((a, b) => b.m.score - a.m.score) : S.recent.filter(node).map(p => ({ p }))).slice(0, 30).map(({ p, m }) => ({ t: P.name(p), i: kind(p)[1], s: P.dir(p), m: m && { at: m.at.map(i => i - P.dir(p).length - (P.dir(p) ? 1 : 0)) }, f: () => palPick ? palPick(p) : openPath(p) })); if (q && !palPick) COMMANDS.map(([t, i, f]) => ({ t, i, f, s: 'Command', m: fuzzy(q, t) })).filter(x => x.m?.score > 12).slice(0, 3).forEach(x => palList.push(x)); }
  $('#pall').innerHTML = (q || palPick || !palList.length ? '' : '<h4>Recent</h4>') + palList.map((x, i) => `<button class="opt ${i ? '' : 'at'}" data-i="${i}">${ico(x.i)}<span>${x.m ? lit(x.t, x.m.at) : esc(x.t)}</span><em>${esc(x.s || '')}</em></button>`).join('') + (palList.length ? '' : `<p class="mut pad">${k === '#' ? 'Type at least two letters to search inside files.' : 'Nothing matches. Start with > for commands.'}</p>`);
}
const palRun = i => { const x = palList[i]; closePal(); x?.f(); };
$('#palq').oninput = palDraw;
$('#palq').onkeydown = e => { const o = $$('#pall .opt'); if (e.key === 'ArrowDown' || e.key === 'ArrowUp') { e.preventDefault(); o[palAt]?.classList.remove('at'); palAt = (palAt + (e.key === 'ArrowDown' ? 1 : -1) + o.length) % (o.length || 1); o[palAt]?.classList.add('at'); o[palAt]?.scrollIntoView({ block: 'nearest' }); } else if (e.key === 'Enter') { e.preventDefault(); palRun(palAt); } };
$('#pall').onclick = e => { const b = e.target.closest('[data-i]'); if (b) palRun(+b.dataset.i); };
function keysPanel() { const m = /Mac|iPhone|iPad/.test(navigator.platform) ? '⌘' : 'Ctrl '; panel('keys', 'Keyboard shortcuts', [['Anywhere', [[m + 'K', 'Find a file'], [m + '⇧P', 'Commands'], [m + '⇧F', 'Search inside files'], [m + 'Z', 'Undo the last file change']]], ['In a folder', [['↑ ↓', 'Move'], ['⇧ click', 'Select a range'], ['Space', 'Quick look'], ['Enter', 'Open'], ['F2', 'Rename'], [m + 'C, X, V, D', 'Copy, cut, paste, duplicate'], [m + 'A', 'Select everything'], ['⌫', 'Delete'], ['Backspace, ' + m + '↑', 'Up a folder'], [m + 'L', 'Type a path']]], ['While editing', [[m + 'F', 'Find and replace'], [m + 'D', 'Select the next match too'], [m + '/', 'Comment out'], [m + '⇧D', 'Duplicate the line'], ['Alt drag', 'Edit several lines at once'], [m + 'S', 'Save now']]]].map(([h, l]) => `<h4>${h}</h4><dl class="keysl">${l.map(([a, b]) => `<dt><kbd>${a}</kbd></dt><dd>${b}</dd>`).join('')}</dl>`).join('')); }

Object.assign(ACT, {
  tab: el => { const k = el.dataset.t; if (k === 'files' && S.ui.tab === 'files') { E.path ? ACT.browse() : go(''); return; } showTab(k); if (k === 'files') DRAW.files(); closePanel(); }, palette: () => { closeSide(); palette(); }, side: () => app.classList.toggle('drawer'), closepanel: () => closePanel(), frame: () => { document.body.classList.toggle('framed'); badges(); DRAW[S.ui.tab](); }, toastfn: () => { $('#toast').hidden = true; toastFn?.(); }
});

// ---------- Events, all in one place
document.addEventListener('click', e => {
  if (e.target.id === 'shade') { closeMenu(); closePal(); return; } if (e.target.id === 'veil') return closeSide();
  const m = e.target.closest('#menu [data-i]'); if (m) { const x = menuItems[+m.dataset.i]; closeMenu(); x.f?.(); return; }
  const a = e.target.closest('[data-act]'); if (a && !a.disabled) { const pn = a.closest('.pane'); if (pn) F.on = +pn.dataset.pane; ACT[a.dataset.act]?.(a, e); return; }
  const it = e.target.closest('.row, .cell, .crow'), pn = e.target.closest('.pane'); if (pn && F.on !== +pn.dataset.pane) { F.on = +pn.dataset.pane; if (!it) return drawFiles(); }
  if (it) {
    if (e.target.closest('input')) return; if (held) { held = false; return; } const p = it.dataset.p, x = pane(), col = it.classList.contains('crow');
    if (inTrash(p)) { x.sel.has(p) ? x.sel.delete(p) : x.sel.add(p); return drawFiles(); }
    if (touchTap && x.sel.size && !col) { x.sel.has(p) ? x.sel.delete(p) : x.sel.add(p); return drawFiles(); }
    if (touchTap && !(col && isDir(p))) return openPath(p); if (col && isDir(p) && !e.metaKey && !e.ctrlKey && !e.shiftKey) { x.back.push(x.dir); x.dir = p; x.sel.clear(); return drawFiles(); }
    const twice = e.detail > 1; selectRow(p, e); if (twice) return openPath(p); drawFiles(); $('.pane.on .list')?.focus({ preventScroll: true }); return;
  }
  if (pn && e.target.closest('.list') && !e.target.closest('button') && pane().sel.size) { pane().sel.clear(); drawFiles(); }
});
let touchTap = false, held = false, holdTimer;
document.addEventListener('pointerdown', e => { touchTap = e.pointerType === 'touch'; held = false; const it = e.target.closest('.row, .cell, .crow'); if (it && touchTap && !e.target.closest('button, input')) { const { clientX: x, clientY: y } = e; holdTimer = setTimeout(() => { held = true; navigator.vibrate?.(8); const pn = it.closest('.pane'); if (pn) F.on = +pn.dataset.pane; rowMenu({ x, y }, picked(it)); }, 460); } });
for (const k of ['pointerup', 'pointercancel', 'pointermove', 'scroll']) document.addEventListener(k, e => { if (k !== 'pointermove' || Math.abs(e.movementX) + Math.abs(e.movementY) > 4) clearTimeout(holdTimer); }, true);
document.addEventListener('contextmenu', e => { const it = e.target.closest('.row, .cell, .crow, .si[data-drop]'), pn = e.target.closest('.pane'); if (e.target.closest('input, textarea, .CodeMirror, [contenteditable]')) return; if (it || pn) e.preventDefault(); if (touchTap) return; if (pn) F.on = +pn.dataset.pane; if (it?.dataset.p) { if (!pane().sel.has(it.dataset.p)) { pane().sel = new Set([it.dataset.p]); drawFiles(); } rowMenu({ x: e.clientX, y: e.clientY }, [...pane().sel]); } else if (it) rowMenu({ x: e.clientX, y: e.clientY }, [it.dataset.drop]); else if (pn) menu({ x: e.clientX, y: e.clientY }, [{ t: 'New file', i: 'file-plus', f: () => ACT.newfile() }, { t: 'New folder', i: 'folder-plus', f: () => { const p = newItem(target(), 'New folder', null); F.rename = p; drawFiles(); } }, F.clip && { t: 'Paste ' + count(F.clip.paths), i: 'clipboard-text', f: paste }, '-', { t: 'Select everything', i: 'selection-all', f: () => ACT.all() }, { t: 'Details', i: 'info', f: () => infoPanel([]) }]); });
document.addEventListener('dragstart', e => { const it = e.target.closest?.('[draggable][data-p]'); if (!it || touchTap) return e.preventDefault(); const pn = it.closest('.pane'); if (pn) F.on = +pn.dataset.pane; F.drag = picked(it); e.dataTransfer.effectAllowed = 'copyMove'; e.dataTransfer.setData('text/plain', F.drag.join('\n')); const g = $('#ghost'); g.textContent = count(F.drag); e.dataTransfer.setDragImage(g, -10, -6); });
const dropAt = e => { const d = e.target.closest?.('[data-drop]'); return d && (F.drag || e.dataTransfer?.types.includes('Files')) && !F.drag?.some(p => P.under(d.dataset.drop, p)) ? d : null; };
document.addEventListener('dragover', e => { const d = dropAt(e); $$('.over').forEach(x => x !== d && x.classList.remove('over')); if (d) { e.preventDefault(); e.dataTransfer.dropEffect = F.drag && !(e.altKey || e.ctrlKey) ? 'move' : 'copy'; d.classList.add('over'); } else if (e.dataTransfer?.types.includes('Files')) e.preventDefault(); });
document.addEventListener('drop', e => { const d = dropAt(e); $$('.over').forEach(x => x.classList.remove('over')); if (e.dataTransfer?.types.includes('Files') && !F.drag) { e.preventDefault(); const fs = [...e.dataTransfer.files]; if (fs.length) bringIn(fs, d?.dataset.drop || target()); return; } if (!d || !F.drag) return; e.preventDefault(); const to = d.dataset.drop || null; if (!to) { F.drag = null; return toast('Drop it on a place or a folder'); } const cp = e.altKey || e.ctrlKey, ps = F.drag, o = moveTo(ps, to, cp); if (!cp) o.forEach((q, i) => moved(ps[i], q)); F.drag = null; pane().sel.clear(); drawFiles(); if (o.length) say(`${cp ? 'Copied' : 'Moved'} ${count(ps)} to ${P.name(to)}`); });
document.addEventListener('dragend', () => { F.drag = null; $$('.over').forEach(x => x.classList.remove('over')); });
document.addEventListener('input', e => {
  const t = e.target; if (t.matches('[data-filter]')) { F.on = +t.closest('.pane').dataset.pane; pane().q = t.value; drawFiles(); }
  if (t.matches('[data-note]')) C.note[t.dataset.note] = t.value; if (t.matches('[data-test]')) { C.test = t.value; drawAccess(); } if (t.id === 'f-q') findStep(1, true);
  if (t.matches('[data-db]')) { (tab() || E.tmp).dq = t.value; const at = t.selectionStart; redrawDb(); const n = $('#db-q'); n.focus(); n.setSelectionRange(at, at); }
});
document.addEventListener('change', e => {
  const t = e.target; if (t.id === 'picker') { bringIn([...t.files], target()); t.value = ''; }
  if (t.dataset.task != null) { const p = t.closest('[data-md]').dataset.md, c = tab(p) ? textOf(tab(p)) : node(p).c, l = c.split('\n'); l[+t.dataset.task] = l[+t.dataset.task].replace(/\[[ x]\]/i, t.checked ? '[x]' : '[ ]'); editText(p, l.join('\n')); }
  if (t.matches('[data-dbg]')) { const x = tab() || E.tmp; x.group = t.value; x.dsort = null; redrawDb(); }
  if (t.dataset.sw) { const [k, n] = t.dataset.sw.split(':'); if (k === 'pause') { S.paused = t.checked; log('You', t.checked ? 'pause' : 'resume', ''); toast(t.checked ? 'All agents are paused' : 'Agents can work again'); bus('rules'); } else if (k === 'dense' || k === 'hidden') { S.ui[k] = t.checked; look(); persist(); } else { const f = () => setRule(n, p => p[k] = t.checked); (k === 'ask' ? !t.checked : t.checked) ? face(`Loosen the rules for ${n}`, f) : f(); } }
});
document.addEventListener('focusout', e => {
  const t = e.target; if (t.id === 'rename' && F.rename) commitRename(t);
  if (t.dataset?.r && t.isContentEditable) { const p = $('table[data-csv]', $('#pv'))?.dataset.csv; if (!p) return; const sep = P.ext(p) === 'tsv' ? '\t' : ',', r = parseCSV(textOf(tab(p)), sep), v = t.textContent.trim(), row = r[+t.dataset.r], c = +t.dataset.c; if (row && (row[c] ?? '') !== v) { while (row.length <= c) row.push(''); row[c] = v; editText(p, toCSV(r, sep)); const nx = e.relatedTarget?.dataset; drawPreview(); if (nx?.r) $(`#pv td[data-r="${nx.r}"][data-c="${nx.c}"]`)?.focus(); } }
  if (t.dataset?.jp && E.path) { const o = JSON.parse(textOf(tab())), path = JSON.parse(t.dataset.jp), k = path.pop(), h = path.reduce((a, b) => a[b], o), s = t.textContent, was = h[k]; let v = s; if (typeof was !== 'string') try { v = JSON.parse(s); } catch { } if (v !== was) { h[k] = v; editText(E.path, JSON.stringify(o, null, 2) + '\n'); drawPreview(); } }
});
document.addEventListener('submit', e => {
  e.preventDefault(); const f = e.target, k = f.dataset.form;
  if (k === 'pair') { const n = $('#cname').value.trim(); if (!n) return toast('Give this computer a name'); if (S.computers.some(c => c.name.toLowerCase() === n.toLowerCase())) return toast(`${n} is already on the list`); $('#cname').value = ''; face(`Let ${n} connect`, () => { const L = 'ABCDEFGHJKMNPQRSTVWXYZ23456789', g = () => Array.from({ length: 4 }, () => L[Math.random() * L.length | 0]).join(''); S.pair = { name: n, code: [g(), g(), g()].join('-') }; S.computers.push({ id: uid(), name: n, client: 'Claude Code', mode: 'edits', seen: Date.now() }); S.bridge = true; persist(); drawBridge(); badges(); }); }
  if (k === 'glob') { const i = $('input', f), v = i.value.trim(), b = e.submitter?.value || 'allow', n = f.dataset.n; if (!v) return; i.value = ''; const g = () => setRule(n, p => { if (!p[b].includes(v)) p[b].push(v); }); b === 'allow' ? face(`Loosen the rules for ${n}`, g) : g(); }
  if (k === 'place') { const n = $('#pname').value.trim(), w = badName(n); if (w) return toast(w); if (node(n) || S.places.some(p => p.name === n)) return toast(`${n} is already there`); face(`Let agents use ${n}`, () => { tx('Add ' + n, () => put(n, { t: 'd', m: Date.now(), k: Date.now() })); S.places.push({ name: n, icon: 'folder', about: 'Picked folder', perm: 'read', ask: true, del: false, allow: ['**'], deny: ['**/.env*', '**/*.pem', '**/*.key'] }); persist(); closePanel(); go(n); }); }
});
document.addEventListener('keydown', e => {
  const mod = e.metaKey || e.ctrlKey, k = e.key.toLowerCase(), inText = e.target.matches('input, textarea, select, [contenteditable]') || e.target.closest?.('.CodeMirror');
  if (e.target.id === 'rename') { if (e.key === 'Enter') { e.preventDefault(); commitRename(e.target); } if (e.key === 'Escape') { commitRename(e.target, true); } return; }
  if (e.target.id === 'f-q' || e.target.id === 'f-r') { if (e.key === 'Enter') { e.preventDefault(); e.target.id === 'f-r' ? ACT.frep() : findStep(e.shiftKey ? -1 : 1); } if (e.key === 'Escape') ACT.fclose(); }
  if (e.target.matches('td[contenteditable], [data-jp]') && e.key === 'Enter') { e.preventDefault(); e.target.blur(); return; }
  if (e.key === 'Escape') { if (!$('#pal').hidden) return closePal(); if (!$('#menu').hidden) return closeMenu(); if (app.classList.contains('drawer')) return closeSide(); if (PANEL.kind) return closePanel(); if (!inText && pane().sel.size) { pane().sel.clear(); drawFiles(); } return; }
  if (!$('#menu').hidden && /^Arrow(Up|Down)$/.test(e.key)) { e.preventDefault(); const b = $$('#menu button'), i = b.indexOf(document.activeElement); b[(i + (e.key === 'ArrowDown' ? 1 : -1) + b.length) % b.length].focus(); return; }
  if (mod && (k === 'k' || (k === 'p' && !e.shiftKey))) { e.preventDefault(); return palette(); } if (mod && e.shiftKey && k === 'p') { e.preventDefault(); return palette('>'); } if (mod && e.shiftKey && k === 'f') { e.preventDefault(); showTab('files'); return searchPanel(); }
  if (mod && k === 's') { e.preventDefault(); return ACT.save(); } if (inText || S.ui.tab !== 'files') return; if (mod && k === 'z') { e.preventDefault(); return e.shiftKey ? ACT.redo() : ACT.undo(); }
  if (E.path) { if (mod && k === 'f') { e.preventDefault(); ACT.find(); } return; }
  const x = pane(), l = items(x), cur = F.anchor && l.includes(F.anchor) ? l.indexOf(F.anchor) : -1, one = x.sel.size === 1 && [...x.sel][0];
  if (/^Arrow/.test(e.key) && !mod) { if (e.target.closest('button')) return; e.preventDefault(); const g = S.ui.view === 'grid' ? Math.max(1, Math.round($('.pane.on .grid')?.clientWidth / ($('.pane.on .cell')?.offsetWidth + 10 || 150))) : 1, d = { ArrowDown: g, ArrowUp: -g, ArrowRight: S.ui.view === 'grid' ? 1 : 0, ArrowLeft: S.ui.view === 'grid' ? -1 : 0 }[e.key]; const n = l[Math.max(0, Math.min(l.length - 1, cur < 0 ? 0 : cur + d))]; if (!n) return; if (e.shiftKey) { x.sel.add(n); F.anchor = n; } else selectRow(n); drawFiles(); if (PANEL.kind === 'look') lookPanel(n); $(`.pane.on [data-p="${CSS.escape(n)}"]`)?.scrollIntoView({ block: 'nearest' }); $('.pane.on .list')?.focus({ preventScroll: true }); return; }
  if (e.target.closest('button') && (e.key === 'Enter' || e.key === ' ')) return;
  if (e.key === 'Enter' && one) { e.preventDefault(); openPath(one); } else if (e.key === ' ' && one) { e.preventDefault(); PANEL.kind === 'look' ? closePanel() : isDir(one) ? infoPanel([one]) : lookPanel(one); } else if (e.key === 'F2' && one) { F.rename = one; drawFiles(); } else if ((e.key === 'Delete' || (e.key === 'Backspace' && mod)) && x.sel.size) { e.preventDefault(); ACT.del(); } else if (e.key === 'Backspace' || (mod && e.key === 'ArrowUp')) { e.preventDefault(); ACT.up(); }
  else if (mod && k === 'a') { e.preventDefault(); x.sel = new Set(l); drawFiles(); } else if (mod && k === 'c' && x.sel.size) clip([...x.sel]); else if (mod && k === 'x' && x.sel.size) clip([...x.sel], true); else if (mod && k === 'v') paste(); else if (mod && k === 'd' && x.sel.size) { e.preventDefault(); duplicate([...x.sel]); } else if (mod && k === 'l') { e.preventDefault(); pathEdit(); } else if (e.key === '?') keysPanel(); else if (e.key === '/' && !mod) { e.preventDefault(); $('.pane.on [data-filter]')?.focus(); }
});
// Swipe from the left edge: back, as in the app.
let sx = null; document.addEventListener('touchstart', e => { const a = app.getBoundingClientRect(); sx = e.touches[0].clientX - a.left < 26 ? e.touches[0].clientX : null; }, { passive: true });
document.addEventListener('touchend', e => { if (sx === null || e.changedTouches[0].clientX - sx < 70) return; if (PANEL.kind) return closePanel(); if (S.ui.tab === 'files') { if (E.path) ACT.browse(); else if (pane().back.length) ACT.back(); else app.classList.add('drawer'); } }, { passive: true });

subs.push(q => { if (q.has('files')) { for (const p of F.panes) { if (!isSmart(p.dir) && !isDir(p.dir)) { p.dir = ''; } p.sel = new Set([...p.sel].filter(node)); } reload(); } if (S.ui.tab === 'files') { if (q.has('files') || q.has('rules')) drawFiles(); if (q.has('rules') && E.path) drawEditor(); } else DRAW[S.ui.tab]?.(); badges(); });
addEventListener('pagehide', () => { E.tabs.forEach(t => saveNow(t)); try { localStorage.setItem(KEY, JSON.stringify(S)); } catch { } });
let wasNarrow = null; new ResizeObserver(() => { const n = narrow(); app.classList.toggle('is-narrow', n); if (n !== wasNarrow) { wasNarrow = n; if (n && F.split) { F.split = false; F.panes = [pane()]; F.on = 0; } if (S) DRAW[S.ui.tab]?.(); } E.cm?.refresh(); }).observe(app);

function start(d) {
  load(); look.host = document.documentElement.getAttribute('data-theme'); look();
  const h = location.hash.slice(1); if (TABS.some(t => t[0] === h)) S.ui.tab = h; if (d?.open && node(d.open)) { openFile(d.open); } showTab(S.ui.tab); DRAW[S.ui.tab]();
  if (S.ui.tab === 'files' && !E.path && !pane().dir) { if (narrow()) drawFiles(); else go('Inkwell/Drafts'); }
}
addEventListener('hashchange', () => { const h = location.hash.slice(1); if (TABS.some(t => t[0] === h) && h !== S.ui.tab) { showTab(h); DRAW[h](); } });
window.claude?.hot?.snapshot(() => ({ open: E.path }));
window.claude?.hot?.ready ? window.claude.hot.ready(start) : start(window.claude?.hot?.data ?? {});
