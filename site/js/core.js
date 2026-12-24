// The engine: files with undo, rules, private values, diffs. No drawing here.
const KEY = 'file-bridge-model-1';
const $ = (s, r = document) => r.querySelector(s), $$ = (s, r = document) => [...r.querySelectorAll(s)];
const esc = s => String(s ?? '').replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
const ico = (n, c = '') => `<i class="ph ph-${n} ${c}" aria-hidden="true"></i>`;
const uid = () => Math.random().toString(36).slice(2, 9);
const clone = o => JSON.parse(JSON.stringify(o));

let S;
function load() {
  let saved = null;
  try { saved = JSON.parse(localStorage.getItem(KEY)); } catch { }
  S = saved && saved.v === SEED.v ? saved : clone(SEED);
  S.ui = Object.assign(clone(SEED.ui), S.ui);
}
let saveTimer;
function persist() {
  clearTimeout(saveTimer);
  saveTimer = setTimeout(() => { try { localStorage.setItem(KEY, JSON.stringify(S)); } catch { } }, 250);
}

// ---------- Paths
const P = {
  name: p => p.slice(p.lastIndexOf('/') + 1), dir: p => p.includes('/') ? p.slice(0, p.lastIndexOf('/')) : '',
  join: (a, b) => a ? a + '/' + b : b, ext: p => { const n = P.name(p), i = n.lastIndexOf('.'); return i > 0 ? n.slice(i + 1).toLowerCase() : ''; },
  stem: p => { const n = P.name(p), i = n.lastIndexOf('.'); return i > 0 ? n.slice(0, i) : n; },
  under: (p, d) => p === d || p.startsWith(d + '/'), place: p => p.split('/')[0], rel: p => p.split('/').slice(1).join('/')
};
const TRASH = '.Trash';
const node = p => S.nodes[p];
const isDir = p => p === '' || S.nodes[p]?.t === 'd';
const inTrash = p => P.under(p, TRASH);
function kids(dir) {
  const pre = dir ? dir + '/' : '', out = [];
  for (const p in S.nodes) if (p.startsWith(pre) && p !== dir && !p.slice(pre.length).includes('/')) out.push(p);
  return out;
}
const tree = p => Object.keys(S.nodes).filter(q => P.under(q, p));
const live = () => Object.keys(S.nodes).filter(p => !inTrash(p) && S.nodes[p].t === 'f');
const enc = new TextEncoder();
function size(p) {
  const n = node(p);
  if (!n) return 0;
  if (n.t === 'd') return tree(p).reduce((a, q) => a + (S.nodes[q].t === 'f' ? size(q) : 0), 0);
  return n.size ?? enc.encode(n.c).length;
}
const fmtSize = b => b < 1000 ? b + ' B' : b < 1e6 ? (b / 1e3).toFixed(b < 1e4 ? 1 : 0) + ' KB' : b < 1e9 ? (b / 1e6).toFixed(1) + ' MB' : (b / 1e9).toFixed(2) + ' GB';
function when(t, long) {
  const s = (Date.now() - t) / 1e3, d = new Date(t);
  if (long) return d.toLocaleString([], { dateStyle: 'medium', timeStyle: 'short' });
  if (s < 50) return 'just now';
  if (s < 3600) return Math.round(s / 60) + ' min ago';
  if (s < 86400) return Math.round(s / 3600) + ' h ago';
  return s < 7 * 86400 ? Math.round(s / 86400) + ' d ago' : d.toLocaleDateString([], { day: 'numeric', month: 'short', year: 'numeric' });
}
const KINDS = {
  md: ['Markdown', 'file-text'], txt: ['Text', 'file-text'], log: ['Text', 'file-text'], tsv: ['Table', 'table'], csv: ['Table', 'table'], json: ['JSON', 'brackets-curly'], plist: ['Property list', 'sliders-horizontal'],
  js: ['Code', 'file-code'], ts: ['Code', 'file-code'], css: ['Code', 'file-code'], html: ['Web page', 'browser'], sh: ['Script', 'terminal'], py: ['Code', 'file-code'], swift: ['Code', 'file-code'], yml: ['Code', 'file-code'],
  svg: ['Picture', 'image'], png: ['Picture', 'image'], jpg: ['Picture', 'image'], jpeg: ['Picture', 'image'], gif: ['Picture', 'image'], webp: ['Picture', 'image'], dng: ['Raw photo', 'aperture'],
  sqlite: ['Database', 'database'], zip: ['Archive', 'file-zip'], env: ['Secrets', 'key']
};
function kind(p) {
  const n = node(p);
  if (!n) return ['', 'file'];
  if (n.t === 'd') return ['Folder', 'folder'];
  return KINDS[P.name(p).startsWith('.env') ? 'env' : P.ext(p)] || (n.bin ? ['File', 'file'] : ['Text', 'file-text']);
}
const isText = p => { const n = node(p); return n?.t === 'f' && !n.bin && !n.db && !n.zip && !n.img; };
const TAGS = { red: 'To check', amber: 'Working on it', green: 'Done', blue: 'Reference', iris: 'Launch' };

