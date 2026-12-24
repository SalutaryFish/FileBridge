// Access: what agents may open. One row per place, and for each place its folders and rules.
const A = { show: 'places', at: null, q: '', lvl: '', sort: 'name', sel: new Set(), tab: 'folders', open: new Set(), tq: '', test: '', more: new Set() };
const SORTS = { name: 'Name', files: 'Most files', used: 'Last used', level: 'What agents may do' };
let placeStats = null, statsAt = null;
/** Files, blocked files, private values and last use for every place. Kept until something changes. */
function stats1() {
  if (placeStats && statsAt === tree_ && placeStats.n === S.events.length && placeStats.r === rulesKey()) return placeStats.m;
  const m = new Map(S.places.map(p => [p.name, { files: 0, blocked: 0, priv: 0, used: 0 }]));
  for (const p of live()) { const x = m.get(P.place(p)); if (!x) continue; x.files++; if (blockedBy(p)) x.blocked++; if (secretsIn(p).length) x.priv++; }
  for (const e of S.events) { const x = m.get(place1(e)); if (x && e.who !== 'You' && e.at > x.used) { x.used = e.at; x.who = e.who; } }
  idx(); placeStats = { m, n: S.events.length, r: rulesKey() }; statsAt = tree_;
  return m;
}
const rulesKey = () => S.places.map(p => p.name + p.allow + p.deny).join();
/** The rule that blocks a path, whatever the place's level. */
function blockedBy(p) {
  const pl = placeOf(p), parts = P.rel(p).split('/');
  if (!pl || !P.rel(p)) return null;
  for (let i = 1; i <= parts.length; i++) { const r = pl.deny.find(g => glob(g, parts.slice(0, i).join('/'))); if (r) return r; }
  return !isDir(p) && !pl.allow.some(g => glob(g, P.rel(p))) ? 'not in the allowed list' : null;
}
const levelSeg = (p, full) => `<span class="seg lvl ${full ? 'full txt' : ''}" role="group" aria-label="What agents may do in ${esc(p.name)}">${Object.entries(LEVELS).map(([k, [t, i, s]]) => `<button data-act="level" data-n="${esc(p.name)}" data-k="${k}" aria-pressed="${levelOf(p) === k}" title="${t}: ${s}" class="l-${k}">${ico(i)}${full ? `<span>${t}</span>` : ''}</button>`).join('')}</span>`;

