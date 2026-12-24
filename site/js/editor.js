// The editor, and a viewer for every kind of file.
const E = { tabs: [], path: null, cm: null, find: false, reload };
const tab = p => E.tabs.find(t => t.p === (p ?? E.path));
const LANG = { md: 'markdown', js: 'javascript', ts: 'javascript', json: { name: 'javascript', json: true }, html: 'htmlmixed', css: 'css', sh: 'shell', py: 'python', swift: 'swift', yml: 'yaml', svg: 'xml', plist: 'xml' };
function modesFor(p) {
  const n = node(p), e = P.ext(p);
  if (n.db) return [['table', 'Tables', 'table']];
  if (n.zip) return [['list', 'Contents', 'package']];
  if (n.img || n.bin) return [['view', 'View', 'eye']];
  const edit = ['edit', 'Edit', 'pencil-simple'], agent = ['agent', 'What agents see', 'robot'], hist = ['history', 'Versions', 'clock-counter-clockwise'];
  if (e === 'md' || e === 'html') return [edit, ['split', 'Both', 'square-split-horizontal'], ['view', 'Read', 'book-open'], agent, hist];
  if (e === 'svg') return [['view', 'View', 'eye'], ['split', 'Both', 'square-split-horizontal'], edit, hist];
  if (e === 'csv' || e === 'tsv') return [['table', 'Table', 'table'], edit, agent, hist];
  if (e === 'json' || e === 'plist') return [['tree', 'Tree', 'tree-structure'], edit, agent, hist];
  return [edit, agent, hist];
}
function openFile(p, mode, line) {
  if (!node(p)) return toast(`${P.name(p)} is no longer there`);
  if (isDir(p)) return go(p);
  if (inTrash(p)) return toast('Put it back first');
  hop(p);
  let t = tab(p);
  if (!t) { t = { p, ver: null }; E.tabs.push(t); if (E.tabs.length > 12) closeTab(E.tabs[0].p, true); }
  const all = modesFor(p).map(m => m[0]);
  t.mode = mode && all.includes(mode) ? mode : line ? 'edit' : t.mode && all.includes(t.mode) ? t.mode : all[0] === 'edit' && all.includes('split') && !narrow() ? 'split' : all[0];
  E.path = p;
  S.recent = [p, ...S.recent.filter(x => x !== p)].slice(0, 15); persist();
  S.nodes[p].o = Date.now();
  closePanel(); if (S.ui.tab !== 'files') showTab('files'); if (narrow()) closeSide(); drawFiles(); drawEditor();
  if (line) goLine(line);
}
function closeTab(p, quiet) {
  const i = E.tabs.findIndex(t => P.under(t.p, p)); if (i < 0) return;
  saveNow(E.tabs[i]); const was = E.tabs[i].p; E.tabs.splice(i, 1);
  if (E.path === was) E.path = quiet ? null : (E.tabs[i] || E.tabs[i - 1])?.p ?? null;
  if (E.tabs.some(t => P.under(t.p, p)) && p !== was) return closeTab(p, quiet);
  if (!quiet) { drawFiles(); E.path && drawEditor(); }
}
function drawStrip() {
  const el = $('#strip'); el.hidden = !E.tabs.length;
  el.innerHTML = `<button class="stab ${E.path ? '' : 'on'}" data-act="browse">${ico('folders')}<span>${esc(dirTitle(pane().dir))}</span></button>` + E.tabs.map(t => `<div class="stab ${t.p === E.path ? 'on' : ''}"><button data-act="open" data-p="${esc(t.p)}" title="${esc(t.p)}">${ico(kind(t.p)[1])}<span>${esc(P.name(t.p))}</span>${t.dirty ? '<b class="dirty" title="Not saved yet"></b>' : ''}</button><button class="tx" data-act="closetab" data-p="${esc(t.p)}" aria-label="Close ${esc(P.name(t.p))}">${ico('x')}</button></div>`).join('');
  const on = $('.stab.on', el); if (on) el.scrollLeft = Math.max(0, on.offsetLeft - 60);
}
function drawEditor() {
  const t = tab(); if (!t) return;
  const n = node(t.p); if (!n) return closeTab(t.p);
  const modes = modesFor(t.p), text = isText(t.p), a = access(t.p);
  $('#ehead').innerHTML = `${cameFrom() ? `<button class="backto" data-act="edback" aria-label="Back to ${TAB[E.from.tab][0]}">${ico('caret-left')}${TAB[E.from.tab][0]}</button>` : `<button class="ib" data-act="edback" aria-label="Back to the folder">${ico('caret-left')}</button>`}<div class="etitle"><b>${esc(P.name(t.p))}</b><button class="link" data-act="reveal" data-p="${esc(t.p)}">${esc(P.dir(t.p))}</button></div>
    ${modes.length > 1 ? `<span class="seg" role="group" aria-label="How to show it">${modes.map(([k, l, i]) => `<button data-act="mode" data-m="${k}" aria-pressed="${t.mode === k}" title="${l}" aria-label="${l}">${ico(i)}<span>${l}</span></button>`).join('')}</span>` : ''}
    ${text ? `<button class="ib" data-act="find" title="Find and replace" aria-label="Find and replace" aria-pressed="${E.find}">${ico('magnifying-glass')}</button>` : ''}<button class="ib" data-act="askabout" data-p="${esc(t.p)}" title="Ask an agent" aria-label="Ask an agent">${ico('sparkle')}</button><button class="ib" data-act="edmenu" aria-label="More">${ico('dots-three-circle')}</button>`;
  const ed = t.mode === 'edit' || t.mode === 'split', pv = !ed || t.mode === 'split';
  $('#ebody').className = 'm-' + t.mode; $('#cmhost').hidden = !ed; $('#pv').hidden = !pv;
  if (ed) mount(t); if (pv) drawPreview();
  $('#findbar').hidden = !(E.find && ed); $('#keys').hidden = !(ed && touch());
  $('#estat').innerHTML = `<span id="st-pos"></span><span id="st-words"></span><i class="sp"></i><button class="link ${a.ok ? '' : 'bad'}" data-act="rules" data-p="${esc(t.p)}" title="${esc(a.text)}">${ico(a.ok ? 'robot' : 'shield-slash')} ${a.ok ? (a.write ? 'Agents can edit' : 'Agents can read') : 'Agents blocked'}</button><span id="st-sec"></span><span id="st-save"></span>`;
  stats();
}
function mount(t) {
  if (!window.CodeMirror) {
    // Without the library a plain text box still edits.
    let x = $('#plain'); if (!x) { $('#cmhost').innerHTML = '<textarea id="plain" spellcheck="false" aria-label="File text"></textarea>'; x = $('#plain'); x.oninput = () => { const c = tab(); c.val = x.value; touched(c); }; }
    x.value = t.val ?? node(t.p).c; return;
  }
  if (!E.cm) {
    E.cm = CodeMirror($('#cmhost'), { theme: 'fb', lineNumbers: true, keyMap: 'sublime', matchBrackets: true, autoCloseBrackets: true, styleActiveLine: true, foldGutter: true, gutters: ['CodeMirror-linenumbers', 'CodeMirror-foldgutter'], highlightSelectionMatches: { minChars: 3, delay: 200 }, indentUnit: 2, tabSize: 2, inputStyle: 'contenteditable', spellcheck: false, viewportMargin: 30,
      extraKeys: { 'Cmd-/': 'toggleComment', 'Ctrl-/': 'toggleComment', 'Cmd-F': () => ACT.find(), 'Ctrl-F': () => ACT.find(), 'Cmd-S': () => ACT.save(), 'Ctrl-S': () => ACT.save(), 'Cmd-L': false, 'Ctrl-L': false, 'Cmd-K': false, 'Ctrl-K': false, Tab: c => c.somethingSelected() ? c.indentSelection('add') : c.replaceSelection('  ', 'end'), Enter: 'newlineAndIndentContinueMarkdownList' in CodeMirror.commands ? 'newlineAndIndentContinueMarkdownList' : 'newlineAndIndent' } });
    E.cm.on('cursorActivity', stats);
  }
  if (!t.doc) {
    t.doc = CodeMirror.Doc(node(t.p).c, LANG[P.ext(t.p)] || null);
    t.doc.on('change', (d, c) => { if (c.origin !== 'setValue') touched(t); });
  }
  if (E.cm.getDoc() !== t.doc) E.cm.swapDoc(t.doc);
  E.cm.setOption('lineWrapping', S.ui.wrap); $('#cmhost').style.setProperty('--fs', S.ui.font + 'px');
  requestAnimationFrame(() => { E.cm.refresh(); secrets(t); });
}
const textOf = t => t.doc ? t.doc.getValue() : t.val ?? node(t.p).c;
function touched(t) {
  if (!t.dirty) { t.dirty = true; drawStrip(); }
  clearTimeout(t.timer); if (S.ui.autosave) t.timer = setTimeout(() => saveNow(t), 700);
  if (t.mode === 'split') { clearTimeout(E.pt); E.pt = setTimeout(drawPreview, 160); }
  stats();
}
function saveNow(t = tab()) {
  if (!t?.dirty) return false;
  clearTimeout(t.timer); t.dirty = false;
  const c = textOf(t), last = undoStack.at(-1);
  if (!node(t.p) || node(t.p).c === c) { drawStrip(); return false; }
  // A minute of typing is one step to undo.
  if (last?.edit === t.p && Date.now() - last.from < 60e3) { S.nodes[t.p] = { ...node(t.p), c, m: Date.now(), by: 'You' }; last.after[t.p] = S.nodes[t.p]; touchFiles(); persist(); drawStrip(); }
  else { const x = tx('Edit ' + P.name(t.p), () => write(t.p, c)); x.edit = t.p; x.from = Date.now(); }
  t.saved = Date.now(); secrets(t); stats();
  return true;
}
/** Files change under the editor too: an agent, an undo, a rename. */
function reload() {
  for (const t of [...E.tabs]) {
    if (!node(t.p)) { t.dirty = false; closeTab(t.p); continue; }
    if (t.dirty) continue;
    if (t.doc && t.doc.getValue() !== node(t.p).c) { const s = t.doc.getScrollInfo?.(), c = t.doc.getCursor(); t.doc.setValue(node(t.p).c); t.doc.setCursor(c); }
    t.val = undefined;
  }
  if (E.path && !$('#edit').contains(document.activeElement)) drawEditor(); else if (E.path) { drawPreview(); stats(); }
}
function secrets(t) {
  if (!t.doc) return;
  t.marks?.forEach(m => m.clear());
  t.marks = mask(t.doc.getValue()).hits.map(h => t.doc.markText(t.doc.posFromIndex(h.at), t.doc.posFromIndex(h.at + h.v.length), { className: 'sec', attributes: { title: `Agents see ${h.label}` } }));
}
function stats() {
  const t = tab(); if (!t || !$('#st-pos') || !isText(t.p)) return;
  const v = textOf(t), w = (v.match(/\S+/g) || []).length, s = mask(v).hits.length;
  if (t.doc && E.cm && (t.mode === 'edit' || t.mode === 'split')) { const c = t.doc.getCursor(), sel = t.doc.getSelection(), n = t.doc.listSelections().length; $('#st-pos').textContent = n > 1 ? `${n} cursors` : sel ? `${sel.length} selected` : `Line ${c.line + 1}, ${c.ch + 1}`; } else $('#st-pos').textContent = '';
  $('#st-words').textContent = `${w.toLocaleString()} words${P.ext(t.p) === 'md' ? `, ${Math.max(1, Math.round(w / 230))} min read` : ''}`;
  $('#st-sec').innerHTML = s ? `${ico('eye-slash')} ${s} hidden` : '';
  $('#st-save').textContent = t.dirty ? (S.ui.autosave ? 'Saving' : 'Not saved') : 'Saved';
}
function goLine(n) { const t = tab(); if (!t?.doc) return; requestAnimationFrame(() => { E.cm.setCursor({ line: n - 1, ch: 0 }); E.cm.scrollIntoView(null, 120); const h = E.cm.addLineClass(n - 1, 'background', 'flash'); setTimeout(() => E.cm.removeLineClass(h, 'background', 'flash'), 1400); if (!touch()) E.cm.focus(); }); }

