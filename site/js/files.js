// The file manager.
const PAGE = 250;
const F = { panes: [newPane('')], on: 0, split: false, clip: null, anchor: null, rename: null, drag: null, find: false, open: new Set(['Inkwell']), closed: new Set(), more: new Set(), sideQ: '', at: {} };
function newPane(dir) { return { dir, back: [], fwd: [], sel: new Set(), q: '', view: '', kind: '', tag: '', age: '', big: '', deep: false, sort: 'name', desc: false, group: '', max: PAGE }; }
const pane = () => F.panes[F.on];

// Quick views sit in the filter bar. They look through the open folder and everything in it.
const VIEWS = {
  recent: ['Recent', 'clock-counter-clockwise'], starred: ['Starred', 'star'], large: ['Largest', 'chart-bar-horizontal'], dups: ['Duplicates', 'copy-simple'],
  agents: ['By agents', 'robot'], private: ['Private', 'eye-slash'], trash: ['Trash', 'trash'],
};
const AGES = { day: ['Today', 1], week: ['Last 7 days', 7], month: ['Last 30 days', 30], old: ['Older than a year', -365] };
const SIZES = { small: ['Under 10 KB', 0, 1e4], mid: ['10 KB to 1 MB', 1e4, 1e6], large: ['1 to 10 MB', 1e6, 1e7], huge: ['Over 10 MB', 1e7, 1 / 0] };
const dirTitle = d => d ? P.name(d) : 'All places';
const used = p => Math.max(S.nodes[p].m, S.nodes[p].o || 0);
const flat = d => (d ? tree(d) : live()).filter(q => S.nodes[q].t === 'f' && !inTrash(q));
const byAgent = p => S.nodes[p].by && S.nodes[p].by !== 'You';

// What a column shows, how wide it starts, and what it sorts by
const dateW = () => S.ui.dates === 'date' ? 136 : 92;
const COLS = {
  size: ['Size', 78, p => isDir(p) && !S.ui.dirSize ? '' : fmtSize(size(p)), p => -size(p), 'r'],
  kind: ['Kind', 98, p => kind(p)[0], p => kind(p)[0]],
  changed: ['Changed', dateW, p => stamp(S.nodes[p].m), p => -S.nodes[p].m],
  created: ['Created', dateW, p => stamp(S.nodes[p].k), p => -(S.nodes[p].k || 0)],
  opened: ['Opened', dateW, p => stamp(S.nodes[p].o), p => -(S.nodes[p].o || 0)],
  items: ['Files inside', 92, p => isDir(p) ? filesIn(p).toLocaleString() : '', p => -filesIn(p), 'r'],
  by: ['Changed by', 128, p => isDir(p) ? '' : S.nodes[p].by || 'You', p => S.nodes[p].by || 'You'],
  access: ['Agents may', 92, p => { const a = access(p); return !a.ok ? 'Blocked' : a.write ? (a.ask ? 'Ask first' : 'Edit') : 'Read'; }, p => { const a = access(p); return !a.ok ? 3 : a.write ? (a.ask ? 1 : 0) : 2; }],
  tags: ['Tags', 110, p => (S.nodes[p].tags || []).map(t => TAGS[t]).join(', '), p => S.nodes[p].tags?.[0] || 'zz'],
  private: ['Private values', 104, p => secretsIn(p).length || '', p => -secretsIn(p).length, 'r'],
  length: ['Length', 88, p => isText(p) ? plural(S.nodes[p].c.split('\n').length - 1, 'line') : '', p => isText(p) ? -S.nodes[p].c.length : 1, 'r'],
  ext: ['Extension', 78, p => isDir(p) ? '' : P.ext(p), p => P.ext(p)],
  where: ['Folder', 170, p => P.dir(p), p => P.dir(p)],
};
const colW = k => S.ui.colw[k] || (typeof COLS[k][1] === 'function' ? COLS[k][1]() : COLS[k][1]);

const facets = x => !!(x.kind || x.tag || x.age || x.big);
/** What a pane lists: a folder, or everything under it when a quick view or "Subfolders" is on. */
function items(x = pane(), all) {
  const v = x.view;
  let l = v === 'trash' ? kids(TRASH).flatMap(kids) : v || x.deep ? flat(x.dir) : kids(x.dir).filter(q => q !== TRASH);
  if (!S.ui.hidden && v !== 'trash') l = l.filter(q => !P.name(q).startsWith('.'));
  if (S.ui.agentEyes) l = l.filter(q => access(q).ok);
  if (v === 'recent') l = l.filter(q => Date.now() - used(q) < 14 * DAY);
  if (v === 'starred') l = [...(x.dir ? tree(x.dir) : Object.keys(S.nodes))].filter(q => S.nodes[q].star && !inTrash(q));
  if (v === 'agents') l = l.filter(byAgent);
  if (v === 'private') l = l.filter(q => secretsIn(q).length);
  if (v === 'dups') { const by = new Map(); l.forEach(q => { if (isText(q) && S.nodes[q].c.length > 20) by.has(S.nodes[q].c) ? by.get(S.nodes[q].c).push(q) : by.set(S.nodes[q].c, [q]); }); l = [...by.values()].filter(g => g.length > 1).flat(); }
  if (all) return l;
  if (x.kind) l = l.filter(q => kind(q)[0] === x.kind);
  if (x.tag) l = l.filter(q => S.nodes[q].tags?.includes(x.tag));
  if (x.age) { const d = AGES[x.age][1]; l = l.filter(q => { const a = (Date.now() - S.nodes[q].m) / DAY; return d > 0 ? a < d : a > -d; }); }
  if (x.big) { const [, a, b] = SIZES[x.big]; l = l.filter(q => !isDir(q) && size(q) >= a && size(q) < b); }
  if (x.q) l = l.filter(q => fuzzy(x.q, P.name(q)));
  if (v === 'dups') return l;
  const nm = (a, b) => P.name(a).localeCompare(P.name(b), undefined, { numeric: true }), first = S.ui.folders ? (a, b) => isDir(b) - isDir(a) : () => 0;
  const by = x.sort === 'used' ? q => -used(q) : COLS[x.sort]?.[3];
  if (!by) return l.sort((a, b) => first(a, b) || nm(a, b) * (x.desc ? -1 : 1));
  const key = new Map(l.map(q => [q, by(q)]));
  return l.sort((a, b) => { const p = key.get(a), q = key.get(b); return first(a, b) || (p < q ? -1 : p > q ? 1 : 0) * (x.desc ? -1 : 1) || nm(a, b); });
}
function groupOf(q, g) {
  if (g === 'kind') return kind(q)[0];
  if (g === 'date') { const h = (Date.now() - S.nodes[q].m) / 36e5; return h < 24 ? 'Today' : h < 168 ? 'This week' : h < 720 ? 'This month' : new Date(S.nodes[q].m).getFullYear() + ''; }
  if (g === 'tag') { const t = S.nodes[q].tags?.[0]; return t ? TAGS[t] : 'No tag'; }
  if (g === 'folder') return P.dir(q) || 'All places';
  if (g === 'by') return S.nodes[q].by || 'You';
  return '';
}
function setView(v) {
  const x = pane(), was = x.view;
  F.at[x.dir] = 0;
  Object.assign(x, { view: x.view === v ? '' : v, max: PAGE });
  x.sel.clear();
  if (x.view === 'recent') { x.sort = 'used'; x.desc = false; } else if (x.view === 'large') { x.sort = 'size'; x.desc = false; } else if (was) { x.sort = 'name'; x.desc = false; }
  if (E.path) E.path = null;
  if (S.ui.tab !== 'files') showTab('files');
  drawFiles();
  $('.pane.on .list')?.scrollTo(0, 0);
}
function clearFilters(x = pane()) { Object.assign(x, { q: '', view: '', kind: '', tag: '', age: '', big: '', deep: false, max: PAGE }); if (x.sort === 'used') x.sort = 'name'; F.find = false; }