// ---------- Changes. Every one goes through tx(), so every one can be undone.
let undoStack = [], redoStack = [], current = null;
function put(p, n) {
  if (current && !(p in current.before)) current.before[p] = S.nodes[p] ?? null;
  if (n) S.nodes[p] = n; else delete S.nodes[p];
  if (current) current.after[p] = n ?? null;
}
function tx(label, fn, by = 'You') {
  if (current) return fn();
  current = { label, by, at: Date.now(), before: {}, after: {} };
  try { fn(); } finally {
    const t = current; current = null;
    if (Object.keys(t.after).length) { undoStack.push(t); if (undoStack.length > 100) undoStack.shift(); redoStack = []; }
  }
  persist();
  bus('files');
  return undoStack[undoStack.length - 1];
}
function step(from, to, side) {
  const t = from.pop();
  if (!t) return null;
  for (const p in t[side]) { if (t[side][p]) S.nodes[p] = t[side][p]; else delete S.nodes[p]; }
  to.push(t);
  for (const c of S.changes) if (c.at === t.at) c.undone = side === 'before';
  persist(); bus('files');
  return t;
}
const undo = () => step(undoStack, redoStack, 'before'), redo = () => step(redoStack, undoStack, 'after');
/** Takes back one change from the list, if nothing newer touched the same files. */
function undoOne(at) {
  const i = undoStack.findIndex(t => t.at === at);
  if (i < 0) return 'That is too far back to undo.';
  const t = undoStack[i];
  if (undoStack.slice(i + 1).some(u => Object.keys(u.after).some(p => p in t.after))) return 'These files changed again since. Undo the newer changes first.';
  undoStack.splice(i, 1); undoStack.push(t); undo();
  return null;
}

function free(p) {
  if (!S.nodes[p]) return p;
  const d = P.dir(p), diry = isDir(p), stem = diry ? P.name(p) : P.stem(p), ext = diry || !P.ext(p) ? '' : '.' + P.ext(p);
  for (let i = 2; ; i++) { const q = P.join(d, `${stem} ${i}${ext}`); if (!S.nodes[q]) return q; }
}
const badName = n => !n.trim() ? 'A name is needed.' : /[\/\u0000-\u001f\u202a-\u202e\u2066-\u2069]/.test(n) ? 'A name cannot hold a slash or hidden characters.' : null;
function mkdirs(d) { if (d && !S.nodes[d]) { mkdirs(P.dir(d)); put(d, { t: 'd', m: Date.now(), k: Date.now() }); } }
function write(p, c, by = 'You', x) {
  const old = node(p), n = Object.assign({ t: 'f', k: Date.now() }, old, x, { c, m: Date.now() });
  if (old && old.c !== c) {
    const h = (old.h || []).slice(), last = h[h.length - 1];
    // Typing for a minute is one version, not sixty.
    if (!last || last.by !== by || Date.now() - last.at > 60e3) h.push({ at: Date.now(), by, c: old.c });
    n.h = h.slice(-30);
  }
  mkdirs(P.dir(p));
  put(p, n);
}
function rekey(from, to, copy) {
  for (const p of tree(from)) {
    const n = S.nodes[p], q = to + p.slice(from.length);
    if (copy) { const c = clone(n); delete c.h; c.k = Date.now(); put(q, c); } else { put(p, null); put(q, n); }
  }
}
function moveTo(paths, dir, copy, by) {
  const out = [];
  tx(`${copy ? 'Copy' : 'Move'} ${count(paths)}`, () => {
    for (const p of paths) {
      if (!node(p) || (isDir(p) && P.under(dir, p)) || (!copy && P.dir(p) === dir)) continue;
      const q = free(P.join(dir, P.name(p)));
      rekey(p, q, copy); out.push(q);
    }
  }, by);
  return out;
}
function trash(paths, by) {
  tx(`Delete ${count(paths)}`, () => {
    mkdirs(TRASH);
    for (const p of paths) {
      if (!node(p)) continue;
      const box = TRASH + '/' + uid();
      put(box, { t: 'd', m: Date.now(), from: P.dir(p) });
      rekey(p, box + '/' + P.name(p));
    }
  }, by);
}
function restore(paths) {
  tx(`Put back ${count(paths)}`, () => {
    for (const p of paths) { const box = P.dir(p), home = S.nodes[box]?.from ?? ''; mkdirs(home); rekey(p, free(P.join(home, P.name(p)))); put(box, null); }
  });
}
const count = a => a.length === 1 ? P.name(a[0]) : a.length + ' items';
const plural = (n, w) => `${n} ${w}${n === 1 ? '' : 's'}`;