// ---------- Viewers
function viewerHTML(p, src) {
  const n = node(p), e = P.ext(p), c = src ?? n.c;
  if (n.db) return dbHTML(p); if (n.zip) return zipHTML(p);
  if (n.img) return `<div class="pic"><img alt="${esc(P.name(p))}" src="${esc(n.img)}"></div>`;
  if (n.bin) return binHTML(p);
  if (e === 'svg') return `<div class="pic"><img alt="${esc(P.name(p))}" src="data:image/svg+xml,${encodeURIComponent(c)}"></div>`;
  if (e === 'md') return `<article class="md" data-md="${esc(p)}">${markdown(c)}</article>`;
  if (e === 'html') return `<iframe class="web" sandbox="" title="Preview of ${esc(P.name(p))}"></iframe>`;
  if (e === 'csv' || e === 'tsv') return tableHTML(p, c);
  if (e === 'json' || e === 'plist') return treeHTML(p, c);
  return `<pre class="plain">${esc(c)}</pre>`;
}
function fillFrames(root, c) { $$('iframe.web', root).forEach(f => { f.srcdoc = c; }); }
function drawPreview() {
  const t = tab(), el = $('#pv'); if (!t || el.hidden) return;
  const top = el.scrollTop, src = isText(t.p) ? textOf(t) : '';
  if (t.mode === 'agent') el.innerHTML = agentHTML(t.p, src); else if (t.mode === 'history') el.innerHTML = historyHTML(t);
  else { el.innerHTML = viewerHTML(t.p, src); fillFrames(el, src); }
  el.scrollTop = top;
}
function agentHTML(p, src) {
  const a = access(p), m = mask(src), pl = placeOf(p);
  if (!a.ok) return `<div class="banner bad">${ico('shield-slash')}<div><b>Agents get an error, not the file</b><code>PATH_EXCLUDED: The rules for ${esc(pl?.name)} block ${esc(P.rel(p))}.</code></div><button class="btn sm" data-act="rules" data-p="${esc(p)}">Rules</button></div>`;
  const body = esc(m.text).replace(/⟨[a-z ]+ \d+⟩/g, x => `<mark class="lab">${x}</mark>`);
  return `<div class="banner">${ico('robot')}<div><b>${m.hits.length ? `${plural(m.hits.length, 'private value')} swapped for labels` : 'Nothing in this file is hidden'}</b><span>${m.hits.length ? 'Agents can move a label around, but never see what it stands for.' : 'Agents read it exactly as it is.'}</span></div></div><pre class="plain">${body}</pre>`;
}
function historyHTML(t) {
  const n = node(t.p), h = n.h || []; if (!h.length) return `<div class="empty">${ico('clock-counter-clockwise')}<b>No earlier versions yet</b><p>A copy is kept each time you or an agent changes this file.</p></div>`;
  const i = t.ver ?? h.length - 1, v = h[i] || h.at(-1), next = h[i + 1]?.c ?? n.c, d = diff(v.c, t.vs === 'now' ? textOf(t) : next), [a, b] = counts(d);
  return `<div class="hist"><div class="hl"><button class="ver on now" disabled>${ico('circle-half')}<span>Now</span><small>${when(n.m)}</small></button>${h.map((x, j) => `<button class="ver ${j === i ? 'on' : ''}" data-act="pickver" data-i="${j}">${ico(x.by === 'You' ? 'user' : 'robot')}<span>Before ${esc(x.by)} changed it</span><small>${when(x.at)}</small></button>`).reverse().join('')}</div>
    <div class="hd2"><div class="bar"><span class="seg txt"><button data-act="vs" data-v="next" aria-pressed="${t.vs !== 'now'}">That change</button><button data-act="vs" data-v="now" aria-pressed="${t.vs === 'now'}">Everything since</button></span><span class="plus">+${a}</span><span class="minus">−${b}</span><i class="sp"></i><button class="btn sm ink" data-act="takever" data-i="${i}">Go back to this version</button></div>${diffHTML(d)}</div></div>`;
}
function tableHTML(p, c) {
  const sep = P.ext(p) === 'tsv' ? '\t' : ',', rows = parseCSV(c, sep), head = rows[0] || [], body = rows.slice(1).map((r, i) => [i + 1, r]), t = tab(p) || {}, s = t.sort;
  const num = x => x !== '' && x != null && !isNaN(x), cols = head.map((_, i) => body.length && body.every(([, r]) => !r[i] || num(r[i])) && body.some(([, r]) => num(r[i])));
  if (s) body.sort(([, a], [, b]) => (cols[s.c] ? (+a[s.c] || 0) - (+b[s.c] || 0) : (a[s.c] || '').localeCompare(b[s.c] || '')) * (s.desc ? -1 : 1));
  const e = E.path === p && E.path ? 'contenteditable="plaintext-only"' : '';
  return `<div class="scroll tbl"><table data-csv="${esc(p)}"><thead><tr><th class="n"></th>${head.map((h, i) => `<th class="${cols[i] ? 'num' : ''}"><button data-act="csvsort" data-c="${i}">${esc(h) || 'Untitled'}${s?.c === i ? ico(s.desc ? 'caret-up' : 'caret-down') : ''}</button></th>`).join('')}</tr></thead>
    <tbody>${body.map(([n, r]) => `<tr><td class="n">${n}</td>${head.map((_, i) => `<td class="${cols[i] ? 'num' : ''}" ${e} data-r="${n}" data-c="${i}">${esc(r[i] ?? '')}</td>`).join('')}</tr>`).join('')}</tbody>
    ${cols.some(Boolean) ? `<tfoot><tr><td class="n">Σ</td>${head.map((_, i) => `<td class="num">${cols[i] ? +body.reduce((a, [, r]) => a + (+r[i] || 0), 0).toFixed(2) : ''}</td>`).join('')}</tr></tfoot>` : ''}</table></div>${e ? `<div class="stack row2"><button class="btn sm" data-act="csvrow">${ico('plus')} Row</button><button class="btn sm" data-act="csvcol">${ico('plus')} Column</button><span class="mut">Tap a cell to change it</span></div>` : ''}`;
}
function plistToObj(x) {
  const d = new DOMParser().parseFromString(x, 'text/xml'), r = d.querySelector('plist > *'); if (!r || d.querySelector('parsererror')) throw 0;
  const v = e => ({ dict: () => { const o = {}; const k = [...e.children]; for (let i = 0; i < k.length; i += 2) o[k[i].textContent] = v(k[i + 1]); return o; }, array: () => [...e.children].map(v), integer: () => +e.textContent, real: () => +e.textContent, true: () => true, false: () => false }[e.tagName] || (() => e.textContent))();
  return v(r);
}
function treeHTML(p, c) {
  let o; try { o = P.ext(p) === 'plist' ? plistToObj(c) : JSON.parse(c); } catch (e) { return `<div class="banner bad">${ico('warning')}<div><b>This is not valid ${P.ext(p) === 'plist' ? 'property list' : 'JSON'} yet</b><span>${esc(e.message || 'Something is missing or left open.')}</span></div></div><pre class="plain">${esc(c)}</pre>`; }
  const edit = P.ext(p) === 'json' && E.path === p;
  const walk = (v, k, path) => {
    const key = k === null ? '' : `<span class="jk">${esc(k)}</span>`;
    if (v && typeof v === 'object') { const l = Object.entries(v); return `<details open><summary>${key}<em>${Array.isArray(v) ? plural(l.length, 'item') : plural(l.length, 'field')}</em></summary><div>${l.map(([a, b]) => walk(b, a, [...path, a])).join('')}</div></details>`; }
    const ty = v === null ? 'null' : typeof v;
    return `<div class="jl">${key}<span class="jv ${ty}" ${edit ? `contenteditable="plaintext-only" data-jp="${esc(JSON.stringify(path))}"` : ''}>${esc(String(v))}</span></div>`;
  };
  return `<div class="tree">${walk(o, null, [])}</div>`;
}
function dbHTML(p) {
  const n = node(p), t = tab(p) || (E.tmp ||= {}), name = t.table && n.db[t.table] ? t.table : Object.keys(n.db)[0], T = n.db[name], q = (t.dq || '').toLowerCase(); let cols = T.cols, rows = T.rows.filter(r => !q || r.some(c => String(c).toLowerCase().includes(q)));
  const g = t.group && T.cols.includes(t.group) ? T.cols.indexOf(t.group) : -1;
  if (g >= 0) { const by = {}, sum = T.cols.indexOf('count'); rows.forEach(r => { const b = by[r[g]] ||= [r[g], 0, 0]; b[1]++; b[2] += sum >= 0 ? +r[sum] : 0; }); rows = Object.values(by).sort((a, b) => b[1] - a[1]); cols = [t.group, 'rows'].concat(sum >= 0 ? ['sum of count'] : []); }
  const s = t.dsort; if (s && s.c < cols.length) rows = rows.slice().sort((a, b) => (a[s.c] > b[s.c] ? 1 : a[s.c] < b[s.c] ? -1 : 0) * (s.desc ? -1 : 1));
  const max = g >= 0 ? Math.max(...rows.map(r => r[1])) : 0;
  return `<div class="bar db"><span class="seg txt">${Object.keys(n.db).map(k => `<button data-act="dbt" data-t="${esc(k)}" aria-pressed="${k === name}">${esc(k)}</button>`).join('')}</span><input class="in" id="db-q" data-db value="${esc(t.dq || '')}" placeholder="Find rows" aria-label="Find rows"><label class="mut">Group by <select class="in" id="db-g" data-dbg><option value="">nothing</option>${T.cols.map(c => `<option ${c === t.group ? 'selected' : ''}>${esc(c)}</option>`).join('')}</select></label></div>
    <div class="scroll tbl"><table><thead><tr>${cols.map((c, i) => `<th class="${typeof rows[0]?.[i] === 'number' ? 'num' : ''}"><button data-act="dbsort" data-c="${i}">${esc(c)}${s?.c === i ? ico(s.desc ? 'caret-up' : 'caret-down') : ''}</button></th>`).join('')}</tr></thead><tbody>${rows.slice(0, 200).map(r => `<tr>${r.map((c, i) => `<td class="${typeof c === 'number' ? 'num' : ''}">${max && i === 1 ? `<i class="barv" style="width:${c / max * 60}px"></i>` : ''}${esc(c)}</td>`).join('')}</tr>`).join('')}</tbody></table></div><p class="mut pad">${plural(rows.length, 'row')}${q ? ' match' : ''}. Databases are only read, never changed, while their app may be using them.</p>`;
}
const zipHTML = p => `<div class="bar"><b>${plural(node(p).zip.length, 'file')} inside</b><i class="sp"></i><button class="btn sm ink" data-act="unzip" data-p="${esc(p)}">Unpack all</button></div><div class="pick">${node(p).zip.map(z => `<div class="opt">${ico(KINDS[P.ext(z[0])]?.[1] || 'file')}<span>${esc(z[0])}</span><em>${fmtSize(z[2] ?? enc.encode(z[1] || '').length)}</em><button class="link" data-act="unzip" data-p="${esc(p)}" data-only="${esc(z[0])}">Take out</button></div>`).join('')}</div>`;
function binHTML(p) {
  const n = node(p); let b = n.head; if (!b) { let s = 7; for (const c of p) s = (s * 31 + c.charCodeAt(0)) >>> 0; b = [0x49, 0x49, 0x2a, 0, 8, 0, 0, 0]; while (b.length < 256) { s = (s * 1664525 + 1013904223) >>> 0; b.push(s >>> 24); } }
  let out = ''; for (let i = 0; i < b.length; i += 16) { const r = b.slice(i, i + 16); out += `${i.toString(16).padStart(6, '0')}  ${r.map(x => x.toString(16).padStart(2, '0')).join(' ').padEnd(47)}  ${r.map(x => x > 31 && x < 127 ? String.fromCharCode(x) : '.').join('')}\n`; }
  return `<div class="banner">${ico('binary')}<div><b>Not text, ${fmtSize(size(p))}</b><span>${P.ext(p) === 'dng' ? 'A raw photo. The app shows it with Quick Look; this model shows its first bytes.' : 'These are its first bytes.'}</span></div></div><pre class="plain hex">${esc(out)}</pre>`;
}
function editText(p, c) { const t = tab(p); if (t?.doc) t.doc.setValue(c); tx('Edit ' + P.name(p), () => write(p, c)); }

