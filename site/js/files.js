// The file manager.
const F = { panes: [newPane('')], on: 0, split: false, clip: null, anchor: null, rename: null, drag: null, open: new Set(['Inkwell', 'Daybook']) };
function newPane(dir) { return { dir, back: [], fwd: [], sel: new Set(), q: '', kind: '', sort: 'name', desc: false, group: '' }; }
const pane = () => F.panes[F.on];
const SMART = {
  '@recent': ['Recent', 'clock-counter-clockwise', () => S.recent.filter(p => node(p) && !inTrash(p))],
  '@starred': ['Starred', 'star', () => Object.keys(S.nodes).filter(p => S.nodes[p].star && !inTrash(p))],
  '@agents': ['Changed by agents', 'robot', () => [...new Set(S.changes.filter(c => !c.undone).flatMap(c => c.paths).reverse())].filter(p => node(p) && !inTrash(p))],
  '@private': ['Private values', 'eye-slash', () => live().filter(p => secretsIn(p).length)],
  '@large': ['Largest files', 'chart-pie-slice', () => live().sort((a, b) => size(b) - size(a)).slice(0, 20)],
  '@dups': ['Duplicates', 'copy-simple', () => { const by = {}; live().forEach(p => { if (isText(p) && node(p).c.length > 20) (by[node(p).c] ||= []).push(p); }); return Object.values(by).filter(g => g.length > 1).flat(); }],
  '@trash': ['Trash', 'trash', () => kids(TRASH).flatMap(kids)]
};
const isSmart = d => d.startsWith('@');
const dirTitle = d => d.startsWith('@tag:') ? TAGS[d.slice(5)] : isSmart(d) ? SMART[d][0] : d ? P.name(d) : 'All places';

function items(p = pane()) {
  let l;
  if (p.dir.startsWith('@tag:')) l = Object.keys(S.nodes).filter(q => !inTrash(q) && S.nodes[q].tags?.includes(p.dir.slice(5)));
  else if (isSmart(p.dir)) l = SMART[p.dir][2](); else l = kids(p.dir).filter(q => q !== TRASH);
  if (!S.ui.hidden && !isSmart(p.dir)) l = l.filter(q => !P.name(q).startsWith('.'));
  if (S.ui.agentEyes) l = l.filter(q => access(q).ok);
  if (p.kind) l = l.filter(q => kind(q)[0] === p.kind);
  if (p.q) l = l.filter(q => fuzzy(p.q, P.name(q)));
  if (isSmart(p.dir) && p.sort === 'name') return l;
  const by = { name: q => P.name(q).toLowerCase(), size: q => -size(q), date: q => -S.nodes[q].m, kind: q => kind(q)[0] + P.name(q).toLowerCase() }[p.sort];
  const key = new Map(l.map(q => [q, by(q)]));
  l.sort((a, b) => isDir(b) - isDir(a) || (key.get(a) < key.get(b) ? -1 : key.get(a) > key.get(b) ? 1 : 0) * (p.desc ? -1 : 1) || a.localeCompare(b, undefined, { numeric: true }));
  if (p.sort === 'name') l.sort((a, b) => isDir(b) - isDir(a) || P.name(a).localeCompare(P.name(b), undefined, { numeric: true }) * (p.desc ? -1 : 1));
  return l;
}
function groupOf(q, g) {
  if (g === 'kind') return kind(q)[0];
  if (g === 'date') { const h = (Date.now() - S.nodes[q].m) / 36e5; return h < 24 ? 'Today' : h < 168 ? 'This week' : h < 720 ? 'This month' : 'Earlier'; }
  if (g === 'tag') { const t = S.nodes[q].tags?.[0]; return t ? TAGS[t] : 'No tag'; }
  return '';
}

function go(dir, keep) {
  const p = pane();
  if (!isSmart(dir) && !isDir(dir)) dir = '';
  if (dir !== p.dir) { if (!keep) { p.back.push(p.dir); p.fwd = []; } p.dir = dir; p.sel.clear(); p.q = ''; p.kind = ''; }
  F.rename = null;
  E.path = null;
  showTab('files'); drawFiles(); closeSide();
}
function reveal(p) { const d = P.dir(p); go(d); pane().sel = new Set([p]); drawFiles(); requestAnimationFrame(() => $(`.pane.on [data-p="${CSS.escape(p)}"]`)?.scrollIntoView({ block: 'nearest' })); }
function openPath(p) { if (isDir(p)) go(p); else openFile(p); }

// ---------- Drawing
const tagDots = n => (n.tags || []).map(t => `<span class="dot t-${t}" title="${TAGS[t]}"></span>`).join('');
function badge(p) {
  const a = access(p);
  if (!placeOf(p)) return '';
  return a.ok ? '' : `<span class="lock" title="${esc(a.text)}">${ico('shield-slash')}</span>`;
}
function icon(p) {
  const [k, i] = kind(p), pl = !p.includes('/') && placeOf(p);
  return `<span class="fi k-${k.toLowerCase().replace(/ /g, '-')}"><i class="${isDir(p) && !pl ? 'ph-fill' : 'ph'} ph-${pl ? pl.icon : i}"></i></span>`;
}
function thumb(p) {
  const n = node(p);
  if (n.t === 'f' && P.ext(p) === 'svg' && isText(p)) return `<img alt="" src="data:image/svg+xml,${encodeURIComponent(n.c)}">`;
  if (n.img) return `<img alt="" src="${esc(n.img)}">`;
  if (isText(p) && n.c) { const a = access(p); return `<pre>${esc((a.ok ? mask(n.c).text : '').slice(0, 260)) || '&nbsp;'}</pre>`; }
  return icon(p);
}
function nameCell(p, x) {
  if (F.rename === p) return `<input class="rename" id="rename" value="${esc(P.name(p))}" aria-label="New name" spellcheck="false" autocapitalize="off">`;
  const m = x.q && fuzzy(x.q, P.name(p));
  return `<span class="nm">${m ? lit(P.name(p), m.at) : esc(P.name(p))}</span>`;
}
function row(p, x) {
  const n = node(p), sel = x.sel.has(p), cut = F.clip?.cut && F.clip.paths.includes(p);
  const meta = isDir(p) ? plural(kids(p).length, 'item') : fmtSize(size(p));
  const where = isSmart(x.dir) ? `<small>${esc(inTrash(p) ? 'from ' + (node(P.dir(p)).from || 'the top') : P.dir(p))}</small>` : `<small class="nar">${meta}, ${when(n.m)}</small>`;
  return `<div class="row ${sel ? 'sel' : ''} ${cut ? 'cut' : ''}" role="option" aria-selected="${sel}" tabindex="-1" draggable="true" data-p="${esc(p)}" ${isDir(p) ? `data-drop="${esc(p)}"` : ''}>
    <button class="ck" data-act="tick" data-p="${esc(p)}" aria-label="Select ${esc(P.name(p))}" aria-pressed="${sel}">${ico(sel ? 'check-square' : 'square')}</button>
    ${icon(p)}<div class="who">${nameCell(p, x)}${where}</div>
    <span class="marks">${tagDots(n)}${n.star ? ico('star', 'on') : ''}${badge(p)}</span>
    <span class="c-size">${meta}</span><span class="c-date">${when(n.m)}</span><span class="c-kind">${kind(p)[0]}</span>
    <button class="ib sm" data-act="rowmenu" data-p="${esc(p)}" aria-label="More for ${esc(P.name(p))}">${ico('dots-three')}</button></div>`;
}
const cell = (p, x) => `<div class="cell ${x.sel.has(p) ? 'sel' : ''} ${F.clip?.cut && F.clip.paths.includes(p) ? 'cut' : ''}" role="option" aria-selected="${x.sel.has(p)}" tabindex="-1" draggable="true" data-p="${esc(p)}" ${isDir(p) ? `data-drop="${esc(p)}"` : ''}>
    <button class="ck" data-act="tick" data-p="${esc(p)}" aria-label="Select ${esc(P.name(p))}">${ico(x.sel.has(p) ? 'check-square' : 'square')}</button>
    <div class="th">${isDir(p) ? icon(p) : thumb(p)}</div><div class="cap">${nameCell(p, x)}<small>${isDir(p) ? plural(kids(p).length, 'item') : fmtSize(size(p))} ${tagDots(node(p))}${node(p).star ? ico('star', 'on') : ''}${badge(p)}</small></div></div>`;