// ---------- Rules: the same patterns as the app
function glob(pat, path) {
  const w = (p, s) => {
    if (!p.length) return !s.length;
    if (p[0] === '**') { if (p.length === 1) return true; for (let i = 0; i <= s.length; i++) if (w(p.slice(1), s.slice(i))) return true; return false; }
    if (!s.length) return false;
    const re = new RegExp('^' + p[0].replace(/[.+^${}()|[\]\\]/g, '\\$&').replace(/\*/g, '.*').replace(/\?/g, '.') + '$', 'i');
    return re.test(s[0]) && w(p.slice(1), s.slice(1));
  };
  return w(pat.split('/').filter(Boolean).slice(0, 12), path.split('/').filter(Boolean));
}
const placeOf = p => S.places.find(x => x.name === P.place(p));
/** What an agent may do with a path, and which rule says so. Blocking a folder blocks all it holds. */
function access(p) {
  const pl = placeOf(p), rel = P.rel(p);
  if (!pl) return { ok: false, text: 'Not in a place agents know about' };
  if (pl.perm === 'off') return { ok: false, text: `${pl.name} is off` };
  if (rel) {
    const parts = rel.split('/');
    for (let i = 1; i <= parts.length; i++) { const r = pl.deny.find(g => glob(g, parts.slice(0, i).join('/'))); if (r) return { ok: false, rule: r, text: `Blocked by ${r}` }; }
    if (!isDir(p) && !pl.allow.some(g => glob(g, rel))) return { ok: false, text: 'Not in the allowed list' };
  }
  return { ok: true, write: pl.perm === 'write', ask: pl.ask, text: pl.perm === 'write' ? (pl.ask ? 'Can read. Asks before every change' : 'Can read and change') : 'Can read only' };
}

// ---------- Private values
const luhn = s => { const d = s.replace(/\D/g, ''); let t = 0; for (let i = 0; i < d.length; i++) { let v = +d[d.length - 1 - i]; if (i % 2) { v *= 2; if (v > 9) v -= 9; } t += v; } return d.length > 12 && t % 10 === 0 && new Set(d).size > 1; };
const SECRETS = [
  ['password', /\b[\w-]*(?:password|passwd|passcode|pwd)["']?\s*[:=]\s*["']?([^\s"'<>,;]{4,})/gi],
  ['secret', /\b[\w-]*(?:secret|token|api[_-]?key|auth[_-]?key)["']?(?:\s*[:=]\s*|<\/key>\s*<string>)["']?([^\s"'<>,;]{8,})/gi],
  ['card number', /\b((?:\d[ -]?){12,18}\d)\b/g, luhn]
];
function mask(text) {
  const hits = [], seen = {};
  for (const [k, re, check] of SECRETS) for (const m of text.matchAll(re)) {
    if (check && !check(m[1])) continue;
    const at = m.index + m[0].lastIndexOf(m[1]);
    if (!hits.some(h => at < h.at + h.v.length && h.at < at + m[1].length)) hits.push({ k, v: m[1], at });
  }
  hits.sort((a, b) => a.at - b.at);
  let out = '', i = 0;
  for (const h of hits) { h.label = `⟨${h.k} ${seen[h.k] = (seen[h.k] || 0) + 1}⟩`; out += text.slice(i, h.at) + h.label; i = h.at + h.v.length; }
  return { text: out + text.slice(i), hits };
}
const secretsIn = p => { const n = node(p); return n?.db ? mask(Object.values(n.db).flatMap(t => t.rows.map(r => r.join('='))).join('\n')).hits : isText(p) ? mask(n.c).hits : []; };