// ---------- Find and replace
function findRe() { const b = $('#findbar'); return makeRe($('#f-q').value, { cs: $('[data-f=cs]', b).ariaPressed === 'true', word: $('[data-f=word]', b).ariaPressed === 'true', re: $('[data-f=re]', b).ariaPressed === 'true' }); }
function findAll() { const re = findRe(), v = textOf(tab()); return re ? [...v.matchAll(re)].filter(m => m[0]).map(m => [m.index, m[0].length, m]) : []; }
function findStep(by, stay) {
  const t = tab(), l = findAll(), d = t.doc; if (!d) return;
  E.fm?.forEach(m => m.clear()); E.fm = l.slice(0, 800).map(([i, n]) => d.markText(d.posFromIndex(i), d.posFromIndex(i + n), { className: 'found' }));
  if (!l.length) { $('#f-n').textContent = $('#f-q').value ? 'None' : ''; return; }
  const at = d.indexFromPos(d.getCursor('from')); let k = stay ? l.findIndex(m => m[0] >= at) : by > 0 ? l.findIndex(m => m[0] > at) : l.findLastIndex(m => m[0] < at);
  if (k < 0) k = by < 0 ? l.length - 1 : 0;
  d.setSelection(d.posFromIndex(l[k][0]), d.posFromIndex(l[k][0] + l[k][1])); E.cm.scrollIntoView(null, 90); $('#f-n').textContent = `${k + 1} of ${l.length}`;
}
function outline(p, c) {
  const e = P.ext(p), out = []; let code = false;
  c.split('\n').forEach((l, i) => { let m; if (l.startsWith('```')) code = !code; if (e === 'md' && !code && (m = l.match(/^(#{1,6})\s+(.*)/))) out.push([m[1].length - 1, m[2], i + 1]); else if (e !== 'md' && (m = l.match(/^\s*(?:export\s+)?(?:async\s+)?(?:function|class|def|func|struct|enum)\s+([\w$]+)/) || l.match(/^\s*(?:export\s+)?const\s+([\w$]+)\s*=/))) out.push([l.match(/^\s*/)[0].length / 2, m[1], i + 1]); else if (/\bTODO\b/.test(l)) out.push([1, l.trim().replace(/^[/#*\s]*/, ''), i + 1]); });
  return out;
}
function outlinePanel() { const t = tab(), l = outline(t.p, textOf(t)); panel('outline', 'Outline', l.length ? `<div class="pick">${l.map(([d, s, n]) => `<button class="opt" data-line="${n}" style="--d:${d}"><span>${esc(s)}</span><em>${n}</em></button>`).join('')}</div>` : '<p class="mut">No headings or functions in this file.</p>'); $('#panel').onclick = e => { const b = e.target.closest('[data-line]'); if (b) { if (t.mode !== 'split') t.mode = 'edit'; drawEditor(); goLine(+b.dataset.line); if (narrow()) closePanel(); } }; }
function transform(label, fn) {
  const t = tab(); if (t.mode !== 'split') { t.mode = 'edit'; drawEditor(); } const d = t.doc; if (!d) return;
  const sel = d.getSelection(), v = sel || d.getValue(); let r; try { r = fn(v); } catch (e) { return toast(`Could not do that: ${e.message}`); }
  if (r === v) return toast('Nothing to change'); if (sel) d.replaceSelection(r, 'around'); else { const c = d.getCursor(); d.replaceRange(r, { line: 0, ch: 0 }, { line: d.lastLine(), ch: d.getLine(d.lastLine()).length }); d.setCursor(c); } toast(label);
}

Object.assign(ACT, {
  browse: () => { E.path = null; drawFiles(); }, edback: () => cameFrom() ? hopBack() : ACT.browse(), closetab: el => closeTab(el.dataset.p), reveal: el => reveal(el.dataset.p), mode: el => { const t = tab(); saveNow(t); t.mode = el.dataset.m; drawEditor(); },
  save: () => { const t = tab(); if (t) { saveNow(t); toast('Saved'); } },
  find: () => { E.find = !E.find || !$('#f-q').value; const t = tab(); if (E.find && t.mode !== 'edit' && t.mode !== 'split') t.mode = 'edit'; drawEditor(); if (E.find) { const s = t.doc?.getSelection(); if (s && !s.includes('\n')) $('#f-q').value = s; $('#f-q').focus(); $('#f-q').select(); findStep(1, true); } else { E.fm?.forEach(m => m.clear()); } },
  fnext: () => findStep(1), fprev: () => findStep(-1), fopt: el => { el.ariaPressed = el.ariaPressed !== 'true'; findStep(1, true); }, fclose: () => { E.find = false; E.fm?.forEach(m => m.clear()); drawEditor(); },
  frep: () => { const d = tab().doc, l = findAll(), at = d.indexFromPos(d.getCursor('from')), h = l.find(m => m[0] === at); if (h) d.replaceSelection($('#f-r').value, 'end'); findStep(1, true); },
  frepall: () => { const l = findAll(), d = tab().doc, r = $('#f-r').value; if (!l.length) return; d.cm.operation(() => l.reverse().forEach(([i, n]) => d.replaceRange(r, d.posFromIndex(i), d.posFromIndex(i + n)))); findStep(1, true); toast(`Replaced ${l.length}`); },
  pickver: el => { tab().ver = +el.dataset.i; drawPreview(); }, vs: el => { tab().vs = el.dataset.v; drawPreview(); }, history: el => { openFile(el.dataset.p, 'history'); const t = tab(); if (t) { t.ver = +el.dataset.i; drawPreview(); } if (narrow()) closePanel(); },
  takever: el => { const t = tab(), v = node(t.p).h[+el.dataset.i]; tx('Go back to an earlier ' + P.name(t.p), () => write(t.p, v.c)); t.ver = null; drawEditor(); say('Back to that version. The one before is kept too'); },
  csvsort: el => { const t = tab(); if (!t) return; const c = +el.dataset.c; t.sort = t.sort?.c === c ? (t.sort.desc ? null : { c, desc: true }) : { c }; drawPreview(); },
  csvrow: () => { const p = E.path, sep = P.ext(p) === 'tsv' ? '\t' : ',', r = parseCSV(textOf(tab()), sep); r.push(r[0].map(() => '')); editText(p, toCSV(r, sep)); drawPreview(); $$('#pv tbody tr:last-child td')[1]?.focus(); }, csvcol: () => { const p = E.path, sep = P.ext(p) === 'tsv' ? '\t' : ',', r = parseCSV(textOf(tab()), sep); r.forEach((x, i) => x.push(i ? '' : 'New')); editText(p, toCSV(r, sep)); drawPreview(); },
  dbt: el => { const t = tab() || E.tmp; Object.assign(t, { table: el.dataset.t, group: '', dsort: null }); redrawDb(); }, dbsort: el => { const t = tab() || E.tmp, c = +el.dataset.c; t.dsort = { c, desc: t.dsort?.c === c && !t.dsort.desc }; redrawDb(); }, unzip: el => { closePanel(); unzip(el.dataset.p, el.dataset.only); },
  edmenu: el => {
    const t = tab(), p = t.p, txt = isText(p), ed = t.mode === 'edit' || t.mode === 'split', e = P.ext(p), O = (k, l) => ({ t: l, on: S.ui[k], f: () => { S.ui[k] = !S.ui[k]; persist(); drawEditor(); } });
    menu(el, [txt && { t: 'Outline', i: 'list-dashes', f: outlinePanel }, txt && { t: 'Go to line', i: 'hash', k: '⌃G', f: () => palette(':') }, txt && e === 'json' && { t: 'Tidy up the JSON', i: 'magic-wand', f: () => transform('Tidied', v => JSON.stringify(JSON.parse(v), null, 2) + '\n') }, txt && { t: 'Change the text', i: 'text-aa', f: () => menu(el, [{ h: 'The selection, or the whole file' }, { t: 'Sort lines', f: () => transform('Sorted', v => { const nl = v.endsWith('\n'); return v.replace(/\n$/, '').split('\n').sort((a, b) => a.localeCompare(b, undefined, { numeric: true })).join('\n') + (nl ? '\n' : ''); }) }, { t: 'Remove repeated lines', f: () => transform('Removed repeats', v => [...new Set(v.split('\n'))].join('\n')) }, { t: 'Trim spaces at line ends', f: () => transform('Trimmed', v => v.replace(/[ \t]+$/gm, '')) }, { t: 'CAPITALS', f: () => transform('Changed', v => v.toUpperCase()) }, { t: 'small letters', f: () => transform('Changed', v => v.toLowerCase()) }, { t: 'Put the date in', f: () => tab().doc?.replaceSelection(new Date().toLocaleDateString('sv')) }]) }, '-',
      txt && O('wrap', 'Wrap long lines'), txt && O('autosave', 'Save as I type'), txt && { t: 'Larger text', i: 'plus', f: () => { S.ui.font = Math.min(24, S.ui.font + 1); drawEditor(); persist(); } }, txt && { t: 'Smaller text', i: 'minus', f: () => { S.ui.font = Math.max(10, S.ui.font - 1); drawEditor(); persist(); } }, '-',
      { t: 'Details', i: 'info', f: () => infoPanel([p]) }, txt && { t: 'Copy all of it', i: 'copy', f: () => copyText(textOf(t)) }, { t: 'Show in its folder', i: 'folder-open', f: () => reveal(p) }, placeOf(p) && { t: 'What agents did to it', i: 'list-checks', f: () => reviewPath(p) }, { t: 'Duplicate', i: 'copy-simple', f: () => { duplicate([p]); openFile([...pane().sel][0]); } }, { t: 'Delete', i: 'trash', bad: 1, f: () => { closeTab(p, true); trash([p]); drawFiles(); say(`Moved ${P.name(p)} to the trash`); } }]);
  },
  key: el => { const d = tab()?.doc; if (!d) return; const k = el.dataset.k; if (k === 'undo') d.undo(); else if (k === 'redo') d.redo(); else if (k === 'left' || k === 'right') d.cm.execCommand(k === 'left' ? 'goCharLeft' : 'goCharRight'); else if (k === 'line') d.cm.execCommand('duplicateLine'); else if (k === 'tab') d.cm.execCommand('indentMore'); else if (k.includes('|')) { const [a, b] = k.split('|'), s = d.getSelection(); d.replaceSelection(a + s + b); if (!s) { const c = d.getCursor(); d.setCursor({ line: c.line, ch: c.ch - b.length }); } } else d.replaceSelection(k); d.cm.focus(); }
});
function redrawDb() { if (PANEL.kind === 'look' && !E.path) $('.quick').innerHTML = viewerHTML(PANEL.arg); else drawPreview(); }