function drawAccess() {
  if (S.ui.tab !== 'access') return;
  const nar = narrow(), q = A.q.trim(), st = stats1(), n = k => S.places.filter(p => levelOf(p) === k).length, privs = live().filter(p => secretsIn(p).length);
  const path = q.includes('/') && placeOf(q) && q.length > P.place(q).length + 1;
  let l = S.places.filter(p => (!A.lvl || levelOf(p) === A.lvl) && (!q || path ? !path || p.name === P.place(q) : fuzzy(q, p.name) || p.about.toLowerCase().includes(q.toLowerCase())));
  l.sort((a, b) => (A.sort === 'files' ? st.get(b.name).files - st.get(a.name).files : A.sort === 'used' ? st.get(b.name).used - st.get(a.name).used : A.sort === 'level' ? Object.keys(LEVELS).indexOf(levelOf(b)) - Object.keys(LEVELS).indexOf(levelOf(a)) : 0) || a.name.localeCompare(b.name));
  if (!nar && !(A.show === 'places' ? S.places.some(p => p.name === A.at) : node(A.at || ''))) A.at = A.show === 'places' ? l[0]?.name : privs[0];
  const cell = (v, i, t, c = '') => nar ? (v ? `<span class="${c}">${ico(i)} ${v.toLocaleString()} ${t}</span>` : '') : `<span class="cnt ${v ? c : 'zero'}" title="${t}">${v ? v.toLocaleString() : ''}</span>`;
  const line = p => { const x = st.get(p.name), sel = A.sel.has(p.name), h = heatOf(p.name); return `<div class="ev plc ${A.at === p.name ? 'on' : ''} ${sel ? 'sel' : ''} ${heatClass(h)} ${p.perm === 'off' ? 'isoff' : ''}" data-key="p-${esc(p.name)}" data-act="oplace" data-n="${esc(p.name)}" role="option" aria-selected="${A.at === p.name}"><button class="ck" data-act="atick" data-n="${esc(p.name)}" aria-label="Select ${esc(p.name)}" aria-pressed="${sel}">${ico(sel ? 'check-square' : 'square')}</button><span class="sti">${ico(p.icon)}</span><div class="who"><span class="nm">${esc(p.name)}</span><small>${nar ? cell(x.files, 'files', x.files === 1 ? 'file' : 'files') + cell(x.blocked, 'shield-slash', 'blocked', 'c-bad') + cell(x.priv, 'eye-slash', 'private') : `<span>${esc(p.about)}</span>`}</small></div>${nar ? `<button class="pill l-${levelOf(p)}" data-act="levelmenu" data-n="${esc(p.name)}">${ico(LEVELS[levelOf(p)][1])}${LEVELS[levelOf(p)][0]}</button>` : `${cell(x.files, '', 'files')}${cell(x.blocked, '', 'blocked by a rule', 'c-bad')}${cell(x.priv, '', 'with private values')}<span class="eby">${x.used ? when(x.used) : 'never'}</span>${levelSeg(p)}`}</div>`; };
  const pline = p => { const h = secretsIn(p), b = blockedBy(p), by = {}; h.forEach(x => (by[x.k] = (by[x.k] || 0) + 1)); return `<div class="ev prv ${A.at === p ? 'on' : ''}" data-key="v-${esc(p)}" data-act="opriv" data-p="${esc(p)}" role="option" aria-selected="${A.at === p}"><span class="sti">${ico(kind(p)[1])}</span><div class="who"><span class="nm">${esc(P.name(p))}</span><small><span>${esc(P.dir(p))}</span></small></div><span class="labs">${Object.entries(by).map(([k, n]) => `<span class="lab">${k}${n > 1 ? ' ×' + n : ''}</span>`).join('')}</span><span class="stp ${b ? 's-stopped' : 's-undone'}">${b ? 'Blocked' : 'Hidden'}</span></div>`; };
  const pl = privs.filter(p => !q || fuzzy(q, p));
  morph($('#alist'), `<header class="top"><div class="ttl0"><b>Access</b><small>${S.paused ? 'All agents are paused' : `${S.places.length - n('off')} of ${S.places.length} places open to agents`}</small></div><i class="sp"></i><button class="btn sm ${S.paused ? 'ink' : ''}" data-act="pauseall">${ico(S.paused ? 'play' : 'pause')} ${S.paused ? 'Resume' : 'Pause'}</button><button class="btn sm" data-act="addplace">${ico('plus')} Place</button></header>
    <div class="rbar"><span class="seg txt" role="group" aria-label="Show"><button data-act="ashow" data-k="places" aria-pressed="${A.show === 'places'}">Places</button><button data-act="ashow" data-k="private" aria-pressed="${A.show === 'private'}">Private values<em>${privs.length}</em></button></span><label class="filter wide1">${ico('magnifying-glass')}<input id="aq" value="${esc(A.q)}" placeholder="${A.show === 'places' ? 'Find a place, or type a path to test it' : 'Find a file'}" aria-label="Find" autocapitalize="off" spellcheck="false" list="apaths"></label></div>
    ${A.show === 'places' ? `<div class="fbar">${Object.entries(LEVELS).map(([k, [t, i]]) => `<button class="chip ${A.lvl === k ? 'on' : ''}" data-act="alvl" data-k="${k}" aria-pressed="${A.lvl === k}">${ico(i, 'li')}${t} <em>${n(k)}</em></button>`).join('')}<i class="vr"></i><button class="chip" data-act="asort">${SORTS[A.sort]}${ico('caret-down')}</button></div>` : ''}
    ${path ? `<div class="verdict">${verdict(q)}</div>` : ''}
    <div class="list evs" role="listbox" aria-label="${A.show === 'places' ? 'Places' : 'Files with private values'}">${A.show === 'places' ? (nar ? '' : `<div class="ev plc hdr"><span></span><span></span><span>Place</span><span class="cnt">Files</span><span class="cnt">Blocked</span><span class="cnt">Private</span><span>Last used</span><span>Agents may</span></div>`) + (l.map(line).join('') || `<div class="empty">${ico('folder')}<b>No place matches</b></div>`) : pl.map(pline).join('') || `<div class="empty">${ico('eye-slash')}<b>Nothing looks private</b></div>`}</div>
    ${A.sel.size ? `<div class="selbar"><b>${A.sel.size} selected</b><i class="sp"></i>${Object.entries(LEVELS).map(([k, [t, i]]) => `<button class="btn sm" data-act="bulklevel" data-k="${k}">${nar ? '' : ico(i)}${t}</button>`).join('')}<button class="ib" data-act="anone" aria-label="Clear the selection">${ico('x')}</button></div>` : `<div class="foot"><span>${A.show === 'places' ? `${l.length} places, ${l.reduce((a, p) => a + st.get(p.name).files, 0).toLocaleString()} files` : 'Agents see a label in place of each value, wherever it is'}</span></div>`}`);
  const p = A.show === 'places' ? S.places.find(x => x.name === A.at) : null;
  morph($('#adetail'), `<i class="grip"></i>${p ? placeHTML(p, st.get(p.name), nar) : A.show === 'private' && node(A.at || '') ? privHTML(A.at, nar) : `<div class="empty">${ico('shield-check')}<b>Pick a place</b></div>`}`);
}
function verdict(p) {
  const a = access(p), r = a.rule;
  return `<p class="acc ${a.ok ? (a.write ? 'w' : 'r') : 'no'}">${ico(a.ok ? (a.write ? 'pencil-simple' : 'eye') : 'shield-slash')}<span><b>${esc(p)}</b> ${node(p) ? '' : '(not there yet) '}${esc(a.text)}</span>${r ? `<button class="link" data-act="unrule" data-n="${esc(P.place(p))}" data-r="${esc(r)}">Remove this rule</button>` : ''}</p>`;
}
const backBtn = nar => nar ? `<button class="ib" data-act="closeside" aria-label="Back">${ico('caret-left')}</button>` : '';
function placeHTML(p, x, nar) {
  const runs = S.events.filter(e => place1(e) === p.name && isChange(e)).length;
  return `<header class="dhead">${backBtn(nar)}<i class="sp"></i><button class="ib sm" data-act="go" data-d="${esc(p.name)}" title="Open in Files" aria-label="Open in Files">${ico('folder-open')}</button><button class="ib sm" data-act="rpath" data-p="${esc(p.name)}" title="What agents did here" aria-label="What agents did here">${ico('list-checks')}</button></header><div class="dbody">
    <div class="dt"><span class="sti s-run">${ico(p.icon)}</span><div><h2>${esc(p.name)}</h2><p class="dmeta">${esc(p.about)}<span>${plural(x.files, 'file')}</span>${runs ? `<span>${plural(runs, 'change')} by agents</span>` : ''}</p></div></div>
    ${levelSeg(p, true)}<p class="mut">${LEVELS[levelOf(p)][2]}.</p>${p.perm === 'write' ? sw('del:' + p.name, p.del, 'Agents may delete', 'Always asks first, and a copy is kept') : ''}
    <div class="seg txt full tabs2" role="tablist"><button role="tab" data-act="atab" data-t="folders" aria-pressed="${A.tab === 'folders'}">Folders</button><button role="tab" data-act="atab" data-t="rules" aria-pressed="${A.tab === 'rules'}">Rules<em>${p.deny.length + p.allow.filter(g => g !== '**').length}</em></button></div>
    ${A.tab === 'folders' ? foldersHTML(p) : rulesHTML(p)}</div>`;
}
/** The place as a tree. Blocking is one tap on the thing itself, no pattern to write. */
function foldersHTML(p) {
  const q = A.tq.trim(), nm = p.name;
  const line = (f, deep, tw) => { const r = blockedBy(f), own = r && p.deny.includes(P.rel(f)), up = r && P.dir(f) !== nm && blockedBy(P.dir(f)); return `<div class="tr ${r ? 'bl' : ''}" data-key="f-${esc(f)}" style="--d:${deep}">${tw}${icon(f)}<button class="tn" ${isDir(f) ? `data-act="atwist" data-d="${esc(f)}"` : `data-act="open" data-p="${esc(f)}"`}><span>${esc(q ? P.rel(f) : P.name(f))}</span>${isDir(f) ? `<em>${filesIn(f).toLocaleString()}</em>` : secretsIn(f).length ? `<em>${ico('eye-slash')}</em>` : ''}</button>${r && !own ? `<span class="mut" title="Blocked by ${esc(r)}">${up ? 'with its folder' : esc(r)}</span>` : `<button class="chip ${r ? 'badc' : ''}" data-act="ablock" data-p="${esc(f)}" aria-pressed="${!!r}">${r ? `${ico('shield-slash')} Blocked` : 'Block'}</button>`}</div>`; };
  const walk = (d, deep) => { const l = kids(d).sort((a, b) => isDir(b) - isDir(a) || P.name(a).localeCompare(P.name(b), undefined, { numeric: true })), cap = A.more.has(d) ? 1e9 : 60; return l.slice(0, cap).map(f => { const dir = isDir(f), op = A.open.has(f); return line(f, deep, dir ? `<button class="tw" data-act="atwist" data-d="${esc(f)}" aria-expanded="${op}" aria-label="Inside ${esc(P.name(f))}">${ico(op ? 'caret-down' : 'caret-right')}</button>` : '<i class="tw"></i>') + (dir && op ? walk(f, deep + 1) : ''); }).join('') + (l.length > cap ? `<button class="moreb" style="--d:${deep}" data-act="atmore" data-k="${esc(d)}">${l.length - cap} more</button>` : ''); };
  const hit = q ? tree(nm).slice(1).map(f => [f, fuzzy(q, P.rel(f))]).filter(h => h[1]).sort((a, b) => b[1].score - a[1].score).slice(0, 80) : null;
  return `<label class="filter wide1">${ico('magnifying-glass')}<input id="tq" value="${esc(A.tq)}" placeholder="Find in ${esc(nm)}" aria-label="Find in ${esc(nm)}" autocapitalize="off" spellcheck="false"></label><div class="treel">${hit ? hit.map(([f]) => line(f, 0, '')).join('') || '<p class="mut pad">Nothing has that name.</p>' : walk(nm, 0) || '<p class="mut pad">This place is empty.</p>'}</div>`;
}
function rulesHTML(p) {
  const files = tree(p.name).filter(f => !isDir(f)), rel = files.map(P.rel), up = r => r.split('/').map((_, i, a) => a.slice(0, i + 1).join('/')), hits = g => rel.filter(r => glob(g, r)).length, dh = g => rel.filter(r => up(r).some(x => glob(g, x))).length;
  const table = (k, t, s) => `<h4>${t}</h4>${p[k].map(g => { const n = k === 'deny' ? dh(g) : hits(g); return `<div class="rl"><code>${esc(g)}</code><em class="${n ? '' : 'zero'}">${g === '**' ? 'everything' : plural(n, 'file')}</em><button class="ib sm" data-act="unglob" data-n="${esc(p.name)}" data-k="${k}" data-g="${esc(g)}" aria-label="Remove ${esc(g)}">${ico('x')}</button></div>`; }).join('') || `<p class="mut">${s}</p>`}`;
  const v = A.test.trim(), m = v ? files.filter((_, i) => up(rel[i]).some(x => glob(v, x))) : [];
  return `${table('deny', 'Blocked', 'Nothing is blocked.')}${table('allow', 'Allowed', 'Nothing is allowed, so agents see an empty place.')}
    <h4>Add a rule</h4><form class="form" data-form="glob" data-n="${esc(p.name)}"><input class="in" id="g-new" data-glob value="${esc(A.test)}" placeholder="Drafts/** or **/*.txt" aria-label="Pattern" autocapitalize="off" spellcheck="false"><p class="mut">${v ? `Matches ${plural(m.length, 'file')}${m.length ? ': ' + m.slice(0, 3).map(f => esc(P.name(f))).join(', ') + (m.length > 3 ? ' and more' : '') : ''}.` : 'A * stands for any part of a name, ** for any folders.'}</p><div class="two eq"><button class="btn sm" value="allow">Allow</button><button class="btn sm bad" value="deny">Block</button></div></form>`;
}
function privHTML(p, nar) {
  const h = secretsIn(p), b = blockedBy(p), t = isText(p);
  return `<header class="dhead">${backBtn(nar)}<i class="sp"></i><button class="ib sm" data-act="open" data-p="${esc(p)}" title="Open the file" aria-label="Open the file">${ico('arrow-square-out')}</button></header><div class="dbody"><div class="dt"><span class="sti s-run">${ico(kind(p)[1])}</span><div><h2>${esc(P.name(p))}</h2><p class="dmeta">${esc(P.dir(p))}<span>${plural(h.length, 'private value')}</span></p></div></div><p class="acc ${b ? 'no' : 'r'}">${ico(b ? 'shield-slash' : 'eye-slash')} ${b ? `Blocked as well, by ${esc(b)}` : 'Agents can open it, with labels in place of the values'}</p>${t ? `<h4>What agents see</h4><pre class="plain box">${esc(mask(node(p).c).text.slice(0, 3000)).replace(/⟨[a-z ]+ \d+⟩/g, x => `<mark class="lab">${x}</mark>`)}</pre>` : ''}</div><footer class="act"><button class="btn grow1" data-act="ablock" data-p="${esc(p)}">${ico('shield-slash')} ${b ? 'Let agents open it' : 'Block the whole file'}</button></footer>`;
}
const sw = (k, on, t, sub) => `<label class="sw"><span>${t}${sub ? `<small>${sub}</small>` : ''}</span><input type="checkbox" role="switch" data-sw="${k}" ${on ? 'checked' : ''}><i></i></label>`;