// ---------- Differences, line by line
function diff(a, b) {
  const x = a.split('\n'), y = b.split('\n');
  let s = 0, e = 0;
  while (s < x.length && s < y.length && x[s] === y[s]) s++;
  while (e < x.length - s && e < y.length - s && x[x.length - 1 - e] === y[y.length - 1 - e]) e++;
  const m = x.slice(s, x.length - e), n = y.slice(s, y.length - e), mid = [];
  if (m.length * n.length > 4e6) { m.forEach(t => mid.push(['-', t])); n.forEach(t => mid.push(['+', t])); } else {
    const L = Array.from({ length: m.length + 1 }, () => new Uint32Array(n.length + 1));
    for (let i = m.length - 1; i >= 0; i--) for (let j = n.length - 1; j >= 0; j--) L[i][j] = m[i] === n[j] ? L[i + 1][j + 1] + 1 : Math.max(L[i + 1][j], L[i][j + 1]);
    let i = 0, j = 0;
    while (i < m.length || j < n.length) {
      if (i < m.length && j < n.length && m[i] === n[j]) { mid.push([' ', m[i]]); i++; j++; }
      else if (i < m.length && (j >= n.length || L[i + 1][j] >= L[i][j + 1])) mid.push(['-', m[i++]]); else mid.push(['+', n[j++]]);
    }
  }
  const all = [...x.slice(0, s).map(t => [' ', t]), ...mid, ...x.slice(x.length - e).map(t => [' ', t])];
  // Runs of changed lines are numbered, so each can be taken or left.
  let h = -1, was = ' ';
  return all.map(([k, t]) => { if (k !== ' ' && was === ' ') h++; was = k; return { k, t, h: k === ' ' ? -1 : h }; });
}
const hunks = d => d.reduce((a, l) => Math.max(a, l.h + 1), 0);
const patched = (d, skip) => d.filter(l => l.k === ' ' || (skip.has(l.h) ? l.k === '-' : l.k === '+')).map(l => l.t).join('\n');
function diffHTML(d, { skip, pick } = {}) {
  const keep = d.map((_, i) => d.slice(Math.max(0, i - 2), i + 3).some(l => l.k !== ' '));
  let out = '', gap = 0, last = -1;
  const flush = () => { if (gap) out += `<div class="dl gap"><b>⋯</b><span>${gap} unchanged</span></div>`; gap = 0; };
  d.forEach((l, i) => {
    if (i === d.length - 1 && l.k === ' ' && !l.t) return;   // only the line break that ends the file
    if (!keep[i]) { if (l.t || i < d.length - 1) gap++; return; }
    flush();
    if (pick && l.h > last) { last = l.h; out += `<button class="hunk" data-act="hunk" data-id="${pick}" data-h="${l.h}" aria-pressed="${!skip.has(l.h)}">${ico(skip.has(l.h) ? 'square' : 'check-square')} ${skip.has(l.h) ? 'Left out' : 'Included'}</button>`; }
    out += `<div class="dl ${l.k === '+' ? 'add' : l.k === '-' ? 'del' : ''} ${skip?.has(l.h) ? 'off' : ''}"><b>${l.k === '-' ? '−' : l.k}</b><span>${esc(l.t) || ' '}</span></div>`;
  });
  flush();
  return `<div class="diff">${out || '<div class="dl gap"><b></b><span>No differences</span></div>'}</div>`;
}
const counts = d => [d.filter(l => l.k === '+').length, d.filter(l => l.k === '-').length];

// ---------- Searching
function fuzzy(q, s) {
  q = q.toLowerCase(); const t = s.toLowerCase();
  let i = 0, score = 0, run = 0; const at = [];
  for (let j = 0; j < t.length && i < q.length; j++) if (t[j] === q[i]) { at.push(j); run++; score += run * 2 + (j === 0 || '/ -_.'.includes(t[j - 1]) ? 6 : 0) + (j > s.lastIndexOf('/') ? 3 : 0); i++; } else run = 0;
  return i === q.length ? { score: score - s.length * .05, at } : null;
}
const lit = (s, at) => [...s].map((c, i) => at.includes(i) ? `<mark>${esc(c)}</mark>` : esc(c)).join('');
function makeRe(q, o) {
  try { let s = o.re ? q : q.replace(/[.*+?^${}()|[\]\\]/g, '\\$&'); if (o.word) s = `\\b(?:${s})\\b`; const r = new RegExp(s, o.cs ? 'g' : 'gi'); return r.test('') ? null : (r.lastIndex = 0, r); } catch { return null; }
}
function grep(re, dir = '') {
  const out = [];
  for (const p of live()) if (isText(p) && (!dir || P.under(p, dir))) {
    const hits = [];
    node(p).c.split('\n').forEach((l, i) => { re.lastIndex = 0; const m = re.exec(l); if (m) hits.push({ n: i + 1, l, at: m.index, len: m[0].length }); });
    if (hits.length) out.push({ p, hits });
  }
  return out;
}