/** Something opened from another tab: going back returns there, just as it was, and leaves Files as it was. */
function hop(at, keep) {
  if (S.ui.tab === 'files') { if (!keep && E.from?.at === at && (E.path || pane().dir) !== at) E.from = null; return; }
  const x = pane();
  E.from = { at, tab: S.ui.tab, open: app.dataset.open, path: E.path, pane: { ...x, back: x.back.slice(), fwd: x.fwd.slice(), sel: new Set(x.sel) }, scroll: $$(`#v-${S.ui.tab} :is(#msgs, .list, .dbody)`).map(e => [e, e.scrollTop]) };
}
/** Where going back leaves Files for, while the thing that was opened is still in front. */
const cameFrom = () => E.from && (E.path || pane().dir) === E.from.at ? E.from : null;
function hopBack() {
  const f = E.from;
  E.from = null;
  saveNow();
  Object.assign(pane(), f.pane, isDir(f.pane.dir) ? {} : { dir: '' });
  E.path = f.path && node(f.path) ? f.path : null;
  showTab(f.tab);
  if (f.open && narrow()) app.dataset.open = f.open;
  sidesDrawn();
  f.scroll.forEach(([e, y]) => (e.scrollTop = y));
}
function go(dir, keep) {
  const x = pane(), list = $('.pane.on .list');
  if (!isDir(dir)) dir = '';
  hop(dir, keep);
  if (list && !E.path) F.at[x.dir] = list.scrollTop;
  if (dir !== x.dir || x.view) { if (!keep && dir !== x.dir) { x.back.push(x.dir); x.fwd = []; } x.dir = dir; x.sel.clear(); clearFilters(x); }
  F.rename = null;
  E.path = null;
  if (S.ui.tab !== 'files') showTab('files');
  if (narrow()) closeSide();
  drawFiles();
  const l = $('.pane.on .list'); if (l) l.scrollTop = keep ? F.at[dir] || 0 : 0;
}
function reveal(p) {
  go(P.dir(p));
  const x = pane(), at = items(x).indexOf(p);
  if (at >= x.max) x.max = at + PAGE;
  x.sel = new Set([p]); drawFiles();
  requestAnimationFrame(() => $(`.pane.on [data-p="${CSS.escape(p)}"]`)?.scrollIntoView({ block: 'center' }));
}
function openPath(p) { isDir(p) ? go(p) : S.ui.open === 'look' ? lookPanel(p) : openFile(p); }

// ---------- Drawing
const tagDots = n => (n.tags || []).map(t => `<span class="dot t-${t}" title="${TAGS[t]}"></span>`).join('');
function badge(p) {
  if (!placeOf(p)) return '';
  const a = access(p);
  return a.ok ? '' : `<span class="lock" title="${esc(a.text)}">${ico('shield-slash')}</span>`;
}
function icon(p) {
  const [k, i] = kind(p), pl = !p.includes('/') && placeOf(p);
  return `<span class="fi k-${k.toLowerCase().replace(/ /g, '-')}"><i class="${isDir(p) && !pl ? 'ph-fill' : 'ph'} ph-${pl ? pl.icon : i}"></i></span>`;
}
/** The mark on anything an agent is busy with: colour, plus words so colour is not the only sign. */
const heatClass = h => h ? 'hot h-' + h.k : '';
const heatMark = h => !h ? '' : `<span class="hb" title="${esc(h.t)}${h.s ? ': ' + esc(h.s) : ''}"><i></i>${h.k === 'work' ? esc(short(h.who)) : h.k === 'wait' ? `${h.n} waiting` : ''}</span>`;
function thumb(p) {
  const n = node(p);
  if (n.t === 'f' && P.ext(p) === 'svg' && isText(p)) return `<img alt="" src="data:image/svg+xml,${encodeURIComponent(n.c)}">`;
  if (n.img) return `<img alt="" src="${esc(n.img)}">`;
  if (isText(p) && n.c) { const a = access(p); return `<pre>${esc((a.ok ? mask(n.c.slice(0, 1200)).text : '').slice(0, 260)) || '&nbsp;'}</pre>`; }
  return icon(p);
}
function nameCell(p, x) {
  if (F.rename === p) return `<input class="rename" id="rename" value="${esc(P.name(p))}" aria-label="New name" spellcheck="false" autocapitalize="off">`;
  const s = S.ui.ext || isDir(p) || !P.ext(p) ? P.name(p) : P.stem(p), m = x.q && fuzzy(x.q, s);
  return `<span class="nm">${m ? lit(s, m.at) : esc(s)}</span>`;
}
function row(p, x, cols) {
  const n = node(p), sel = x.sel.has(p), cut = F.clip?.cut && F.clip.paths.includes(p), h = heatOf(p);
  const vals = cols.map(k => [k, COLS[k][2](p)]);
  const where = x.view || x.deep ? `<small class="wh">${esc(x.view === 'trash' ? 'from ' + (node(P.dir(p)).from || 'the top') : P.dir(p))}</small>` : '';
  const meta = `<small class="meta">${h?.k === 'work' ? `<b class="hot-t">${esc(h.t)}</b>` : ''}${isDir(p) && !cols.includes('items') ? `<span>${plural(filesIn(p), 'file')}</span>` : ''}${vals.filter(([k, v]) => v !== '' && k !== 'tags' && !(k === 'kind' && isDir(p))).map(([k, v]) => `<span>${['created', 'opened', 'by'].includes(k) ? COLS[k][0].toLowerCase() + ' ' : ''}${esc(v)}${k === 'private' ? ' private' : ''}</span>`).join('')}</small>`;
  return `<div class="row ${sel ? 'sel' : ''} ${cut ? 'cut' : ''} ${heatClass(h)}" role="option" aria-selected="${sel}" tabindex="-1" draggable="true" data-p="${esc(p)}" ${isDir(p) ? `data-drop="${esc(p)}"` : ''}><button class="ck" data-act="tick" data-p="${esc(p)}" aria-label="Select ${esc(P.name(p))}" aria-pressed="${sel}">${ico(sel ? 'check-square' : 'square')}</button>${icon(p)}<div class="who">${nameCell(p, x)}${where}${meta}</div><span class="marks">${heatMark(h)}${cols.includes('tags') ? '' : tagDots(n)}${n.star ? ico('star', 'on') : ''}${badge(p)}</span>${vals.map(([k, v]) => `<span class="c ${COLS[k][4] || ''}">${k === 'tags' ? tagDots(n) + ' ' : ''}${esc(v)}</span>`).join('')}<button class="ib sm" data-act="rowmenu" data-p="${esc(p)}" aria-label="More for ${esc(P.name(p))}">${ico('dots-three')}</button></div>`;
}
const cell = (p, x) => { const h = heatOf(p); return `<div class="cell ${x.sel.has(p) ? 'sel' : ''} ${F.clip?.cut && F.clip.paths.includes(p) ? 'cut' : ''} ${heatClass(h)}" role="option" aria-selected="${x.sel.has(p)}" tabindex="-1" draggable="true" data-p="${esc(p)}" ${isDir(p) ? `data-drop="${esc(p)}"` : ''}><button class="ck" data-act="tick" data-p="${esc(p)}" aria-label="Select ${esc(P.name(p))}">${ico(x.sel.has(p) ? 'check-square' : 'square')}</button><div class="th">${isDir(p) ? icon(p) : thumb(p)}</div><div class="cap">${nameCell(p, x)}<small>${heatMark(h)}${isDir(p) ? plural(filesIn(p), 'file') : fmtSize(size(p))} ${tagDots(node(p))}${node(p).star ? ico('star', 'on') : ''}${badge(p)}</small></div></div>`; };