Object.assign(ACT, {
  pauseall: () => pause(!S.paused), ashow: el => { A.show = el.dataset.k; A.q = ''; A.at = null; drawAccess(); }, alvl: el => { A.lvl = A.lvl === el.dataset.k ? '' : el.dataset.k; drawAccess(); }, asort: el => menu(el, Object.entries(SORTS).map(([k, t]) => ({ t, on: A.sort === k, f: () => { A.sort = k; drawAccess(); } }))),
  atick: el => { setIn(A.sel, el.dataset.n); drawAccess(); }, anone: () => { A.sel.clear(); drawAccess(); }, bulklevel: el => { setLevel([...A.sel], el.dataset.k); A.sel.clear(); drawAccess(); },
  level: el => setLevel([el.dataset.n], el.dataset.k), levelmenu: el => { const p = S.places.find(x => x.name === el.dataset.n); menu(el, Object.entries(LEVELS).map(([k, [t, i, s]]) => ({ t, s, i, on: levelOf(p) === k, f: () => setLevel([p.name], k) }))); },
  oplace: el => { if (A.at !== el.dataset.n) { A.tq = A.test = ''; $('#adetail .dbody')?.scrollTo(0, 0); } A.at = el.dataset.n; openSide('r'); }, opriv: el => { A.at = el.dataset.p; openSide('r'); }, atab: el => { A.tab = el.dataset.t; drawAccess(); },
  atwist: el => { setIn(A.open, el.dataset.d); drawAccess(); }, atmore: el => { A.more.add(el.dataset.k); drawAccess(); },
  ablock: el => { const f = el.dataset.p, pl = placeOf(f), r = blockedBy(f), rel = P.rel(f); if (!r) { setRule(pl.name, p => p.deny.push(rel), 'Blocked ' + rel); toast(`Agents can no longer reach ${P.name(f)}`, { label: 'Undo', fn: () => setRule(pl.name, p => (p.deny = p.deny.filter(x => x !== rel)), 'Unblocked ' + rel) }); } else sure(`Let agents reach ${P.name(f)}`, () => setRule(pl.name, p => (p.deny = p.deny.filter(x => x !== r)), 'Removed ' + r)); },
  unglob: el => { const { n, k, g } = el.dataset, f = () => setRule(n, p => (p[k] = p[k].filter(x => x !== g)), 'Removed ' + g); k === 'deny' ? sure(`Loosen the rules for ${n}`, f) : f(); }, unrule: el => sure(`Loosen the rules for ${el.dataset.n}`, () => setRule(el.dataset.n, p => (p.deny = p.deny.filter(x => x !== el.dataset.r)), 'Removed ' + el.dataset.r)),
  rules: el => { const p = el.dataset.p; closePanel(); A.show = 'places'; A.q = ''; A.at = P.place(p); A.tq = P.rel(p) && blockedBy(p) ? P.rel(p) : ''; A.tab = 'folders'; for (let d = P.dir(p); d.includes('/'); d = P.dir(d)) A.open.add(d); tabTo('access'); openSide('r'); },
  addplace: () => { panel('place', 'Add a place', `<form class="form" data-form="place"><label for="pname">Name</label><input class="in" id="pname" placeholder="Letters" maxlength="40"><p class="mut">In the app you pick a folder from Files here. New places start as “${LEVELS[S.ui.newPerm][0]}”.</p><button class="btn ink">Add it</button></form>`); if (!touch()) $('#pname').focus(); },
});