// ---------- Log and events
function log(who, what, path, res = 'OK') { S.log.push({ at: Date.now(), who, what, path, res }); if (S.log.length > 300) S.log.shift(); persist(); }
const subs = [];
let queued = null;
function bus(what) { if (!queued) { queued = new Set(); queueMicrotask(() => { const q = queued; queued = null; subs.forEach(f => f(q)); }); } queued.add(what); }

// ---------- A small, safe Markdown reader
function markdown(src) {
  const inline = s => esc(s).replace(/`([^`]+)`/g, '<code>$1</code>').replace(/\*\*([^*]+)\*\*/g, '<strong>$1</strong>').replace(/\*([^*\n]+)\*/g, '<em>$1</em>').replace(/~~([^~]+)~~/g, '<s>$1</s>')
    .replace(/\[([^\]]+)\]\((https?:[^)\s]+)\)/g, '<a href="$2" target="_blank" rel="noopener">$1</a>');
  const L = src.split('\n'); let out = '', i = 0;
  while (i < L.length) {
    let l = L[i], m;
    if (l.startsWith('```')) { let b = []; i++; while (i < L.length && !L[i].startsWith('```')) b.push(L[i++]); i++; out += `<pre><code>${esc(b.join('\n'))}</code></pre>`; continue; }
    if (m = l.match(/^(#{1,6})\s+(.*)/)) { out += `<h${m[1].length}>${inline(m[2])}</h${m[1].length}>`; i++; continue; }
    if (/^(-{3,}|\*{3,})$/.test(l.trim())) { out += '<hr>'; i++; continue; }
    if (l.startsWith('|') && /^\|[\s:|-]+\|?$/.test(L[i + 1] || '')) {
      const row = (r, t) => '<tr>' + r.replace(/^\||\|$/g, '').split('|').map(c => `<${t}>${inline(c.trim())}</${t}>`).join('') + '</tr>';
      out += '<div class="scroll"><table>' + row(l, 'th'); i += 2; while (L[i]?.startsWith('|')) out += row(L[i++], 'td'); out += '</table></div>'; continue;
    }
    if (l.startsWith('>')) { let b = []; while (L[i]?.startsWith('>')) b.push(L[i++].replace(/^>\s?/, '')); out += `<blockquote>${markdown(b.join('\n'))}</blockquote>`; continue; }
    if (/^\s*([-*]|\d+\.)\s/.test(l)) {
      const o = /^\s*\d/.test(l); out += o ? '<ol>' : '<ul>';
      while (i < L.length && /^\s*([-*]|\d+\.)\s/.test(L[i])) {
        const t = L[i].replace(/^\s*([-*]|\d+\.)\s/, ''), c = t.match(/^\[([ x])\]\s(.*)/i);
        out += c ? `<li class="task"><label><input type="checkbox" data-task="${i}" ${c[1] !== ' ' ? 'checked' : ''}><span>${inline(c[2])}</span></label></li>` : `<li>${inline(t)}</li>`; i++;
      }
      out += o ? '</ol>' : '</ul>'; continue;
    }
    if (!l.trim()) { i++; continue; }
    let b = []; while (i < L.length && L[i].trim() && !/^(#{1,6}\s|```|>|\||\s*([-*]|\d+\.)\s)/.test(L[i])) b.push(L[i++]);
    if (!b.length) b.push(L[i++]);
    out += `<p>${inline(b.join('\n')).replace(/\n/g, '<br>')}</p>`;
  }
  return out;
}
function parseCSV(s, sep) {
  const rows = [[]]; let c = '', q = false;
  for (let i = 0; i < s.length; i++) {
    const ch = s[i];
    if (q) { if (ch === '"') { if (s[i + 1] === '"') { c += '"'; i++; } else q = false; } else c += ch; }
    else if (ch === '"') q = true; else if (ch === sep) { rows.at(-1).push(c); c = ''; } else if (ch === '\n') { rows.at(-1).push(c); c = ''; rows.push([]); } else if (ch !== '\r') c += ch;
  }
  if (c || rows.at(-1).length) rows.at(-1).push(c); else rows.pop();
  return rows;
}
const toCSV = (r, sep) => r.map(x => x.map(c => /["\n]/.test(c) || c.includes(sep) ? '"' + c.replace(/"/g, '""') + '"' : c).join(sep)).join('\n') + '\n';
async function sha(p) {
  const n = node(p);
  try { const b = await crypto.subtle.digest('SHA-256', enc.encode(n.bin ? p + n.size : n.db ? JSON.stringify(n.db) : n.zip ? JSON.stringify(n.zip) : n.c)); return [...new Uint8Array(b)].map(x => x.toString(16).padStart(2, '0')).join(''); }
  catch { return 'Not available in this browser'; }
}