function crumbs(d) {
  const parts = d ? d.split('/') : [];
  return `<button class="crumb ${d ? '' : 'here'}" data-act="go" data-d="" data-drop="">${ico('house-simple')}<span class="sr">All places</span></button>` + parts.map((x, i) => {
    const q = parts.slice(0, i + 1).join('/');
    return `${ico('caret-right', 'sep')}<button class="crumb ${i === parts.length - 1 ? 'here' : ''} ${heatClass(heatOf(q))}" data-act="go" data-d="${esc(q)}" data-drop="${esc(q)}">${esc(x)}</button>`;
  }).join('');
}
const VIEW_EMPTY = { recent: 'Nothing was opened or changed here in the last two weeks', starred: 'Star a file and it shows up here', large: 'No files here', dups: 'No two files here hold the same text', agents: 'No agent has changed anything here', private: 'Nothing here looks like a password or a key', trash: 'The trash is empty' };
function listHTML(x, l) {
  const v = S.ui.view, cols = shown('cols').filter(k => k !== 'where' || !(x.view || x.deep));
  if (v === 'columns' && !x.view && !x.deep) return columnsHTML(x);
  if (!l.length) {
    const f = x.q || facets(x), why = f ? ['Nothing matches these filters', '', 'unfilter', 'Clear them'] : x.view ? [VIEW_EMPTY[x.view], '', 'unfilter', 'Show the folder'] : ['This folder is empty', 'Drop files here, or make a new one.', 'newfile', 'New file'];
    return `<div class="empty">${ico(x.view ? VIEWS[x.view][1] : 'folder-open')}<b>${why[0]}</b>${why[1] ? `<p>${why[1]}</p>` : ''}<button class="btn" data-act="${why[2]}">${why[3]}</button></div>`;
  }
  const grid = v === 'grid', all = l.length, wrap = h => `<div class="${grid ? 'grid' : 'rows'}">${h}</div>`, draw = p => grid ? cell(p, x) : row(p, x, cols);
  l = l.slice(0, x.max);
  const more = all > l.length ? `<button class="more" data-act="more">Show more, ${(all - l.length).toLocaleString()} left</button>` : '';
  if (x.view === 'dups') { const g = new Map(); l.forEach(p => g.set(node(p).c, [...(g.get(node(p).c) || []), p])); return [...g.values()].map(a => `<h3 class="grp">Same content, ${a.length} times <button class="link" data-act="keepnewest" data-ps="${esc(JSON.stringify(a))}">Keep the oldest, delete the rest</button></h3>` + wrap(a.map(draw).join(''))).join('') + more; }
  const hd = grid ? '' : head(x, cols);
  if (!x.group) return hd + wrap(l.map(draw).join('')) + more;
  const g = new Map(); l.forEach(p => { const k = groupOf(p, x.group); g.has(k) ? g.get(k).push(p) : g.set(k, [p]); });
  return hd + [...g].map(([k, a]) => `<h3 class="grp">${esc(k)} <span>${a.length}</span></h3>` + wrap(a.map(draw).join(''))).join('') + more;
}
function head(x, cols) {
  const arrow = k => x.sort === k ? ico(x.desc ? 'caret-up' : 'caret-down') : '';
  return `<div class="hd"><button class="ck" data-act="all" aria-label="Select everything">${ico(x.sel.size ? 'minus-square' : 'square')}</button><button class="who" data-act="sort" data-k="name">Name${arrow('name')}</button>${cols.map(k => `<span class="c ${COLS[k][4] || ''}"><i class="rz" data-rz="${k}"></i><button data-act="sort" data-k="${k}">${COLS[k][0]}${arrow(k)}</button></span>`).join('')}<button class="ib sm" data-act="colmenu" title="Choose columns" aria-label="Choose columns">${ico('sliders-horizontal')}</button></div>`;
}
function columnsHTML(x) {
  const chain = ['']; let q = ''; for (const part of x.dir ? x.dir.split('/') : []) { q = P.join(q, part); chain.push(q); }
  const last = [...x.sel][0];
  return `<div class="cols">${chain.map((d, i) => `<div class="col" data-key="${esc(d || 'top')}" data-drop="${esc(d)}">${items({ ...newPane(d), q: i === chain.length - 1 ? x.q : '' }).slice(0, 400).map(p => { const h = heatOf(p); return `<div class="crow ${chain[i + 1] === p ? 'path' : ''} ${x.sel.has(p) ? 'sel' : ''} ${heatClass(h)}" draggable="true" data-p="${esc(p)}" ${isDir(p) ? `data-drop="${esc(p)}"` : ''}>${icon(p)}${nameCell(p, x)}${h ? '<i class="hd1"></i>' : ''}${tagDots(node(p))}${badge(p)}${isDir(p) ? ico('caret-right', 'sep') : ''}</div>`; }).join('') || '<p class="mut pad">Empty</p>'}</div>`).join('')}${last && !isDir(last) ? `<div class="col look" data-key="look">${infoHTML([last])}</div>` : ''}</div>`;
}
/** One bar for narrowing down: quick views first, then filters. */
function filterBar(x) {
  const chip = (act, k, on, i, t) => `<button class="chip ${on ? 'on' : ''}" data-act="${act}" data-k="${k}" aria-pressed="${on}">${i ? ico(i, 'li') : ''}${esc(t)}</button>`;
  const drop = (k, t, v) => `<button class="chip ${v ? 'on' : ''}" data-act="facet" data-k="${k}">${esc(v || t)}${ico(v ? 'x' : 'caret-down')}</button>`;
  return `<div class="fbar" aria-label="Views and filters">${shown('views').map(k => chip('setview', k, x.view === k, VIEWS[k][1], VIEWS[k][0])).join('')}<i class="vr"></i>${drop('kind', 'Kind', x.kind)}${drop('age', 'Changed', x.age && AGES[x.age][0])}${drop('big', 'Size', x.big && SIZES[x.big][0])}${drop('tag', 'Tag', x.tag && TAGS[x.tag])}${x.view ? '' : chip('deep', 1, x.deep, 'tree-structure', 'Subfolders')}${x.view || facets(x) || x.deep || x.q ? `<button class="chip clear" data-act="unfilter">Clear</button>` : ''}</div>`;
}
function paneHTML(x, i) {
  const l = items(x), n = x.sel.size, nar = narrow(), trash = x.view === 'trash', cols = shown('cols').filter(k => k !== 'where' || !(x.view || x.deep)), w = S.work.find(k => k.file && node(k.file));
  const acts = [['copy', 'copy', 'Copy'], ['cut', 'scissors', 'Cut'], ['moveto', 'folder-simple-dashed', 'Move to'], ['batch', 'textbox', 'Rename'], ['tagmenu', 'tag', 'Tags'], ['askabout', 'sparkle', 'Ask an agent'], ['del', 'trash', 'Delete']];
  return `<section class="pane ${i === F.on ? 'on' : ''}" data-key="pane${i}" data-pane="${i}" aria-label="${esc(dirTitle(x.dir))}" style="--cols:${cols.map(k => (F.split ? Math.min(colW(k), 100) : colW(k)) + 'px').join(' ')};--min:${cols.reduce((a, k) => a + colW(k) + 6, F.split ? 300 : 400)}px">
    ${nar ? (F.find || x.q ? `<div class="bar"><label class="filter wide1">${ico('funnel-simple')}<input id="filter-${i}" data-filter value="${esc(x.q)}" placeholder="Filter by name" aria-label="Filter by name" autocapitalize="off" spellcheck="false"></label><button class="link" data-act="grep">Inside files</button><button class="ib" data-act="nofind" aria-label="Close the filter">${ico('x')}</button></div>` : '') : `<div class="bar"><button class="ib" data-act="back" ${x.back.length || cameFrom() ? '' : 'disabled'} title="Back${cameFrom() ? ' to ' + TAB[E.from.tab][0] : ''}" aria-label="Back">${ico('arrow-left')}</button><button class="ib" data-act="fwd" ${x.fwd.length ? '' : 'disabled'} title="Forward" aria-label="Forward">${ico('arrow-right')}</button>
      <nav class="crumbs" data-act="editpath" aria-label="Path">${crumbs(x.dir)}</nav>
      <label class="filter">${ico('funnel-simple')}<input id="filter-${i}" data-filter value="${esc(x.q)}" placeholder="Filter by name" aria-label="Filter by name" autocapitalize="off" spellcheck="false"></label>
      ${F.split ? `<button class="ib" data-act="closepane" aria-label="Close this pane">${ico('x')}</button>` : ''}</div>`}
    ${filterBar(x)}
    <div class="list" role="listbox" aria-multiselectable="true" tabindex="0" data-drop="${esc(x.dir)}">${listHTML(x, l)}</div>
    ${n ? `<div class="selbar"><b>${n} selected</b><span>${fmtSize([...x.sel].reduce((a, p) => a + size(p), 0))}</span><i class="sp"></i>${trash ? `<button class="btn sm" data-act="restore">${ico('arrow-u-up-left')} Put back</button><button class="btn sm bad" data-act="forever">Delete for good</button>` : acts.map(([a, ic, t]) => `<button class="ib ${a === 'del' ? 'bad' : ''}" data-act="${a}" title="${t}" aria-label="${t}">${ico(ic)}</button>`).join('')}<button class="ib" data-act="none" aria-label="Clear the selection">${ico('x')}</button></div>`
      : `<div class="foot"><span>${plural(l.length, 'item')}${nar || x.view || x.deep ? '' : l.some(isDir) ? `, ${filesIn(x.dir).toLocaleString()} files` : ''}, ${fmtSize(x.dir && !x.view && !facets(x) && !x.q ? size(x.dir) : l.reduce((a, p) => a + size(p), 0))}</span>${F.clip ? `<button class="link" data-act="paste">Paste ${esc(count(F.clip.paths))} here</button>` : ''}<i class="sp"></i>${trash && l.length ? '<button class="link bad" data-act="emptytrash">Empty the trash</button>' : w && S.ui.marks && !S.paused ? `<button class="nowb h-work" data-act="follow" data-p="${esc(w.file)}" title="${esc(w.title)}"><i></i><span>${esc(short(w.who))} in ${esc(P.name(P.dir(w.file)))}${w.total ? `, ${w.done} of ${w.total}` : ''}</span></button>` : ''}</div>`}</section>`;
}
function drawFiles() {
  if (S.ui.tab !== 'files') return;
  const ed = !!E.path;
  $('#browse').hidden = ed; $('#edit').hidden = !ed;
  $('#browse').classList.toggle('split', F.split);
  if (!ed) {
    morph($('#panes'), F.panes.map(paneHTML).join(''));
    const r = $('#rename'); if (F.rename && r && document.activeElement !== r) { r.focus(); r.setSelectionRange(0, isDir(F.rename) ? 999 : P.stem(F.rename).length); r.scrollIntoView({ block: 'nearest' }); }
    const c = $('.pane.on .cols'); if (c && c.dataset.at !== pane().dir) { c.dataset.at = pane().dir; c.scrollLeft = c.scrollWidth; }
  }
  $$('.crumbs').forEach(c => { if (!c.querySelector('input')) c.scrollLeft = 1e4; });
  drawTools(); drawStrip(); drawSide(); drawInfo();
}
function drawTools() {
  const x = pane(), v = S.ui.view;
  const eye = `<div id="eyes-note" ${S.ui.agentEyes ? '' : 'hidden'}>${ico('robot')} You are seeing only what agents can reach. <button class="link" data-act="eyes">Show everything</button></div>`;
  if (narrow()) return morph($('#tools'), `${x.back.length || x.dir || cameFrom() ? `<button class="ib" id="t-corner" data-act="${x.back.length || cameFrom() ? 'back' : 'up'}" aria-label="Back${cameFrom() ? ' to ' + TAB[E.from.tab][0] : ''}">${ico('caret-left')}</button>` : `<button class="ib" id="t-corner" data-act="side" data-s="l" aria-label="Places">${ico('sidebar-simple')}</button>`}
    <button class="ttl" data-act="pathmenu"><b><span>${esc(dirTitle(x.dir))}</span>${ico('caret-down')}</b><small>${esc(x.dir ? P.dir(x.dir).replace(/\//g, ' › ') || 'All places' : plural(S.places.length, 'place'))}</small></button>
    <button class="ib ${F.find || x.q ? 'on' : ''}" data-act="findbar" aria-label="Filter by name">${ico('magnifying-glass')}</button><button class="ib" data-act="newmenu" aria-label="New">${ico('plus')}</button><button class="ib" data-act="foldermenu" aria-label="View and more">${ico('dots-three-circle')}</button><button class="ib" data-act="side" data-s="r" aria-label="Details">${ico('info')}</button>${eye}`);
  const B = (act, i, t, o = '') => `<button class="ib" data-act="${act}" title="${t}" aria-label="${t}" ${o}>${ico(i)}</button>`;
  morph($('#tools'), `${B('side', 'sidebar-simple', 'Places on the side', `data-s="l" aria-pressed="${sideOpen('l')}"`)}<button class="btn ink" data-act="newmenu">${ico('plus')} New</button>${B('upload', 'upload-simple', 'Bring in files from this device')}
    <span class="seg" role="group" aria-label="View">${[['list', 'list-bullets', 'List'], ['grid', 'squares-four', 'Grid'], ['columns', 'columns', 'Columns']].map(([k, i, t]) => `<button data-act="view" data-v="${k}" aria-pressed="${v === k}" title="${t}" aria-label="${t}">${ico(i)}</button>`).join('')}</span>
    ${B('sortmenu', 'sort-ascending', 'Sort and group')}${B('colmenu', 'sliders-horizontal', 'Choose what each file shows')}<i class="sp"></i>
    ${B('undo', 'arrow-u-up-left', 'Undo ' + esc(undoStack.at(-1)?.label || ''), undoStack.length ? '' : 'disabled')}${B('redo', 'arrow-u-up-right', 'Redo', redoStack.length ? '' : 'disabled')}
    ${B('split', 'square-split-horizontal', 'Two folders side by side', `aria-pressed="${F.split}"`)}${B('eyes', 'robot', 'See only what agents see', `aria-pressed="${S.ui.agentEyes}"`)}${B('foldermenu', 'dots-three-circle', 'More')}${B('side', 'info', 'Details on the side', `data-s="r" aria-pressed="${sideOpen('r')}"`)}${eye}`);
}
/** Places and folders only. With many places, find one by typing, and long lists stay folded. */
function drawSide() {
  const x = pane(), here = E.path ? P.dir(E.path) : x.dir, q = F.sideQ.trim();
  const lvl = p => { const l = LEVELS[levelOf(p)]; return `<em class="lv" title="Agents: ${l[0]}">${ico(l[1])}</em>`; };
  const item = (d, deep, tw = '', extra = '', name) => { const h = heatOf(d), pl = !d.includes('/') && placeOf(d); return `<div class="si ${here === d ? 'on' : ''} ${heatClass(h)}" style="--d:${deep}" data-key="${deep}${esc(d)}${extra}" data-drop="${esc(d)}">${tw}<button data-act="go" data-d="${esc(d)}">${ico(pl ? pl.icon : 'folder')}<span>${name || esc(P.name(d))}</span>${h ? `<i class="hd1" title="${esc(h.t)}"></i>` : ''}</button>${pl ? lvl(pl) : ''}</div>`; };
  const branch = (d, deep) => {
    const subs = kids(d).filter(p => isDir(p) && (S.ui.hidden || !P.name(p).startsWith('.'))).sort(), op = F.open.has(d), cap = F.more.has(d) ? 1e9 : 25;
    return item(d, deep, subs.length ? `<button class="tw" data-act="twist" data-d="${esc(d)}" aria-expanded="${op}" aria-label="Folders in ${esc(P.name(d))}">${ico(op ? 'caret-down' : 'caret-right')}</button>` : '<i class="tw"></i>') + (op ? subs.slice(0, cap).map(s => branch(s, deep + 1)).join('') + (subs.length > cap ? moreRow(d, subs.length - cap, deep + 1) : '') : '');
  };
  const moreRow = (k, n, deep = 0) => `<button class="moreb" style="--d:${deep}" data-act="sidemore" data-k="${esc(k)}">${n} more</button>`;
  const sec = (k, t, l, draw, cap = 12) => { if (!l.length) return ''; const shut = F.closed.has(k), all = F.more.has(k); return `<h4 data-key="h-${k}"><button data-act="sidefold" data-k="${k}" aria-expanded="${!shut}">${ico(shut ? 'caret-right' : 'caret-down')}${t}<em>${l.length}</em></button></h4>` + (shut ? '' : l.slice(0, all ? 1e9 : cap).map(draw).join('') + (l.length > cap && !all ? moreRow(k, l.length - cap) : '')); };
  let body;
  if (q) {
    const hit = Object.keys(S.nodes).filter(p => isDir(p) && !inTrash(p)).map(p => [p, fuzzy(q, p)]).filter(h => h[1]).sort((a, b) => b[1].score - a[1].score).slice(0, 40);
    body = hit.map(([p, m]) => item(p, 0, '', 'q', `${lit(P.name(p), m.at.map(i => i - (P.dir(p) ? P.dir(p).length + 1 : 0)))}${P.dir(p) ? `<small>${esc(P.dir(p))}</small>` : ''}`)).join('') || '<p class="mut pad">No place or folder has that name.</p>';
  } else {
    const l = S.places.filter(p => node(p.name)).sort((a, b) => a.name.localeCompare(b.name)), of = f => l.filter(f).map(p => p.name);
    body = sec('pins', 'Pinned', S.pins.filter(p => node(p)), p => item(p, 0, '', 'pin')) + sec('apps', 'Apps', of(p => p.about.startsWith('app.')), p => branch(p, 0)) + sec('folders', 'Picked folders', of(p => !p.about.startsWith('app.')), p => branch(p, 0));
  }
  morph($('#side'), `<div class="sh"><b>Places</b><button class="ib sm" data-act="addplace" title="Add a place" aria-label="Add a place">${ico('folder-simple-plus')}</button></div><label class="filter wide1">${ico('magnifying-glass')}<input id="sideq" value="${esc(F.sideQ)}" placeholder="Find a place or folder" aria-label="Find a place or folder" autocapitalize="off" spellcheck="false"></label><div class="sidel">${body}</div>`);
}
function infoHTML(ps) {
  if (ps.length > 1) return `<h3>${ps.length} items</h3><p class="mut">${fmtSize(ps.reduce((a, p) => a + size(p), 0))} in all</p><div class="stack">${ps.length === 2 && ps.every(isText) ? `<button class="btn" data-act="compare">${ico('git-diff')} Compare these two</button>` : ''}<button class="btn" data-act="batch">${ico('textbox')} Rename them</button><button class="btn" data-act="zip">${ico('file-zip')} Put in an archive</button></div>`;
  const p = ps[0] ?? pane().dir, byKind = l => { const by = {}; l.forEach(q => { const k = kind(q)[0]; by[k] = (by[k] || 0) + size(q); }); return by; };
  if (!p) return `<h3>All places</h3><p class="mut">${plural(live().length, 'file')}, ${fmtSize(live().reduce((a, q) => a + size(q), 0))}</p>${usage(byKind(live()))}<button class="link" data-act="map">See what takes up space</button>`;
  const n = node(p); if (!n) return '';
  const a = access(p), sec = secretsIn(p), t = isText(p), dir = n.t === 'd', ev = S.events.filter(e => isChange(e) && (P.under(e.path, p) || e.moves?.some(m => P.under(m[1], p)))), h = heatOf(p);
  const dl = [['Kind', kind(p)[0]], ['Size', fmtSize(size(p))], dir && ['Files inside', filesIn(p).toLocaleString()], ['Where', P.dir(p) || 'Top'], ['Changed', when(n.m, 1)], !dir && ['Changed by', n.by || 'You'], ['Created', when(n.k || n.m, 1)], n.o && ['Opened', when(n.o, 1)], t && ['Lines', n.c.split('\n').length - 1], t && ['Words', (n.c.match(/\S+/g) || []).length]].filter(Boolean);
  return `${dir ? '' : `<button class="look th" data-act="open" data-p="${esc(p)}" aria-label="Open">${thumb(p)}</button>`}<h3>${esc(P.name(p))}</h3>${h ? `<p class="hot-t h-${h.k}">${esc(h.t)}${h.s ? `<small>${esc(h.s)}</small>` : ''}</p>` : ''}
    <div class="tags">${Object.keys(TAGS).map(k => `<button class="dot t-${k} ${n.tags?.includes(k) ? 'on' : ''}" data-act="tag" data-t="${k}" data-p="${esc(p)}" title="${TAGS[k]}" aria-label="${TAGS[k]}" aria-pressed="${!!n.tags?.includes(k)}"></button>`).join('')}<button class="ib sm ${n.star ? 'on' : ''}" data-act="star" data-p="${esc(p)}" title="Star" aria-label="Star">${ico('star')}</button></div>
    <dl>${dl.map(([k, v]) => `<dt>${k}</dt><dd>${esc(v)}</dd>`).join('')}${dir ? '' : `<dt>SHA-256</dt><dd><button class="link" data-act="sha" data-p="${esc(p)}">Work out</button></dd>`}</dl>
    ${dir ? usage(byKind(tree(p).filter(q => !isDir(q)))) + `<button class="link" data-act="map" data-d="${esc(p)}">See what takes up space</button>` : ''}
    <h4>Agents</h4><p class="acc ${a.ok ? (a.write ? 'w' : 'r') : 'no'}">${ico(a.ok ? (a.write ? 'pencil-simple' : 'eye') : 'shield-slash')} ${esc(a.text)}</p>${sec.length ? `<p class="acc no">${ico('eye-slash')} ${plural(sec.length, 'private value')} hidden from them</p>` : ''}${placeOf(p) ? `<button class="link" data-act="rules" data-p="${esc(p)}">Change the rules</button>` : ''}
    ${ev.length ? `<h4>What they did here</h4>${ev.slice(-4).reverse().map(e => `<button class="ver" data-act="revent" data-id="${e.id}">${ico(KIND[e.kind][1])}<span>${KIND[e.kind][0]}${dir ? ' ' + esc(P.name(e.path)) : ''}</span><small>${esc(short(e.who))}, ${STATE[e.st][0].toLowerCase()}, ${when(e.at)}</small></button>`).join('')}<button class="link" data-act="rpath" data-p="${esc(p)}">${ev.length > 4 ? `All ${ev.length} in Review` : 'See in Review'}</button>` : ''}
    ${n.h?.length ? `<h4>Versions</h4>${n.h.slice(-4).reverse().map((v, i) => `<button class="ver" data-act="history" data-p="${esc(p)}" data-i="${n.h.length - 1 - i}">${ico(v.by === 'You' ? 'user' : 'robot')}<span>Before a change by ${esc(v.by)}</span><small>${when(v.at)}</small></button>`).join('')}` : ''}`;
}
function usage(by) {
  const all = Object.values(by).reduce((a, b) => a + b, 0) || 1, l = Object.entries(by).sort((a, b) => b[1] - a[1]);
  if (!l.length) return '';
  return `<div class="use">${l.map(([k, v], i) => `<i style="flex:${Math.max(v / all, .012)};--n:${Math.min(i, 5)}"></i>`).join('')}</div><ul class="key">${l.slice(0, 6).map(([k, v], i) => `<li><i style="--n:${i}"></i>${esc(k)}<span>${fmtSize(v)}</span></li>`).join('')}</ul>`;
}
function drawInfo() { morph($('#info'), `<div class="infop">${infoHTML(E.path ? [E.path] : [...pane().sel])}</div>`); }