function crumbs(d) {
  if (isSmart(d)) return `<span class="crumb here">${ico(d.startsWith('@tag') ? 'tag' : SMART[d][1])} ${esc(dirTitle(d))}</span>`;
  const parts = d ? d.split('/') : [];
  return `<button class="crumb ${d ? '' : 'here'}" data-act="go" data-d="" data-drop="">${ico('house-simple')}<span class="sr">All places</span></button>` + parts.map((x, i) => {
    const q = parts.slice(0, i + 1).join('/');
    return `${ico('caret-right', 'sep')}<button class="crumb ${i === parts.length - 1 ? 'here' : ''}" data-act="go" data-d="${esc(q)}" data-drop="${esc(q)}">${esc(x)}</button>`;
  }).join('');
}
function listHTML(x) {
  const l = items(x), v = S.ui.view;
  if (v === 'columns' && !isSmart(x.dir)) return columnsHTML(x);
  if (!l.length) {
    const why = x.q || x.kind ? ['Nothing here matches', 'Clear the filter to see everything in this folder.', 'unfilter', 'Clear the filter'] : x.dir === '@trash' ? ['The trash is empty', 'Deleted files wait here until you empty it.'] : isSmart(x.dir) ? ['Nothing here yet', ''] : ['This folder is empty', 'Drop files here, or make a new one.', 'newfile', 'New file'];
    return `<div class="empty">${ico('folder-open')}<b>${why[0]}</b><p>${why[1]}</p>${why[2] ? `<button class="btn" data-act="${why[2]}">${why[3]}</button>` : ''}</div>`;
  }
  const draw = v === 'grid' ? cell : row, wrap = h => `<div class="${v === 'grid' ? 'grid' : 'rows'}">${h}</div>`;
  if (x.dir === '@dups') { const g = {}; l.forEach(p => (g[node(p).c] ||= []).push(p)); return Object.values(g).map((a, i) => `<h3 class="grp">Same content, ${a.length} times <button class="link" data-act="keepnewest" data-ps="${esc(JSON.stringify(a))}">Keep the oldest, delete the rest</button></h3>` + wrap(a.map(p => draw(p, x)).join(''))).join(''); }
  if (!x.group) return (v === 'grid' ? '' : head(x)) + wrap(l.map(p => draw(p, x)).join(''));
  const g = new Map(); l.forEach(p => { const k = groupOf(p, x.group); g.set(k, [...(g.get(k) || []), p]); });
  return [...g].map(([k, a]) => `<h3 class="grp">${esc(k)} <span>${a.length}</span></h3>` + wrap(a.map(p => draw(p, x)).join(''))).join('');
}
function head(x) {
  const h = (k, t, c) => `<button class="${c}" data-act="sort" data-k="${k}">${t}${x.sort === k ? ico(x.desc ? 'caret-up' : 'caret-down') : ''}</button>`;
  return `<div class="hd"><button class="ck" data-act="all" aria-label="Select everything">${ico(x.sel.size ? 'minus-square' : 'square')}</button>${h('name', 'Name', 'who')}${h('size', 'Size', 'c-size')}${h('date', 'Changed', 'c-date')}${h('kind', 'Kind', 'c-kind')}</div>`;
}
function columnsHTML(x) {
  const chain = ['']; let q = ''; for (const part of x.dir ? x.dir.split('/') : []) { q = P.join(q, part); chain.push(q); }
  const last = [...x.sel][0];
  return `<div class="cols">${chain.map((d, i) => `<div class="col" data-drop="${esc(d)}">${items({ ...x, dir: d, q: i === chain.length - 1 ? x.q : '', kind: '' }).map(p => `<div class="crow ${chain[i + 1] === p ? 'path' : ''} ${x.sel.has(p) ? 'sel' : ''}" draggable="true" data-p="${esc(p)}" ${isDir(p) ? `data-drop="${esc(p)}"` : ''}>${icon(p)}${nameCell(p, x)}${tagDots(node(p))}${badge(p)}${isDir(p) ? ico('caret-right', 'sep') : ''}</div>`).join('') || '<p class="mut pad">Empty</p>'}</div>`).join('')}${last && !isDir(last) ? `<div class="col look">${infoHTML([last])}</div>` : ''}</div>`;
}
function paneHTML(x, i) {
  const l = items(x), n = x.sel.size, kinds = isSmart(x.dir) ? [] : [...new Set(kids(x.dir).filter(p => !isDir(p)).map(p => kind(p)[0]))];
  return `<section class="pane ${i === F.on ? 'on' : ''}" data-pane="${i}" aria-label="${esc(dirTitle(x.dir))}">
    <div class="bar"><button class="ib" data-act="back" ${x.back.length ? '' : 'disabled'} aria-label="Back">${ico('arrow-left')}</button><button class="ib wide" data-act="fwd" ${x.fwd.length ? '' : 'disabled'} aria-label="Forward">${ico('arrow-right')}</button>
      <nav class="crumbs" data-act="editpath" aria-label="Path">${crumbs(x.dir)}</nav>
      <label class="filter">${ico('funnel-simple')}<input id="filter-${i}" data-filter value="${esc(x.q)}" placeholder="Filter" aria-label="Filter this folder" autocapitalize="off" spellcheck="false"></label>
      ${F.split ? `<button class="ib" data-act="closepane" aria-label="Close this pane">${ico('x')}</button>` : ''}</div>
    ${kinds.length > 1 ? `<div class="chips">${kinds.map(k => `<button class="chip ${x.kind === k ? 'on' : ''}" data-act="kind" data-k="${esc(k)}">${esc(k)}</button>`).join('')}</div>` : ''}
    <div class="list" role="listbox" aria-multiselectable="true" tabindex="0" data-drop="${esc(isSmart(x.dir) ? '' : x.dir)}">${listHTML(x)}</div>
    ${n ? `<div class="selbar"><b>${n} selected</b><span>${fmtSize([...x.sel].reduce((a, p) => a + size(p), 0))}</span><i class="sp"></i>${x.dir === '@trash' ? `<button class="btn sm" data-act="restore">${ico('arrow-u-up-left')} Put back</button><button class="btn sm bad" data-act="forever">Delete for good</button>` : `
      <button class="ib" data-act="copy" title="Copy" aria-label="Copy">${ico('copy')}</button><button class="ib" data-act="cut" title="Cut" aria-label="Cut">${ico('scissors')}</button><button class="ib" data-act="moveto" title="Move to" aria-label="Move to">${ico('folder-simple-dashed')}</button><button class="ib" data-act="batch" title="Rename" aria-label="Rename">${ico('textbox')}</button><button class="ib" data-act="tagmenu" title="Tags" aria-label="Tags">${ico('tag')}</button><button class="ib" data-act="askabout" title="Ask an agent" aria-label="Ask an agent">${ico('sparkle')}</button><button class="ib bad" data-act="del" title="Delete" aria-label="Delete">${ico('trash')}</button>`}<button class="ib" data-act="none" aria-label="Clear the selection">${ico('x')}</button></div>`
      : `<div class="foot"><span>${plural(l.length, 'item')}</span>${F.clip ? `<button class="link" data-act="paste">Paste ${esc(count(F.clip.paths))} here</button>` : ''}<i class="sp"></i>${x.dir === '@trash' && l.length ? '<button class="link bad" data-act="emptytrash">Empty the trash</button>' : ''}<span>${fmtSize(l.reduce((a, p) => a + size(p), 0))}</span></div>`}</section>`;
}
function drawFiles() {
  if (!$('#v-files')) return;
  const ed = !!E.path;
  $('#browse').hidden = ed; $('#edit').hidden = !ed;
  $('#browse').classList.toggle('split', F.split);
  if (!ed) {
    const at = $$('.pane .list').map(e => e.scrollTop), f = document.activeElement, id = f?.id, s = f?.selectionStart;
    $('#panes').innerHTML = F.panes.map(paneHTML).join('');
    $$('.pane .list').forEach((e, i) => { e.scrollTop = at[i] || 0; });
    if (id?.startsWith('filter')) { const e = document.getElementById(id); e?.focus(); try { e?.setSelectionRange(s, s); } catch { } }
    if (F.rename) { const r = $('#rename'); if (r) { r.focus(); r.setSelectionRange(0, isDir(F.rename) ? 999 : P.stem(F.rename).length); } }
    const c = $('.pane.on .cols'); if (c) c.scrollLeft = c.scrollWidth;
  }
  drawTools(); drawStrip(); drawSide(); drawInfo();
}
function drawTools() {
  const x = pane(), v = S.ui.view;
  $('#tools').innerHTML = `<button class="ib nar" data-act="side" aria-label="Places and tags">${ico('sidebar-simple')}</button><button class="btn ink" data-act="newmenu">${ico('plus')} New</button><button class="ib wide" data-act="upload" title="Bring in files from this device" aria-label="Bring in files from this device">${ico('upload-simple')}</button>
    <span class="seg" role="group" aria-label="View">${[['list', 'list-bullets', 'List'], ['grid', 'squares-four', 'Grid'], ['columns', 'columns', 'Columns']].map(([k, i, t]) => `<button data-act="view" data-v="${k}" aria-pressed="${v === k}" title="${t}" aria-label="${t}">${ico(i)}</button>`).join('')}</span>
    <button class="ib" data-act="sortmenu" title="Sort and group" aria-label="Sort and group">${ico('sort-ascending')}</button>
    <button class="ib wide ${F.split ? 'on' : ''}" data-act="split" title="Two folders side by side" aria-label="Two folders side by side">${ico('square-split-horizontal')}</button>
    <button class="ib wide ${S.ui.agentEyes ? 'on' : ''}" data-act="eyes" title="See only what agents see" aria-label="See only what agents see" aria-pressed="${S.ui.agentEyes}">${ico('robot')}</button><i class="sp"></i>
    <button class="ib" data-act="undo" ${undoStack.length ? '' : 'disabled'} title="Undo ${esc(undoStack.at(-1)?.label || '')}" aria-label="Undo">${ico('arrow-u-up-left')}</button><button class="ib wide" data-act="redo" ${redoStack.length ? '' : 'disabled'} aria-label="Redo">${ico('arrow-u-up-right')}</button>
    <button class="ib" data-act="foldermenu" aria-label="More">${ico('dots-three-circle')}</button>`;
  $('#eyes-note').hidden = !S.ui.agentEyes;
}
function drawSide() {
  const x = pane(), here = E.path ? null : x.dir;
  const it = (d, i, t, extra = '', drop = false) => `<div class="si ${here === d ? 'on' : ''}" ${drop ? `data-drop="${esc(d)}"` : ''}><button data-act="go" data-d="${esc(d)}">${ico(i)}<span>${esc(t)}</span></button>${extra}</div>`;
  const branch = (d, deep) => {
    const subs = kids(d).filter(p => isDir(p) && (S.ui.hidden || !P.name(p).startsWith('.'))), op = F.open.has(d), pl = !deep && placeOf(d);
    return `<div class="si ${here === d ? 'on' : ''}" style="--d:${deep}" data-drop="${esc(d)}">${subs.length ? `<button class="tw" data-act="twist" data-d="${esc(d)}" aria-expanded="${op}" aria-label="Folders in ${esc(P.name(d))}">${ico(op ? 'caret-down' : 'caret-right')}</button>` : '<i class="tw"></i>'}<button data-act="go" data-d="${esc(d)}">${ico(pl ? pl.icon : 'folder')}<span>${esc(P.name(d))}</span></button>${pl ? `<em class="perm ${pl.perm}" title="${esc(access(d).text)}"></em>` : ''}</div>${op ? subs.map(s => branch(s, deep + 1)).join('') : ''}`;
  };
  const n = k => { const c = SMART[k][2]().length; return c ? `<em>${c}</em>` : ''; };
  $('#side').innerHTML = `<div class="sh"><b>Files</b><button class="ib sm" data-act="palette" aria-label="Find anything">${ico('magnifying-glass')}</button></div>
    <h4>Places</h4>${kids('').filter(p => p !== TRASH).map(p => branch(p, 0)).join('')}
    ${S.pins.length ? '<h4>Pinned</h4>' + S.pins.filter(p => node(p)).map(p => it(p, isDir(p) ? 'push-pin' : kind(p)[1], P.name(p), '', isDir(p))).join('') : ''}
    <h4>Look for</h4>${Object.keys(SMART).map(k => it(k, SMART[k][1], SMART[k][0], n(k))).join('')}<div class="si"><button data-act="map">${ico('treasure-chest')}<span>What takes up space</span></button></div>
    <h4>Tags</h4>${Object.entries(TAGS).map(([k, t]) => `<div class="si ${here === '@tag:' + k ? 'on' : ''}"><button data-act="go" data-d="@tag:${k}"><span class="dot t-${k}"></span><span>${t}</span></button></div>`).join('')}`;
}
function infoHTML(ps) {
  if (ps.length > 1) return `<h3>${ps.length} items</h3><p class="mut">${fmtSize(ps.reduce((a, p) => a + size(p), 0))} in all</p><div class="stack">${ps.length === 2 && ps.every(isText) ? `<button class="btn" data-act="compare">${ico('git-diff')} Compare these two</button>` : ''}<button class="btn" data-act="batch">${ico('textbox')} Rename them</button><button class="btn" data-act="zip">${ico('file-zip')} Put in an archive</button></div>`;
  const p = ps[0] ?? (isSmart(pane().dir) ? '' : pane().dir);
  if (!p) { const by = {}; live().forEach(q => { const k = kind(q)[0]; by[k] = (by[k] || 0) + size(q); }); return `<h3>${esc(dirTitle(pane().dir))}</h3><p class="mut">${plural(live().length, 'file')}, ${fmtSize(live().reduce((a, q) => a + size(q), 0))}</p>${usage(by)}`; }
  const n = node(p); if (!n) return '';
  const a = access(p), sec = n.t === 'f' ? secretsIn(p) : [], t = isText(p);
  let by = null; if (n.t === 'd') { by = {}; tree(p).filter(q => !isDir(q)).forEach(q => { const k = kind(q)[0]; by[k] = (by[k] || 0) + size(q); }); }
  return `${n.t === 'f' ? `<button class="look th" data-act="open" data-p="${esc(p)}" aria-label="Open">${thumb(p)}</button>` : ''}<h3>${esc(P.name(p))}</h3><p class="mut">${kind(p)[0]}, ${fmtSize(size(p))}${n.t === 'd' ? ', ' + plural(tree(p).length - 1, 'item') : ''}</p>
    <div class="tags">${Object.keys(TAGS).map(k => `<button class="dot t-${k} ${n.tags?.includes(k) ? 'on' : ''}" data-act="tag" data-t="${k}" data-p="${esc(p)}" title="${TAGS[k]}" aria-label="${TAGS[k]}" aria-pressed="${!!n.tags?.includes(k)}"></button>`).join('')}<button class="ib sm ${n.star ? 'on' : ''}" data-act="star" data-p="${esc(p)}" aria-label="Star">${ico('star')}</button></div>
    ${by ? usage(by) : ''}<h4>What agents can do</h4><p class="acc ${a.ok ? (a.write ? 'w' : 'r') : 'no'}">${ico(a.ok ? (a.write ? 'pencil-simple' : 'eye') : 'shield-slash')} ${esc(a.text)}</p>
    ${sec.length ? `<p class="acc no">${ico('eye-slash')} ${plural(sec.length, 'private value')} hidden from them</p>` : ''}${placeOf(p) ? `<button class="link" data-act="rules" data-p="${esc(p)}">Change the rules</button>` : ''}
    <h4>Details</h4><dl><dt>Where</dt><dd>${esc(P.dir(p) || 'Top')}</dd><dt>Changed</dt><dd>${when(n.m, 1)}</dd><dt>Made</dt><dd>${when(n.k || n.m, 1)}</dd>${t ? `<dt>Lines</dt><dd>${n.c.split('\n').length}</dd><dt>Words</dt><dd>${(n.c.match(/\S+/g) || []).length}</dd>` : ''}${n.t === 'f' ? `<dt>SHA-256</dt><dd><button class="link" data-act="sha" data-p="${esc(p)}">Work out</button></dd>` : ''}</dl>
    ${n.h?.length ? `<h4>Versions</h4>${n.h.slice(-4).reverse().map((v, i) => `<button class="ver" data-act="history" data-p="${esc(p)}" data-i="${n.h.length - 1 - i}">${ico(v.by === 'You' ? 'user' : 'robot')}<span>Before a change by ${esc(v.by)}</span><small>${when(v.at)}</small></button>`).join('')}` : ''}`;
}
function usage(by) {
  const all = Object.values(by).reduce((a, b) => a + b, 0) || 1, l = Object.entries(by).sort((a, b) => b[1] - a[1]);
  return `<div class="use">${l.map(([k, v], i) => `<i style="flex:${Math.max(v / all, .012)};--n:${i}"></i>`).join('')}</div><ul class="key">${l.slice(0, 6).map(([k, v], i) => `<li><i style="--n:${i}"></i>${esc(k)}<span>${fmtSize(v)}</span></li>`).join('')}</ul>`;
}
function drawInfo() {
  const el = $('#info'), show = S.ui.info && !E.path && S.ui.view !== 'columns';
  el.hidden = !show; if (show) el.innerHTML = infoHTML([...pane().sel]);
}

// ---------- Doing things
const picked = el => { const p = el?.dataset?.p; return p && !pane().sel.has(p) ? [p] : pane().sel.size ? [...pane().sel] : p ? [p] : []; };
const target = () => isSmart(pane().dir) ? 'Daybook' : pane().dir || 'Daybook';
const say = (t, paths) => toast(t, undoStack.length ? { act: 'undo', label: 'Undo' } : null);

function newItem(dir, name, c) {
  const p = free(P.join(dir, name));
  tx('New ' + P.name(p), () => c === null ? put(p, { t: 'd', m: Date.now(), k: Date.now() }) : write(p, c));
  return p;
}
const TEMPLATES = {
  'Empty text file': ['untitled.txt', '', 'file'], 'Markdown note': ['note.md', '# Untitled\n\n', 'file-text'], 'To-do list': ['todo.md', '# To do\n\n- [ ] First thing\n- [ ] Second thing\n', 'list-checks'],
  'Journal entry for today': [() => new Date().toLocaleDateString('sv') + '.md', () => `# ${new Date().toLocaleDateString('en-GB', { weekday: 'long' })}\n\n`, 'calendar-blank'], 'Table': ['table.csv', 'Name,Amount\n,\n', 'table'], 'Web page': ['page.html', '<h1>Hello</h1>\n<p>Write here.</p>\n', 'browser'], 'Script': ['script.sh', '#!/bin/sh\nset -e\n\n', 'terminal']
};
async function bringIn(files, dir) {
  const got = [];
  for (const f of files) {
    const x = { t: 'f', m: f.lastModified || Date.now(), k: Date.now(), c: '' }, ext = P.ext(f.name);
    if (f.size > 3e6) Object.assign(x, { bin: 1, size: f.size });
    else if (/^image\//.test(f.type) && ext !== 'svg') Object.assign(x, { img: await new Promise(r => { const d = new FileReader(); d.onload = () => r(d.result); d.readAsDataURL(f); }), size: f.size });
    else { const b = new Uint8Array(await f.arrayBuffer()); if (b.slice(0, 8000).includes(0)) Object.assign(x, { bin: 1, size: f.size, head: [...b.slice(0, 512)] }); else x.c = new TextDecoder().decode(b); }
    got.push([f.name.replace(/\//g, '-'), x]);
  }
  tx(`Bring in ${plural(got.length, 'file')}`, () => got.forEach(([n, x]) => put(free(P.join(dir, n)), x)));
  say(`Added ${plural(got.length, 'file')} to ${dir}. They stay in this browser.`);
}
function zipUp(paths) {
  const base = P.dir(paths[0]), out = free(P.join(base, (paths.length === 1 ? P.stem(paths[0]) : 'Archive') + '.zip')), z = [];
  paths.forEach(p => tree(p).filter(q => !isDir(q)).forEach(q => z.push([q.slice(base ? base.length + 1 : 0), node(q).c, size(q)])));
  tx('Make ' + P.name(out), () => put(out, { t: 'f', c: '', zip: z, size: Math.round(z.reduce((a, x) => a + x[2], 0) * .42) + 200, m: Date.now(), k: Date.now() }));
  pane().sel = new Set([out]); drawFiles(); say(`Made ${P.name(out)}`);
}
function unzip(p, only) {
  const d = free(P.join(P.dir(p), P.stem(p)));
  tx('Unpack ' + P.name(p), () => node(p).zip.filter(x => !only || x[0] === only).forEach(x => write(P.join(d, x[0]), x[1])));
  go(d); say(`Unpacked into ${P.name(d)}`);
}

function selectRow(p, ev) {
  const x = pane(), l = items(x);
  if (ev?.shiftKey && F.anchor) { const a = l.indexOf(F.anchor), b = l.indexOf(p); x.sel = new Set(l.slice(Math.min(a, b), Math.max(a, b) + 1)); }
  else if (ev?.metaKey || ev?.ctrlKey) { x.sel.has(p) ? x.sel.delete(p) : x.sel.add(p); F.anchor = p; }
  else { x.sel = new Set([p]); F.anchor = p; }
}
function commitRename(input, cancel) {
  const p = F.rename, v = input.value.trim(); F.rename = null;
  if (!cancel && v !== P.name(p)) {
    const bad = badName(v), q = P.join(P.dir(p), v);
    if (bad) toast(bad); else if (node(q)) toast(`${v} is already here`);
    else { const pl = placeOf(p), top = !p.includes('/'); tx(`Rename ${P.name(p)}`, () => rekey(p, q)); if (top && pl) pl.name = v; pane().sel = new Set([q]); moved(p, q); say(`Renamed to ${v}`); }
  }
  drawFiles();
}
/** Pins, recent files and open tabs follow a file that moves. */
function moved(from, to) {
  const f = p => P.under(p, from) ? to + p.slice(from.length) : p;
  S.pins = S.pins.map(f); S.recent = S.recent.map(f);
  E.tabs.forEach(t => { const q = f(t.p); if (q !== t.p) { if (E.path === t.p) E.path = q; t.p = q; } });
}

const ACT = {
  go: el => go(el.dataset.d), open: el => openPath(el.dataset.p),
  back: () => { const x = pane(); if (x.back.length) { x.fwd.push(x.dir); const d = x.back.pop(); go(d, true); } }, fwd: () => { const x = pane(); if (x.fwd.length) { x.back.push(x.dir); go(x.fwd.pop(), true); } },
  up: () => { const d = pane().dir; if (d) go(isSmart(d) ? '' : P.dir(d)); },
  tick: (el) => { const s = pane().sel, p = el.dataset.p; s.has(p) ? s.delete(p) : s.add(p); F.anchor = p; drawFiles(); },
  all: () => { const x = pane(); x.sel = x.sel.size ? new Set() : new Set(items(x)); drawFiles(); }, none: () => { pane().sel.clear(); drawFiles(); },
  sort: el => { const x = pane(); if (x.sort === el.dataset.k) x.desc = !x.desc; else { x.sort = el.dataset.k; x.desc = false; } drawFiles(); },
  view: el => { S.ui.view = el.dataset.v; persist(); drawFiles(); }, kind: el => { const x = pane(); x.kind = x.kind === el.dataset.k ? '' : el.dataset.k; drawFiles(); }, unfilter: () => { pane().q = pane().kind = ''; drawFiles(); },
  split: () => { F.split = !F.split; if (F.split) { F.panes = [F.panes[0], newPane(F.panes[0].dir)]; F.on = 1; } else { F.panes = [pane()]; F.on = 0; } drawFiles(); },
  closepane: el => { const i = +el.closest('.pane').dataset.pane; F.panes.splice(i, 1); F.on = 0; F.split = false; drawFiles(); },
  eyes: () => { S.ui.agentEyes = !S.ui.agentEyes; persist(); drawFiles(); E.path && drawEditor(); },
  twist: el => { const d = el.dataset.d; F.open.has(d) ? F.open.delete(d) : F.open.add(d); drawSide(); },
  undo: () => { const t = undo(); toast(t ? `Undid: ${t.label}` : 'Nothing to undo', t && { act: 'redo', label: 'Redo' }); }, redo: () => { const t = redo(); toast(t ? `Did again: ${t.label}` : 'Nothing to redo'); },
  newmenu: el => menu(el, [{ t: 'Folder', i: 'folder-plus', f: () => { const p = newItem(target(), 'New folder', null); F.rename = p; pane().sel = new Set([p]); drawFiles(); } }, '-', ...Object.entries(TEMPLATES).map(([t, [n, c, i]]) => ({ t, i, f: () => { const p = newItem(target(), typeof n === 'function' ? n() : n, typeof c === 'function' ? c() : c); openFile(p); } })), '-', { t: 'From this device', i: 'upload-simple', f: () => ACT.upload() }, { t: 'Add a place', i: 'folder-simple-plus', f: () => ACT.addplace() }]),
  newfile: () => openFile(newItem(target(), 'untitled.txt', '')),
  upload: () => $('#picker').click(),
  sortmenu: el => { const x = pane(); menu(el, [{ h: 'Sort by' }, ...[['name', 'Name'], ['date', 'Changed'], ['size', 'Size'], ['kind', 'Kind']].map(([k, t]) => ({ t, on: x.sort === k, f: () => ACT.sort({ dataset: { k } }) })), '-', { h: 'Group by' }, ...[['', 'Nothing'], ['kind', 'Kind'], ['date', 'When it changed'], ['tag', 'Tag']].map(([k, t]) => ({ t, on: x.group === k, f: () => { x.group = k; drawFiles(); } }))]); },
  foldermenu: el => menu(el, [{ t: 'Search inside files', i: 'magnifying-glass', k: '⇧⌘F', f: () => searchPanel() }, { t: 'Rename many', i: 'textbox', f: () => { if (!pane().sel.size) pane().sel = new Set(items().filter(p => !isDir(p))); batchPanel(); } }, { t: 'What takes up space', i: 'treasure-chest', f: () => mapPanel() }, { t: 'Go to a path', i: 'path', k: '⌘L', f: () => pathEdit() }, '-', { t: 'See only what agents see', on: S.ui.agentEyes, f: () => ACT.eyes() }, { t: 'Hidden files', on: S.ui.hidden, f: () => { S.ui.hidden = !S.ui.hidden; drawFiles(); persist(); } }, { t: 'Tight rows', on: S.ui.dense, f: () => { S.ui.dense = !S.ui.dense; look(); persist(); } }, { t: 'Details on the side', on: S.ui.info, f: () => { S.ui.info = !S.ui.info; drawFiles(); persist(); } }, '-', { t: pinned(pane().dir) ? 'Unpin this folder' : 'Pin this folder', i: 'push-pin', f: () => pin(pane().dir) }, { t: 'Details of this folder', i: 'info', f: () => { pane().sel.clear(); infoPanel([]); } }]),
  rowmenu: el => rowMenu(el, picked(el)),
  copy: el => clip(picked(el), false), cut: el => clip(picked(el), true), paste: () => paste(),
  del: el => { const ps = picked(el); if (!ps.length) return; ps.forEach(p => closeTab(p, true)); trash(ps); pane().sel.clear(); drawFiles(); say(`Moved ${count(ps)} to the trash`); },
  restore: () => { const ps = [...pane().sel]; restore(ps); pane().sel.clear(); drawFiles(); say(`Put back ${count(ps)}`); },
  forever: () => { const ps = [...pane().sel]; tx(`Delete ${count(ps)} for good`, () => ps.forEach(p => tree(P.dir(p)).forEach(q => put(q, null)))); pane().sel.clear(); drawFiles(); say('Deleted for good'); },
  emptytrash: () => { tx('Empty the trash', () => tree(TRASH).forEach(q => put(q, null))); drawFiles(); say('The trash is empty'); },
  keepnewest: el => { const a = JSON.parse(el.dataset.ps).sort((x, y) => (node(x).k || 0) - (node(y).k || 0)); trash(a.slice(1)); drawFiles(); say(`Kept ${P.name(a[0])}`); },
  tag: el => { const p = el.dataset.p, n = node(p), t = el.dataset.t, h = (n.tags || []).includes(t); tx('Tag ' + P.name(p), () => put(p, { ...n, tags: h ? n.tags.filter(x => x !== t) : [...(n.tags || []), t] })); refreshInfo(); },
  star: el => { const p = el.dataset.p; tx('Star ' + P.name(p), () => put(p, { ...node(p), star: node(p).star ? 0 : 1 })); refreshInfo(); },
  tagmenu: el => { const ps = picked(el); menu(el, Object.entries(TAGS).map(([k, t]) => ({ t, dot: k, on: ps.every(p => node(p).tags?.includes(k)), f: () => { const all = ps.every(p => node(p).tags?.includes(k)); tx('Tag ' + count(ps), () => ps.forEach(p => put(p, { ...node(p), tags: all ? node(p).tags.filter(x => x !== k) : [...new Set([...(node(p).tags || []), k])] }))); } }))); },
  moveto: el => movePanel(picked(el)), batch: () => batchPanel(), zip: () => zipUp([...pane().sel]), compare: () => { const [a, b] = [...pane().sel]; comparePanel(a, b); }, map: () => { closeSide(); mapPanel(); }, editpath: (el, ev) => { if (ev.target === el) pathEdit(); },
  sha: async el => { const s = await sha(el.dataset.p); el.outerHTML = `<code class="sha">${s}</code>`; },
  askabout: el => { const ps = picked(el); askAbout(ps); }
};
const refreshInfo = () => { if (PANEL.kind === 'info') infoPanel(PANEL.arg); };
const pinned = d => S.pins.includes(d);
function pin(d) { if (!d || isSmart(d)) return toast('Open a folder first'); S.pins = pinned(d) ? S.pins.filter(x => x !== d) : [...S.pins, d]; persist(); drawSide(); toast(pinned(d) ? `Pinned ${P.name(d)}` : `Unpinned ${P.name(d)}`); }
function clip(paths, cut) { if (!paths.length) return; F.clip = { paths, cut }; pane().sel.clear(); drawFiles(); toast(`${cut ? 'Ready to move' : 'Copied'} ${count(paths)}`, { act: 'paste', label: 'Paste here' }); }
function paste() {
  if (!F.clip) return;
  const { paths, cut } = F.clip, dir = target(), out = moveTo(paths.filter(node), dir, !cut);
  if (cut) { out.forEach((q, i) => moved(paths[i], q)); F.clip = null; }
  pane().sel = new Set(out); drawFiles(); say(out.length ? `${cut ? 'Moved' : 'Pasted'} ${count(out)} into ${P.name(dir)}` : 'Already there');
}
function rowMenu(at, ps) {
  const one = ps.length === 1 && ps[0], n = one && node(one), dir = one && isDir(one);
  if (ps.some(inTrash)) return menu(at, [{ t: 'Put back', i: 'arrow-u-up-left', f: () => { pane().sel = new Set(ps); ACT.restore(); } }, { t: 'Delete for good', i: 'trash', bad: 1, f: () => { pane().sel = new Set(ps); ACT.forever(); } }]);
  const sel = f => () => { pane().sel = new Set(ps); f(); };
  menu(at, [one && { t: 'Open', i: dir ? 'folder-open' : 'arrow-square-out', f: () => openPath(one) }, one && !dir && { t: 'Quick look', i: 'eye', k: 'Space', f: () => lookPanel(one) }, one && dir && { t: 'Open beside this one', i: 'square-split-horizontal', f: () => { F.panes = [F.panes[F.on], newPane(one)]; F.split = true; F.on = 1; drawFiles(); } },
    { t: 'Details', i: 'info', f: () => infoPanel(ps) }, { t: `Ask an agent about ${one ? 'this' : 'these'}`, i: 'sparkle', f: () => askAbout(ps) }, '-',
    one && { t: 'Rename', i: 'textbox', k: 'F2', f: () => { F.rename = one; pane().sel = new Set([one]); drawFiles(); } }, !one && { t: 'Rename them', i: 'textbox', f: sel(batchPanel) }, { t: 'Duplicate', i: 'copy-simple', k: '⌘D', f: () => duplicate(ps) }, { t: 'Copy', i: 'copy', k: '⌘C', f: () => clip(ps) }, { t: 'Cut', i: 'scissors', k: '⌘X', f: () => clip(ps, true) }, dir && F.clip && { t: 'Paste inside', i: 'clipboard-text', f: () => { go(one); paste(); } }, { t: 'Move to', i: 'folder-simple-dashed', f: () => movePanel(ps) }, '-',
    { t: 'Tags', i: 'tag', f: sel(() => ACT.tagmenu(at)) }, { t: ps.every(p => node(p).star) ? 'Remove the star' : 'Star', i: 'star', f: () => { const on = ps.every(p => node(p).star); tx('Star ' + count(ps), () => ps.forEach(p => put(p, { ...node(p), star: on ? 0 : 1 }))); } }, dir && { t: pinned(one) ? 'Unpin' : 'Pin to the side', i: 'push-pin', f: () => pin(one) },
    n?.zip ? { t: 'Unpack', i: 'package', f: () => unzip(one) } : { t: 'Put in an archive', i: 'file-zip', f: () => zipUp(ps) }, ps.length === 2 && ps.every(isText) && { t: 'Compare', i: 'git-diff', f: () => comparePanel(...ps) }, one && n.h?.length && { t: 'Versions', i: 'clock-counter-clockwise', f: () => openFile(one, 'history') }, one && { t: 'Copy the path', i: 'path', f: () => copyText(one) }, '-',
    { t: 'Block agents from ' + (one ? 'this' : 'these'), i: 'shield-slash', f: () => { ps.forEach(p => { const pl = placeOf(p), r = P.rel(p); if (pl && r && !pl.deny.includes(r)) pl.deny.push(r); else if (pl && !r) pl.perm = 'off'; }); persist(); bus('files'); toast(`Agents can no longer reach ${count(ps)}`); } },
    { t: 'Delete', i: 'trash', k: '⌫', bad: 1, f: () => { pane().sel = new Set(ps); ACT.del(); } }]);
}
function duplicate(ps) { const out = []; tx('Duplicate ' + count(ps), () => ps.forEach(p => { const e = P.ext(p), q = free(isDir(p) || !e ? p + ' copy' : P.join(P.dir(p), P.stem(p) + ' copy.' + e)); rekey(p, q, true); out.push(q); })); pane().sel = new Set(out); drawFiles(); say(`Duplicated ${count(ps)}`); }
function pathEdit() {
  const c = $('.pane.on .crumbs'); if (!c) return;
  c.innerHTML = `<input id="pathbox" value="${esc(isSmart(pane().dir) ? '' : pane().dir)}" list="allpaths" aria-label="Path" autocapitalize="off" spellcheck="false"><datalist id="allpaths">${Object.keys(S.nodes).filter(p => !inTrash(p)).map(p => `<option value="${esc(p)}">`).join('')}</datalist>`;
  const i = $('#pathbox'); i.focus(); i.select();
  i.onkeydown = e => { e.stopPropagation(); if (e.key === 'Escape') drawFiles(); if (e.key === 'Enter') { const v = i.value.trim().replace(/^\/|\/$/g, ''); if (v && !node(v)) return toast(`There is no ${v}`); openPath(v); } };
  i.onblur = () => drawFiles();
}

// ---------- Panels
function lookPanel(p) { panel('look', P.name(p), `<div class="quick">${viewerHTML(p)}</div><div class="stack"><button class="btn ink" data-act="open" data-p="${esc(p)}">Open</button></div>`, p); }
function infoPanel(ps) { panel('info', ps.length > 1 ? plural(ps.length, 'item') : 'Details', `<div class="infop">${infoHTML(ps)}</div>`, ps); }
function comparePanel(a, b) { const d = diff(node(a).c, node(b).c), [x, y] = counts(d); panel('compare', 'Compare', `<p class="mut">From <b>${esc(a)}</b><br>to <b>${esc(b)}</b></p><p><span class="plus">+${x}</span> <span class="minus">−${y}</span></p>${diffHTML(d)}`); }
function movePanel(ps) {
  const dirs = Object.keys(S.nodes).filter(p => isDir(p) && !inTrash(p) && !ps.some(q => P.under(p, q))).sort();
  panel('move', `Move ${count(ps)}`, `<input class="in" id="mv" placeholder="Find a folder" aria-label="Find a folder" autocapitalize="off"><div class="pick" id="mvl"></div>`, ps);
  const draw = () => { const q = $('#mv').value; $('#mvl').innerHTML = dirs.map(d => [d, q ? fuzzy(q, d) : { score: 0, at: [] }]).filter(x => x[1]).sort((a, b) => b[1].score - a[1].score).map(([d, m]) => `<button class="opt" data-d="${esc(d)}" style="--d:${q ? 0 : d.split('/').length - 1}">${ico('folder')}<span>${q ? lit(d, m.at) : esc(P.name(d))}</span></button>`).join('') || '<p class="mut">No folder has that name.</p>'; };
  draw(); $('#mv').oninput = draw; if (!touch()) $('#mv').focus();
  $('#mvl').onclick = e => { const b = e.target.closest('[data-d]'); if (!b) return; const out = moveTo(ps, b.dataset.d); out.forEach((q, i) => moved(ps[i], q)); pane().sel.clear(); closePanel(); drawFiles(); say(`Moved ${count(ps)} to ${b.dataset.d}`); };
}
function batchPanel() {
  const ps = [...pane().sel]; if (!ps.length) return;
  panel('batch', `Rename ${plural(ps.length, 'item')}`, `<div class="form"><label>Find<input class="in" id="b-find" autocapitalize="off" spellcheck="false"></label><label>Replace with<input class="in" id="b-rep" autocapitalize="off" spellcheck="false"></label><label>New pattern<input class="in" id="b-pat" placeholder="{name}" autocapitalize="off" spellcheck="false"></label>
    <p class="mut">In the pattern, {name} is the old name, {n} counts up, {date} is the day it changed.</p><div class="chips"><button class="chip" data-pat="{n} {name}">1 name</button><button class="chip" data-pat="{date} {name}">Date first</button><button class="chip" id="b-re" aria-pressed="false">Regular expression</button><button class="chip" id="b-low" aria-pressed="false">small letters</button><button class="chip" id="b-dash" aria-pressed="false">spaces to dashes</button></div></div><div id="b-out" class="ren"></div><button class="btn ink" id="b-go">Rename</button>`);
  let plan = [];
  const on = id => $(id).getAttribute('aria-pressed') === 'true', pad = String(ps.length).length;
  const calc = () => {
    const taken = new Set(kids(P.dir(ps[0])).filter(p => !ps.includes(p)).map(P.name)); let bad = 0, same = 0;
    plan = ps.map((p, i) => {
      let s = isDir(p) ? P.name(p) : P.stem(p); const e = isDir(p) || !P.ext(p) ? '' : '.' + P.name(p).split('.').pop(), f = $('#b-find').value;
      if (f) { try { s = on('#b-re') ? s.replace(new RegExp(f, 'g'), $('#b-rep').value) : s.split(f).join($('#b-rep').value); } catch { } }
      const pat = $('#b-pat').value || '{name}'; s = pat.replace(/\{name\}/g, () => s).replace(/\{n\}/g, String(i + 1).padStart(pad, '0')).replace(/\{date\}/g, new Date(node(p).m).toLocaleDateString('sv'));
      if (on('#b-low')) s = s.toLowerCase(); if (on('#b-dash')) s = s.trim().replace(/\s+/g, '-');
      const n = s + e, w = badName(n) || (taken.has(n) ? 'Already used' : null); taken.add(n); if (w) bad++; if (n === P.name(p)) same++;
      return { p, n, w };
    });
    $('#b-out').innerHTML = plan.map(x => `<div class="${x.w ? 'w' : x.n === P.name(x.p) ? 'same' : ''}"><s>${esc(P.name(x.p))}</s>${ico('arrow-right')}<b>${esc(x.n)}</b>${x.w ? `<em>${esc(x.w)}</em>` : ''}</div>`).join('');
    $('#b-go').disabled = bad > 0 || same === ps.length; $('#b-go').textContent = bad ? 'Fix the names in red first' : `Rename ${plural(ps.length - same, 'item')}`;
  };
  $('#panel').oninput = calc;
  $$('#panel .chip').forEach(c => c.onclick = () => { if (c.dataset.pat) $('#b-pat').value = c.dataset.pat; else c.setAttribute('aria-pressed', c.getAttribute('aria-pressed') !== 'true'); calc(); });
  $('#b-go').onclick = () => {
    const todo = plan.filter(x => x.n !== P.name(x.p)), out = [];
    // By way of temporary names, so swapping two names works.
    tx(`Rename ${plural(todo.length, 'item')}`, () => { const tmp = todo.map((x, i) => { const t = P.join(P.dir(x.p), '.tmp-' + i + uid()); rekey(x.p, t); return t; }); todo.forEach((x, i) => { const q = P.join(P.dir(x.p), x.n); rekey(tmp[i], q); out.push([x.p, q]); }); });
    out.forEach(([a, b]) => moved(a, b)); pane().sel = new Set(out.map(x => x[1])); closePanel(); drawFiles(); say(`Renamed ${plural(todo.length, 'item')}`);
  };
  calc();
}
function searchPanel(q = '', dir) {
  dir ??= isSmart(pane().dir) ? '' : pane().dir;
  panel('search', 'Search inside files', `<div class="form"><input class="in" id="s-q" value="${esc(q)}" placeholder="Text to find" aria-label="Text to find" autocapitalize="off" spellcheck="false"><div class="chips"><button class="chip" id="s-cs" aria-pressed="false">Aa</button><button class="chip" id="s-word" aria-pressed="false">Whole word</button><button class="chip" id="s-re" aria-pressed="false">.*</button>${dir ? `<button class="chip on" id="s-dir" aria-pressed="true">Only in ${esc(P.name(dir))}</button>` : ''}</div>
    <div class="two"><input class="in" id="s-r" placeholder="Replace with" aria-label="Replace with" autocapitalize="off" spellcheck="false"><button class="btn" id="s-go" disabled>Replace</button></div></div><div id="s-out"></div>`);
  const on = id => $(id)?.getAttribute('aria-pressed') === 'true', skip = new Set(); let found = [], re = null;
  const run = () => {
    const v = $('#s-q').value; re = v ? makeRe(v, { cs: on('#s-cs'), word: on('#s-word'), re: on('#s-re') }) : null;
    found = re ? grep(re, on('#s-dir') ? dir : '') : [];
    const n = found.reduce((a, f) => a + f.hits.length, 0), r = $('#s-r').value;
    $('#s-out').innerHTML = !v ? '<p class="mut">Finds text in every file. Pictures, databases and archives are skipped.</p>' : !re ? '<p class="mut">That pattern is not complete.</p>' : !n ? `<p class="mut">Nothing holds “${esc(v)}”.</p>` : `<p class="mut">${plural(n, 'line')} in ${plural(found.length, 'file')}</p>` + found.map(f => `<div class="sf ${skip.has(f.p) ? 'off' : ''}"><div class="sfh"><button class="ck" data-skip="${esc(f.p)}" aria-label="Include in replacing">${ico(skip.has(f.p) ? 'square' : 'check-square')}</button>${icon(f.p)}<b>${esc(P.name(f.p))}</b><small>${esc(P.dir(f.p))}</small></div>${f.hits.slice(0, 8).map(h => { const a = Math.max(0, h.at - 24); return `<button class="hit" data-hit="${esc(f.p)}" data-n="${h.n}"><em>${h.n}</em><span>${a ? '…' : ''}${esc(h.l.slice(a, h.at))}<mark class="${r ? 'gone' : ''}">${esc(h.l.substr(h.at, h.len))}</mark>${r ? `<ins>${esc(r)}</ins>` : ''}${esc(h.l.slice(h.at + h.len, h.at + 90))}</span></button>`; }).join('')}${f.hits.length > 8 ? `<p class="mut">and ${f.hits.length - 8} more</p>` : ''}</div>`).join('');
    const m = found.filter(f => !skip.has(f.p)).length; $('#s-go').disabled = !m; $('#s-go').textContent = m ? `Replace in ${m}` : 'Replace';
  };
  $('#panel').oninput = run;
  $$('#panel .chip').forEach(c => c.onclick = () => { const v = c.getAttribute('aria-pressed') !== 'true'; c.setAttribute('aria-pressed', v); c.classList.toggle('on', v); run(); });
  $('#s-out').onclick = e => { const s = e.target.closest('[data-skip]'), h = e.target.closest('[data-hit]'); if (s) { const p = s.dataset.skip; skip.has(p) ? skip.delete(p) : skip.add(p); run(); } else if (h) { openFile(h.dataset.hit, 'edit', +h.dataset.n); if (narrow()) closePanel(); } };
  $('#s-go').onclick = () => {
    const todo = found.filter(f => !skip.has(f.p)), r = $('#s-r').value, plain = !on('#s-re'); let n = 0;
    tx(`Replace in ${plural(todo.length, 'file')}`, () => todo.forEach(f => { re.lastIndex = 0; write(f.p, node(f.p).c.replace(re, (...a) => { n++; return plain ? r : r.replace(/\$(\d)/g, (_, d) => a[+d] ?? ''); })); }));
    E.reload(); run(); say(`Replaced ${n} in ${plural(todo.length, 'file')}`);
  };
  run(); if (!touch()) $('#s-q').focus();
}
function mapPanel(dir = '') {
  const l = kids(dir).filter(p => p !== TRASH && size(p) > 0).sort((a, b) => size(b) - size(a)), all = l.reduce((a, p) => a + size(p), 0) || 1;
  const out = [];
  // Big pieces first, always cutting the longer side.
  (function cut(l, x, y, w, h) {
    if (!l.length) return; if (l.length === 1) { out.push([l[0], x, y, w, h]); return; }
    const t = l.reduce((a, p) => a + Math.max(size(p), all * .045), 0); let a = 0, i = 0; while (i < l.length - 1 && a < t / 2) a += Math.max(size(l[i++]), all * .045);
    const r = a / t; w * 1.4 > h ? (cut(l.slice(0, i), x, y, w * r, h), cut(l.slice(i), x + w * r, y, w * (1 - r), h)) : (cut(l.slice(0, i), x, y, w, h * r), cut(l.slice(i), x, y + h * r, w, h * (1 - r)));
  })(l, 0, 0, 100, 100);
  panel('map', 'What takes up space', `<div class="mapbar">${dir ? `<button class="link" data-map="${esc(P.dir(dir))}">${ico('arrow-left')} Up</button>` : ''}<b>${esc(dir || 'All places')}</b><span>${fmtSize(all)}</span></div><p class="mut">Tap a piece to look inside. The smallest are drawn larger so you can hit them.</p><br><div class="map">${out.map(([p, x, y, w, h], i) => `<button data-map="${esc(p)}" style="left:${x}%;top:${y}%;width:${w}%;height:${h}%;--n:${i % 6}" title="${esc(P.name(p))}, ${fmtSize(size(p))}"><span>${esc(P.name(p))}</span><small>${fmtSize(size(p))}</small></button>`).join('')}</div><div class="pick">${l.slice(0, 12).map((p, i) => `<button class="opt" data-map="${esc(p)}">${icon(p)}<span>${esc(P.name(p))}</span><em>${fmtSize(size(p))}</em></button>`).join('')}</div>`);
  $('#panel').onclick = e => { const b = e.target.closest('[data-map]'); if (!b) return; const p = b.dataset.map; p && !isDir(p) ? (closePanel(), reveal(p)) : mapPanel(p); };
}