// ---------- Doing things
const picked = el => { const p = el?.dataset?.p; return p && !pane().sel.has(p) ? [p] : pane().sel.size ? [...pane().sel] : p ? [p] : []; };
const target = () => pane().dir || 'Daybook';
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
  if (E.from) E.from.at = f(E.from.at);
  S.pins = S.pins.map(f); S.recent = S.recent.map(f);
  E.tabs.forEach(t => { const q = f(t.p); if (q !== t.p) { if (E.path === t.p) E.path = q; t.p = q; } });
}

const ACT = {
  go: el => go(el.dataset.d), open: el => openPath(el.dataset.p),
  back: () => { const x = pane(); if (cameFrom()) return hopBack(); if (x.back.length) { x.fwd.push(x.dir); const d = x.back.pop(); go(d, true); } }, fwd: () => { const x = pane(); if (x.fwd.length) { x.back.push(x.dir); go(x.fwd.pop(), true); } },
  up: () => { const d = pane().dir; if (d) go(P.dir(d), true); },
  tick: (el) => { const s = pane().sel, p = el.dataset.p; s.has(p) ? s.delete(p) : s.add(p); F.anchor = p; drawFiles(); },
  all: () => { const x = pane(); x.sel = x.sel.size ? new Set() : new Set(items(x)); drawFiles(); }, none: () => { pane().sel.clear(); drawFiles(); },
  sort: el => { const x = pane(); if (x.sort === el.dataset.k) x.desc = !x.desc; else { x.sort = el.dataset.k; x.desc = false; } x.max = PAGE; drawFiles(); },
  view: el => { S.ui.view = el.dataset.v; persist(); drawFiles(); }, unfilter: () => { clearFilters(); drawFiles(); }, setview: el => setView(el.dataset.k), deep: () => { const x = pane(); x.deep = !x.deep; x.max = PAGE; drawFiles(); }, more: () => { pane().max += PAGE * 2; drawFiles(); },
  facet: el => {
    const x = pane(), k = el.dataset.k; if (x[k]) { x[k] = ''; return drawFiles(); }
    const l = items(x, true), n = f => l.filter(f).length, set = v => () => { x[k] = v; x.max = PAGE; drawFiles(); };
    const opts = k === 'kind' ? [...new Set(l.map(q => kind(q)[0]))].sort().map(t => ({ t, n: n(q => kind(q)[0] === t), f: set(t) })) : k === 'tag' ? Object.entries(TAGS).map(([v, t]) => ({ t, dot: v, n: n(q => S.nodes[q].tags?.includes(v)), f: set(v) })) : Object.entries(k === 'age' ? AGES : SIZES).map(([v, [t]]) => ({ t, n: items({ ...x, [k]: v }).length, f: set(v) }));
    menu(el, opts.length ? opts.map(o => ({ ...o, k: o.n.toLocaleString() })) : [{ h: 'Nothing to pick from here' }]);
  },
  colmenu: el => menu(el, [{ h: 'Show for every file' }, ...[...shown('cols'), ...hiddenOf('cols')].map(k => ({ t: COLS[k][0], on: shown('cols').includes(k), keep: 1, f: () => { toggleShown('cols', k); drawFiles(); ACT.colmenu(el); } })), '-', { t: 'Order, widths and more', i: 'gear-six', f: () => openPrefs('files') }]),
  pathmenu: el => { const parts = pane().dir ? pane().dir.split('/') : [], up = parts.map((_, i) => parts.slice(0, i + 1).join('/')).reverse(); menu(el, [...up.map(d => ({ t: P.name(d), i: d.includes('/') ? 'folder' : placeOf(d)?.icon || 'folder', on: d === pane().dir, f: () => go(d) })), { t: 'All places', i: 'house-simple', on: !pane().dir, f: () => go('') }, '-', { t: 'Find a place or folder', i: 'sidebar-simple', f: () => openSide('l') }]); },
  findbar: () => { F.find = !F.find; if (!F.find) pane().q = ''; drawFiles(); $('.pane.on [data-filter]')?.focus(); }, nofind: () => { F.find = false; pane().q = ''; drawFiles(); }, grep: () => searchPanel(pane().q), follow: el => reveal(el.dataset.p),
  sidefold: el => { const k = el.dataset.k; F.closed.has(k) ? F.closed.delete(k) : F.closed.add(k); drawSide(); }, sidemore: el => { F.more.add(el.dataset.k); drawSide(); },
  split: () => { F.split = !F.split; if (F.split) { F.panes = [F.panes[0], newPane(F.panes[0].dir)]; F.on = 1; } else { F.panes = [pane()]; F.on = 0; } drawFiles(); },
  closepane: el => { const i = +el.closest('.pane').dataset.pane; F.panes.splice(i, 1); F.on = 0; F.split = false; drawFiles(); },
  eyes: () => { S.ui.agentEyes = !S.ui.agentEyes; persist(); drawFiles(); E.path && drawEditor(); },
  twist: el => { const d = el.dataset.d; F.open.has(d) ? F.open.delete(d) : F.open.add(d); drawSide(); },
  undo: () => { const t = undo(); t?.clash ? toast(`${P.name(t.clash)} changed since. Undo that in Review first`, { label: 'Show', fn: () => reviewPath(t.clash) }) : toast(t ? (t.flip ? t.label.replace(/^Undo/, 'Put back') : `Undid: ${t.label}`) : 'Nothing to undo', t && { act: 'redo', label: 'Redo' }); }, redo: () => { const t = redo(); toast(t?.clash ? `${P.name(t.clash)} changed since` : t ? `Did again: ${t.label}` : 'Nothing to redo'); },
  newmenu: el => menu(el, [{ t: 'Folder', i: 'folder-plus', f: () => { const p = newItem(target(), 'New folder', null); F.rename = p; pane().sel = new Set([p]); drawFiles(); } }, '-', ...Object.entries(TEMPLATES).map(([t, [n, c, i]]) => ({ t, i, f: () => { const p = newItem(target(), typeof n === 'function' ? n() : n, typeof c === 'function' ? c() : c); openFile(p); } })), '-', { t: 'From this device', i: 'upload-simple', f: () => ACT.upload() }, { t: 'Add a place', i: 'folder-simple-plus', f: () => ACT.addplace() }]),
  newfile: () => openFile(newItem(target(), 'untitled.txt', '')),
  upload: () => $('#picker').click(),
  sortmenu: el => { const x = pane(); menu(el, [{ h: 'Sort by' }, ...[['name', 'Name'], ...[...shown('cols'), ...hiddenOf('cols')].slice(0, 8).map(k => [k, COLS[k][0]])].map(([k, t]) => ({ t, on: x.sort === k, k: x.sort === k ? (x.desc ? '↑' : '↓') : '', f: () => ACT.sort({ dataset: { k } }) })), '-', { h: 'Group by' }, ...[['', 'Nothing'], ['kind', 'Kind'], ['date', 'When it changed'], ['folder', 'Folder'], ['by', 'Who changed it'], ['tag', 'Tag']].map(([k, t]) => ({ t, on: x.group === k, f: () => { x.group = k; drawFiles(); } }))]); },
  foldermenu: el => {
    const flip = (k, t) => ({ t, on: S.ui[k], f: () => { S.ui[k] = !S.ui[k]; drawFiles(); persist(); } }), nar = narrow();
    menu(el, [...(nar ? [{ seg: [['list', 'List'], ['grid', 'Grid'], ['columns', 'Columns']], v: S.ui.view, f: v => { S.ui.view = v; persist(); drawFiles(); } }, { t: 'Sort and group', i: 'sort-ascending', f: () => ACT.sortmenu(el) }, { t: 'What each file shows', i: 'sliders-horizontal', f: () => ACT.colmenu(el) }, { t: 'Select', i: 'check-square', f: () => { pane().sel = new Set(items().slice(0, 1)); drawFiles(); } }, '-', undoStack.length && { t: 'Undo ' + undoStack.at(-1).label.toLowerCase(), i: 'arrow-u-up-left', f: () => ACT.undo() }, redoStack.length && { t: 'Redo', i: 'arrow-u-up-right', f: () => ACT.redo() }] : []),
      { t: 'Search inside files', i: 'magnifying-glass', k: '⇧⌘F', f: () => searchPanel() }, { t: 'Rename many', i: 'textbox', f: () => { if (!pane().sel.size) pane().sel = new Set(items().filter(p => !isDir(p))); batchPanel(); } }, { t: 'What takes up space', i: 'treasure-chest', f: () => mapPanel(pane().dir) }, !nar && { t: 'Go to a path', i: 'path', k: '⌘L', f: () => pathEdit() }, '-',
      { t: 'See only what agents see', on: S.ui.agentEyes, f: () => ACT.eyes() }, flip('hidden', 'Hidden files'), flip('zebra', 'Shade every other row'), '-',
      pane().dir && { t: pinned(pane().dir) ? 'Unpin this folder' : 'Pin this folder', i: 'push-pin', f: () => pin(pane().dir) }, pane().dir && { t: 'What agents did here', i: 'list-checks', f: () => reviewPath(pane().dir) }, { t: 'Files settings', i: 'gear-six', f: () => openPrefs('files') }]);
  },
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
  moveto: el => movePanel(picked(el)), batch: () => batchPanel(), zip: () => zipUp([...pane().sel]), compare: () => { const [a, b] = [...pane().sel]; comparePanel(a, b); }, map: el => { if (narrow()) closeSide(); mapPanel(el?.dataset?.d || ''); }, editpath: (el, ev) => { if (ev.target === el) pathEdit(); },
  sha: async el => { const s = await sha(el.dataset.p); el.outerHTML = `<code class="sha">${s}</code>`; },
  askabout: el => { const ps = picked(el); askAbout(ps); }
};
const refreshInfo = () => { if (PANEL.kind === 'info') infoPanel(PANEL.arg); };
/** Moves something across the bar between shown and not shown. */
function toggleShown(list, k) {
  const l = S.ui[list], was = l.indexOf(k) < l.indexOf('|');
  l.splice(l.indexOf(k), 1);
  l.splice(l.indexOf('|') + (was ? 1 : 0), 0, k);
  persist();
}
const pinned = d => S.pins.includes(d);
function pin(d) { if (!d) return toast('Open a folder first'); S.pins = pinned(d) ? S.pins.filter(x => x !== d) : [...S.pins, d]; persist(); drawSide(); toast(pinned(d) ? `Pinned ${P.name(d)}` : `Unpinned ${P.name(d)}`); }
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
    { t: 'Block agents from ' + (one ? 'this' : 'these'), i: 'shield-slash', f: () => { ps.forEach(p => { const pl = placeOf(p), r = P.rel(p); if (pl && r && !pl.deny.includes(r)) pl.deny.push(r); else if (pl && !r) pl.perm = 'off'; }); persist(); bus('rules'); toast(`Agents can no longer reach ${count(ps)}`); } },
    one && placeOf(one) && { t: 'What agents did here', i: 'list-checks', f: () => reviewPath(one) },
    { t: 'Delete', i: 'trash', k: '⌫', bad: 1, f: () => { pane().sel = new Set(ps); ACT.del(); } }]);
}
function duplicate(ps) { const out = []; tx('Duplicate ' + count(ps), () => ps.forEach(p => { const e = P.ext(p), q = free(isDir(p) || !e ? p + ' copy' : P.join(P.dir(p), P.stem(p) + ' copy.' + e)); rekey(p, q, true); out.push(q); })); pane().sel = new Set(out); drawFiles(); say(`Duplicated ${count(ps)}`); }
function pathEdit() {
  const c = $('.pane.on .crumbs'); if (!c) return;
  c.innerHTML = `<input id="pathbox" value="${esc(pane().dir)}" list="allpaths" aria-label="Path" autocapitalize="off" spellcheck="false"><datalist id="allpaths">${Object.keys(S.nodes).filter(p => !inTrash(p)).map(p => `<option value="${esc(p)}">`).join('')}</datalist>`;
  const i = $('#pathbox'); i.focus(); i.select();
  i.onkeydown = e => { e.stopPropagation(); if (e.key === 'Escape') drawFiles(); if (e.key === 'Enter') { const v = i.value.trim().replace(/^\/|\/$/g, ''); if (v && !node(v)) return toast(`There is no ${v}`); openPath(v); } };
  i.onblur = () => { $('#panes').html_ = null; c.innerHTML = ''; drawFiles(); };
}

// ---------- Panels
function lookPanel(p) { panel('look', P.name(p), `<div class="quick">${viewerHTML(p)}</div><div class="stack"><button class="btn ink" data-act="open" data-p="${esc(p)}">Open</button></div>`, p); }
function infoPanel(ps) { if (S.ui.tab === 'files' && (ps.length || !pane().sel.size)) { if (ps.length) pane().sel = new Set(ps); drawFiles(); return openSide('r'); } panel('info', ps.length > 1 ? plural(ps.length, 'item') : 'Details', `<div class="infop">${infoHTML(ps)}</div>`, ps); }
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
  dir ??= pane().dir;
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
