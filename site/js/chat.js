// Chat. The agent follows a script, but what it does to the files is real, and so are the counts.
const MODELS = {
  // Dollars per million tokens: read, read again from the cache, written.
  opus: { t: 'Opus 5.5', s: 'Best for long or tricky work', in: 4, cache: .2, out: 20, ctx: 1e6 },
  sonnet: { t: 'Sonnet 5.5', s: 'Quick, for everyday edits', in: 2, cache: .1, out: 10, ctx: 1e6 },
  haiku: { t: 'Haiku 5.5', s: 'Fastest, for small questions', in: .1, cache: .01, out: .5, ctx: 1e6 },
};
const EFFORT = { low: 'Low', medium: 'Medium', high: 'High' };
const C = { draft: '', attach: [], sent: null, live: null, stop: false, q: '', more: false };
const chat = () => S.chats.find(c => c.id === S.chat) || S.chats[0];
const tok = s => Math.ceil((s || '').length / 3.6);
const fmtTok = n => n < 1000 ? String(n) : n < 1e6 ? (n / 1e3).toFixed(n < 1e4 ? 1 : 0) + 'K' : (n / 1e6).toFixed(n % 1e6 ? 1 : 0) + 'M';
const money = d => d < .005 && d > 0 ? 'under 1¢' : '$' + d.toFixed(2);
const costOf = u => { const m = MODELS[u.model || u.m] || MODELS.opus; return ((u.in - (u.cached || 0)) * m.in + (u.cached || 0) * m.cache + u.out * m.out) / 1e6; };
const BASE = 6200; // instructions and the nine tools
/** What a chat holds in the model's memory now, and what it has cost. */
function meter(c) {
  const from = c.short?.at || 0, live = c.msgs.slice(from);
  const files = live.reduce((a, m) => a + (m.tools || []).reduce((b, t) => b + (t.tok || 0), 0), 0), said = live.reduce((a, m) => a + tok(m.t), 0) + (c.short ? tok(c.short.t) : 0);
  const u = c.msgs.filter(m => m.u).map(m => m.u);
  return { files, said, used: BASE + files + said, ctx: MODELS[c.model || S.model].ctx, in: u.reduce((a, x) => a + x.in, 0), cached: u.reduce((a, x) => a + (x.cached || 0), 0), out: u.reduce((a, x) => a + x.out, 0), cost: u.reduce((a, x) => a + costOf(x), 0), ms: u.reduce((a, x) => a + x.ms, 0), n: u.length };
}
function monthCost() {
  const m = new Date(); m.setDate(1); m.setHours(0, 0, 0, 0);
  return S.usage.filter(u => u.d >= m).reduce((a, u) => a + costOf(u), 0);
}
function addUsage(u) {
  const t = S.usage.find(x => x.m === u.model && dayStart(x.d) === dayStart(Date.now()));
  if (t) { t.in += u.in; t.cached += u.cached; t.out += u.out; } else S.usage.push({ d: Date.now(), m: u.model, in: u.in, cached: u.cached, out: u.out });
}

// ---------- Drawing
function drawChat() {
  if (S.ui.tab !== 'chat') return;
  const c = chat(), m = meter(c), box = $('#msgs'), end = !box || box.scrollTop + box.clientHeight > box.scrollHeight - 90 || box.dataset.c !== c.id;
  const part = m.used / m.ctx, warn = part * 100 > S.ui.warn, nar = narrow();
  const sub = S.paused ? 'File access is paused' : C.live ? esc(C.live) : c.short ? 'Shortened, the start is a summary now' : `${plural(S.places.filter(p => p.perm !== 'off').length, 'place')} open to agents`;
  morph($('#talk'), `<header class="top"><button class="ib" data-act="side" data-s="l" aria-label="Chats" title="Chats" ${nar ? '' : `aria-pressed="${sideOpen('l')}"`}>${ico('sidebar-simple')}</button><button class="ttl" data-act="chatmenu" data-id="${c.id}"><b><span>${esc(c.title)}</span>${ico('caret-down')}</b><small>${sub}</small></button><i class="sp"></i><button class="ib nar" data-act="newchat" aria-label="New chat">${ico('note-pencil')}</button><button class="ring ${warn ? 'warn' : ''}" data-act="side" data-s="r" title="Usage" aria-label="Usage: ${fmtTok(m.used)} of ${fmtTok(m.ctx)} tokens, ${money(m.cost)}" ${nar ? '' : `aria-pressed="${sideOpen('r')}"`}><svg viewBox="0 0 24 24" aria-hidden="true"><circle cx="12" cy="12" r="9"/><circle cx="12" cy="12" r="9" pathLength="100" stroke-dasharray="${Math.max(3, part * 100).toFixed(1)} 100"/></svg><span class="wide">${money(m.cost)}</span></button></header>
    <div id="msgs" data-c="${c.id}">${c.msgs.map((x, i) => (c.short?.at === i ? '<p class="cutl"><span>Shortened here</span></p>' : '') + msg(x, i, c)).join('')}${c.short?.at === c.msgs.length ? '<p class="cutl"><span>Shortened here</span></p>' : ''}${C.live && C.at === c.id ? `<div class="live"><i class="spin"></i> ${esc(C.live)}</div>` : ''}</div>
    <div class="composer" data-key="composer"><div id="slash" hidden></div>${C.attach.length ? `<div class="chips">${C.attach.map(p => `<span class="chip on">${ico(kind(p)[1])} ${esc(P.name(p))}<button data-act="unattach" data-p="${esc(p)}" aria-label="Remove ${esc(P.name(p))}">${ico('x')}</button></span>`).join('')}</div>` : ''}
      <textarea id="say" rows="1" placeholder="Ask about your files" aria-label="Message">${esc(C.draft)}</textarea><div class="row2"><button class="ib" data-act="attach" aria-label="Add a file" title="Add a file">${ico('plus')}</button><button class="pill" data-act="modemenu">${esc(MODES[S.mode][0])}${ico('caret-down')}</button><button class="pill" data-act="modelmenu">${MODELS[c.model || S.model].t}<em>${EFFORT[S.effort]}</em>${ico('caret-down')}</button><i class="sp"></i>${C.live ? `<button class="send" data-act="stop" aria-label="Stop">${ico('stop')}</button>` : `<button class="send" data-act="send" aria-label="Send">${ico('arrow-up')}</button>`}</div></div>`);
  const b = $('#msgs'), s = $('#say');
  if (end) b.scrollTop = b.scrollHeight;
  if (document.activeElement !== s && s.value !== C.draft) s.value = C.draft;
  grow(s);
  s.oninput = () => { C.draft = s.value; grow(s); slash(); };
  s.onkeydown = e => {
    const l = $$('#slash button');
    if (l.length && !$('#slash').hidden) {
      const i = l.findIndex(x => x.classList.contains('at'));
      if (/^Arrow(Up|Down)$/.test(e.key)) { e.preventDefault(); l[i].classList.remove('at'); l[(i + (e.key === 'ArrowDown' ? 1 : -1) + l.length) % l.length].classList.add('at'); return; }
      if (e.key === 'Enter' || e.key === 'Tab') { e.preventDefault(); l[i].click(); return; }
      if (e.key === 'Escape') { e.stopPropagation(); $('#slash').hidden = true; return; }
    }
    if (e.key === '@' && /(^|\s)$/.test(s.value)) { e.preventDefault(); return ACT.attach(); }
    if (e.key === 'Enter' && !e.shiftKey && !touch()) { e.preventDefault(); ACT.send(); }
  };
  drawThreads(); drawUsage();
}
const grow = s => { s.style.height = 'auto'; s.style.height = Math.min(160, s.scrollHeight) + 'px'; };

const SLASH = [
  ['usage', 'What this chat has used', () => openSide('r')], ['compact', 'Make this chat shorter, keep a summary', () => ACT.compact()], ['new', 'Start another chat', () => ACT.newchat()],
  ['model', 'Pick a model', () => ACT.modelmenu($('[data-act=modelmenu]'))], ['mode', 'Pick what it may do without asking', () => ACT.modemenu($('[data-act=modemenu]'))], ['rename', 'Give this chat a name', () => renameChat(chat().id)], ['changes', 'What this chat changed, in Review', () => reviewRun(chatRun(chat()))],
];
function slash() {
  const v = C.draft, el = $('#slash'), l = /^\/\w*$/.test(v) ? SLASH.filter(x => x[0].startsWith(v.slice(1))) : [];
  el.hidden = !l.length;
  el.innerHTML = l.map(([k, t], i) => `<button class="opt ${i ? '' : 'at'}" data-act="slash" data-k="${k}"><b>/${k}</b><span>${t}</span></button>`).join('');
}

/** Chats stand at the side, by day, with search. */
function drawThreads() {
  const q = C.q.toLowerCase(), l = S.chats.filter(c => c.msgs.length || c.id === S.chat).filter(c => !q || c.title.toLowerCase().includes(q) || c.msgs.some(m => (m.t || '').toLowerCase().includes(q))).sort((a, b) => b.at - a.at);
  const grp = c => { if (c.pin) return 'Pinned'; const d = Math.round((dayStart(Date.now()) - dayStart(c.at)) / DAY); return d <= 0 ? 'Today' : d === 1 ? 'Yesterday' : d < 7 ? 'This week' : d < 31 ? 'This month' : 'Older'; };
  const by = new Map([['Pinned', []]]); l.forEach(c => { const g = grp(c); by.has(g) ? by.get(g).push(c) : by.set(g, [c]); });
  const waits = new Set(waiting().map(e => e.run));
  const line = c => { const w = waits.has(chatRun(c, true)), live = C.live && C.at === c.id; return `<div class="si ${c.id === S.chat ? 'on' : ''}" data-key="t-${c.id}"><button data-act="chat" data-id="${c.id}"><span>${esc(c.title)}<small class="${live ? 'c-live' : w ? 'c-wait' : ''}">${live ? esc(C.live) : w ? 'Waiting for you' : `${when(c.at)}${c.msgs.some(m => m.u) ? ', ' + money(meter(c).cost) : ''}`}</small></span></button><button class="ib sm" data-act="chatmenu" data-id="${c.id}" aria-label="More for ${esc(c.title)}">${ico('dots-three')}</button></div>`; };
  morph($('#threads'), `<i class="grip"></i><div class="sh"><b>Chats</b><button class="ib sm" data-act="newchat" title="New chat" aria-label="New chat">${ico('note-pencil')}</button></div><label class="filter wide1">${ico('magnifying-glass')}<input id="chatq" value="${esc(C.q)}" placeholder="Search chats" aria-label="Search chats" autocapitalize="off"></label><div class="sidel">${[...by].filter(([, a]) => a.length).map(([g, a]) => `<h4>${g}</h4>${a.map(line).join('')}`).join('') || '<p class="mut pad">No chat mentions that.</p>'}</div>`);
}

/** About this chat: memory, cost, limits, files. */
function drawUsage() {
  const c = chat(), m = meter(c), pc = n => (n / m.ctx * 100), run = chatRun(c, true), ev = run ? S.events.filter(e => e.run === run) : [];
  const files = new Map(); c.msgs.forEach(x => (x.tools || []).forEach(t => t.path && node(t.path) && !isDir(t.path) && files.set(t.path, 'read'))); ev.filter(isChange).forEach(e => files.set(e.moves ? e.moves[0][1] : e.path, e.st));
  const seg = [['Instructions and tools', BASE], ['Files it read', m.files], ['Messages', m.said]], spent = monthCost(), of = S.ui.budget;
  const now = new Date(), next = new Date(now.getFullYear(), now.getMonth() + 1, 1).toLocaleDateString([], { day: 'numeric', month: 'long' });
  const row = (a, b) => `<dt>${a}</dt><dd>${b}</dd>`;
  morph($('#usage'), `<i class="grip"></i><div class="sh"><b>Usage</b><button class="ib sm nar" data-act="side" data-s="r" aria-label="Close">${ico('x')}</button></div><div class="sidep">
    <h4>Memory of this chat</h4><div class="big2">${fmtTok(m.used)} <small>of ${fmtTok(m.ctx)} tokens</small></div>
    <div class="bar3" role="img" aria-label="${seg.map(([t, n]) => `${t} ${fmtTok(n)}`).join(', ')}">${seg.map(([t, n], i) => n ? `<i style="width:${Math.max(1.5, pc(n))}%;--n:${i}" title="${t}: ${fmtTok(n)}"></i>` : '').join('')}</div>
    <ul class="key">${seg.map(([t, n], i) => `<li><i style="--n:${i}"></i>${t}<span>${fmtTok(n)}</span></li>`).join('')}</ul><button class="btn sm" data-act="compact" ${c.msgs.length > 1 && !C.live ? '' : 'disabled'}>${ico('arrows-in-line-vertical')} Make it shorter</button>
    <h4>This chat</h4><dl>${row('Cost', m.n ? 'about ' + money(m.cost) : '$0.00')}${row('Read', fmtTok(m.in) + (m.cached ? `, ${Math.round(m.cached / m.in * 100)}% from cache` : ''))}${row('Written', fmtTok(m.out))}${row('Replies', m.n + (m.ms ? `, ${Math.round(m.ms / 1000)} s` : ''))}</dl>
    <h4>This month, Claude API key</h4><div class="lim ${of && spent / of * 100 > S.ui.warn ? 'warn' : ''}"><div><b>${money(spent)}</b><span>${of ? `of $${of}` : 'no limit set'}</span></div>${of ? `<div class="bar3"><i style="width:${Math.min(100, spent / of * 100)}%"></i></div><small>${Math.round(spent / of * 100)}% used. Starts over on ${next}.</small>` : ''}</div>
    <h4>Claude Code in the terminal, your plan</h4>${[['This session', 34, `Starts over in 2 h 10 min`], ['This week', 61, 'Starts over on Monday']].map(([t, n, s]) => `<div class="lim ${n > S.ui.warn ? 'warn' : ''}"><div><b>${t}</b><span>${n}%</span></div><div class="bar3"><i style="width:${n}%"></i></div><small>${s}</small></div>`).join('')}<button class="link" data-act="prefs" data-k="usage">All usage and limits</button>
    ${files.size ? `<h4>Files in this chat</h4><div class="pick">${[...files].slice(0, 12).map(([p, st]) => `<button class="opt" data-act="open" data-p="${esc(p)}" ${node(p) ? '' : 'disabled'}>${icon(node(p) ? p : 'x')}<span>${esc(P.name(p))}</span><em>${st === 'read' ? 'read' : STATE[st][0].toLowerCase()}</em></button>`).join('')}</div>${ev.some(isChange) ? `<button class="link" data-act="rrun" data-k="${run}">Changes from this chat</button>` : ''}` : ''}</div>`);
}
function msg(m, i, c) {
  const act = (a, ic, t) => `<button class="ib sm" data-act="${a}" data-i="${i}" title="${t}" aria-label="${t}">${ico(ic)}</button>`;
  if (m.me) return `<div class="mew" data-key="${c.id}-${i}"><div class="me">${esc(m.t)}${m.files?.length ? `<small>${m.files.map(f => esc(P.name(f))).join(', ')}</small>` : ''}</div><div class="mact">${act('msgcopy', 'copy', 'Copy')}${act('msgedit', 'pencil-simple', 'Change and ask again')}</div></div>`;
  const e = m.prop && S.events.find(x => x.id === m.prop), last = i === c.msgs.length - 1;
  return `<div class="bot" data-key="${c.id}-${i}">${m.think && S.ui.thinking ? `<details class="think"><summary>${ico('brain')} Thought for ${m.thinkS} s</summary><p>${esc(m.think)}</p></details>` : ''}${(m.tools || []).map(t => `<button class="tool" ${node(t.path) ? `data-act="open" data-p="${esc(t.path)}"` : 'disabled'}><i class="led ${t.bad ? 'bad' : ''}"></i><b>${esc(t.verb)}</b><span>${esc(t.path || 'places')}</span></button>`).join('')}${m.t ? `<div class="md">${markdown(m.t)}</div>` : ''}${m.files?.length ? `<div class="pick">${m.files.map(f => `<button class="opt" data-act="open" data-p="${esc(f)}" ${node(f) ? '' : 'disabled'}>${icon(node(f) ? f : 'x')}<span>${esc(P.name(f))}</span><em>${esc(P.dir(f))}</em></button>`).join('')}</div>` : ''}${e ? card(e) : ''}${m.u ? `<div class="mact">${act('msgcopy', 'copy', 'Copy')}${last ? act('msgagain', 'arrow-clockwise', 'Try again') : ''}${S.ui.tokens ? `<span>${MODELS[m.u.model].t}, ${fmtTok(m.u.in + m.u.out)} tokens, ${money(costOf(m.u))}, ${(m.u.ms / 1000).toFixed(1)} s</span>` : ''}</div>` : ''}</div>`;
}
/** A change as it shows in the chat: enough to decide on, with the rest in Review. */
function card(e) {
  const w = e.st === 'wait';
  return `<article class="card prop"><header>${stateIcon(e)}<button class="pt" data-act="revent" data-id="${e.id}"><b>${esc(titleOf(e))}</b><small>${esc(P.dir(e.path))}</small></button>${sizeOf(e)}</header>${w ? `${bodyOf(e, { split: false })}<div class="two eq"><button class="btn sm" data-act="decline" data-id="${e.id}">Decline</button><button class="btn sm ink" data-act="approve" data-id="${e.id}" ${allSkipped(e) ? 'disabled' : ''}>${ico('scan-smiley')} ${approveWord(e)}</button></div>` : ''}</article>`;
}

// ---------- The script
/** The file a sentence is about: one that was attached, one named in it, or the closest name. */
function about(q) {
  if (C.sent?.length) return C.sent[0];
  const l = live().filter(p => access(p).ok), low = q.toLowerCase().replace(/chapter two/, 'chapter-02').replace(/chapter one/, 'chapter-01');
  return l.find(p => low.includes(P.name(p).toLowerCase())) || l.find(p => P.stem(p).length > 3 && low.includes(P.stem(p).toLowerCase())) || l.find(p => { const w = P.stem(p).toLowerCase().split(/[^a-z0-9]+/).filter(x => x.length > 3); return w.length && w.every(x => low.includes(x)); });
}
function chatRun(c, look) {
  const r = Object.values(S.runs).find(x => x.chat === c.id);
  if (r || look) { if (r) r.title = c.title; return r?.id; }
  const id = runFor('Claude', c.title);
  S.runs[id].chat = c.id;
  return id;
}
async function think(q) {
  const c = chat(), who = 'Claude', run = chatRun(c), low = q.toLowerCase(), m = { t: '', tools: [] }, t0 = performance.now(), before = meter(c), model = c.model || S.model;
  c.model = model;
  const live = t => { C.live = t; C.at = c.id; drawChat(); }, halt = () => { if (C.stop) throw 'stopped'; };
  const use = async (verb, path, status, bad) => {
    live(status); const done = path && node(path) ? busy(who, c.title, path) : null; await wait(480); done?.(); halt();
    m.tools.push({ verb, path, bad, tok: verb === 'Read' && !bad && node(path) && isText(path) ? tok(node(path).c) : 40 }); log(who, verb === 'Searched' || verb === 'Looked in' ? 'search' : 'read', path || '', bad || 'OK', run);
  };
  const change = x => { const r = propose({ who, run, ...x }); if (r.ask) { m.prop = r.ask.id; return ' Have a look before I save it.'; } if (r.done) m.prop = r.done.id; return r.err ? '\n\nI could not do it. ' + r.err : r.plan ? '\n\nPlan mode is on, so I changed nothing.' : ' Saved.'; };
  C.stop = false; live('Thinking');
  let k;
  try {
    await wait({ low: 250, medium: 550, high: 1100 }[S.effort]); halt();
    m.thinkS = { low: 1, medium: 3, high: 8 }[S.effort]; m.think = `They ask: “${q.slice(0, 90)}”. I should find the right file first, read it, and change as little as I can.`;
    if (S.paused) m.t = 'File access is paused, so I cannot open anything. You can turn it back on in **Access**.';
    else if (/what (can|do) you see|list (the )?places|show me what/.test(low)) { await use('Read', '', 'Reading'); const l = S.places.filter(p => p.perm !== 'off'); m.t = `${l.length} places are open to me. The largest are:\n\n| Place | I can | Files |\n|---|---|---|\n` + l.sort((a, b) => filesIn(b.name) - filesIn(a.name)).slice(0, 12).map(p => `| ${p.name} | ${p.perm === 'read' ? 'read' : p.ask ? 'change, if you say yes' : 'read and change'} | ${filesIn(p.name)} |`).join('\n'); }
    else if (/typo|spelling|proof/.test(low)) {
      const p = about(q) || 'Inkwell/Drafts/chapter-02.md'; await use('Read', p, 'Reading ' + P.name(p)); const fix = { teh: 'the', wich: 'which', recieve: 'receive', adn: 'and', thier: 'their', untill: 'until' }; let n = 0;
      const b = node(p)?.c ?? '', a = b.replace(/\b(teh|wich|recieve|adn|thier|untill)\b/g, w => (n++, fix[w])); m.t = n ? `I found ${plural(n, 'typo')} in ${P.name(p)}.` + change({ kind: 'edit', path: p, before: b, after: a, note: `Fixes ${plural(n, 'typo')}` }) : `I read ${P.name(p)} and found no typos.`;
    } else if (k = low.match(/(?:replace|change) ["“]?(.+?)["”]? (?:with|to|by) ["“]?(.+?)["”]?(?: in (.+))?$/) || (/launch to friday/.test(low) && [0, 'Monday', 'Friday'])) {
      const [a, b] = /launch to friday/.test(low) ? ['Monday', 'Friday'] : [q.substr(low.indexOf(k[1]), k[1].length), q.substr(low.lastIndexOf(k[2]), k[2].length)]; await use('Searched', '', `Searching for “${a}”`);
      let hit = grep(makeRe(a, {})).filter(f => access(f.p).ok); if (/launch/.test(low)) hit = hit.filter(f => /launch|invite/.test(f.p)); else if (k[3]) { const p = about(k[3]); hit = hit.filter(f => f.p === p); }
      for (const f of hit.slice(0, 3)) await use('Read', f.p, 'Reading ' + P.name(f.p));
      if (!hit.length) m.t = `Nothing I can open mentions “${a}”.`; else { m.t = `“${a}” is in ${plural(hit.length, 'file')}.`; m.more = []; hit.slice(0, 6).forEach((f, i) => { const v = node(f.p).c, x = { kind: 'edit', path: f.p, before: v, after: v.replace(makeRe(a, {}), w => w[0] === w[0].toUpperCase() ? b[0].toUpperCase() + b.slice(1) : b), note: `“${a}” becomes “${b}”` }; if (!i) m.t += change(x); else { const r = propose({ who, run, ...x }); m.more.push(r.ask || r.done ? { prop: (r.ask || r.done).id } : { t: r.err }); } }); }
    } else if (/tidy|organi[sz]e|sort out|clean up/.test(low)) {
      const d = /photo/.test(low) ? 'Fieldnotes/Photos' : C.sent?.find(isDir) || Object.keys(S.nodes).filter(isDir).filter(p => p && !inTrash(p) && low.includes(P.name(p).toLowerCase())).sort((a, b) => b.length - a.length)[0] || 'Fieldnotes/Photos';
      await use('Looked in', d, 'Looking in ' + P.name(d)); const mv = kids(d).filter(p => !isDir(p)).map(p => [p, P.join(P.join(d, kind(p)[0] + 's'), P.name(p))]);
      m.t = mv.length ? `I would sort ${P.name(d)} by kind:\n\n${[...new Set(mv.map(x => P.name(P.dir(x[1]))))].map(f => `- **${f}**: ${plural(mv.filter(x => P.name(P.dir(x[1])) === f).length, 'file')}`).join('\n')}\n\n` + change({ kind: 'move', path: mv[0][0], moves: mv, note: 'Sorts the files into folders by kind' }).trim() : `${P.name(d)} is already tidy.`;
    } else if (/password|private|secret|card number/.test(low)) { await use('Searched', '', 'Searching every place'); const h = live().filter(p => access(p).ok && secretsIn(p).length); m.files = h.slice(0, 8); m.t = `${plural(h.length, 'file')} I can open ${h.length === 1 ? 'holds' : 'hold'} private values. I only see labels such as ⟨password 1⟩, never the values. Files you blocked do not show up for me at all, so check **Access**, under Private values, for the full list.`; }
    else if (k = low.match(/(?:where|find|search|which|mention)\b.*?(?:mention|for|about|with|say|the)\s+(.+?)[?.]*$/)) { const w = k[1].replace(/^(the|a|an|my)\s+/, '').replace(/[“”"]/g, ''); await use('Searched', '', `Searching for “${w}”`); const h = grep(makeRe(w, {})).filter(f => access(f.p).ok); m.files = h.slice(0, 6).map(f => f.p); m.t = h.length ? `“${w}” comes up in ${plural(h.length, 'file')}:\n\n${h.slice(0, 4).map(f => `> ${mask(f.hits[0].l).text.trim().slice(0, 140)}\n\n${P.name(f.p)}, line ${f.hits[0].n}`).join('\n\n')}` : `I found nothing about “${w}” in the files I can open.`; }
    else if (k = low.match(/(?:rename|move) (.+?) (?:to|into) (.+)/)) { const p = about(k[1]); if (!p) m.t = 'I could not tell which file you mean. Add it with @ and ask again.'; else { const raw = q.substr(low.lastIndexOf(k[2]), k[2].length).replace(/[.?!]$/, ''), d = Object.keys(S.nodes).find(x => isDir(x) && P.name(x).toLowerCase() === raw.toLowerCase()), to = d ? P.join(d, P.name(p)) : P.join(P.dir(p), P.ext(raw) ? raw : raw + '.' + P.ext(p)); await use('Looked in', P.dir(p), 'Looking'); m.t = `${P.name(p)} would become ${to}.` + change({ kind: 'move', path: p, moves: [[p, to]], note: 'You asked to ' + q }); } }
    else if (/delete|remove|get rid/.test(low)) { const p = about(q); if (!p) m.t = 'Which file? Add it with @ and ask again.'; else { await use('Read', p, 'Checking ' + P.name(p)); m.t = `${P.name(p)}, ${fmtSize(size(p))}.` + change({ kind: 'delete', path: p, note: 'You asked to delete it' }); } }
    else if (k = low.match(/(?:write|make|create|draft|start) (?:me )?(?:a |an |the )?(.+)/)) { const w = k[1].replace(/[.?!]$/, ''), title = w[0].toUpperCase() + w.slice(1), pack = /pack|walk|marsh/.test(w); live('Writing'); await wait(700); halt(); const body = pack ? `# ${title}\n\n- [ ] Binoculars, and the cloth for them\n- [ ] Waders: the path past Hide 2 is under water\n- [ ] Tide table for the day\n- [ ] Flask\n- [ ] Notebook and two pencils\n- [ ] Dry socks\n` : `# ${title}\n\n- [ ] First step\n- [ ] Second step\n\n## Notes\n\n`; m.t = `Here is your ${title.toLowerCase()}.` + change({ kind: 'create', path: free('Daybook/' + w.split(' ').slice(0, 5).join('-').replace(/[^a-z0-9-]/g, '') + '.md'), after: body, note: 'You asked for ' + w }); }
    else if (C.sent?.length || /summar|what.*about|read|explain|how/.test(low)) {
      const p = about(q); if (!p || isDir(p)) { const d = p && isDir(p) ? p : 'Daybook'; await use('Looked in', d, 'Looking in ' + P.name(d)); m.t = `${P.name(d)} holds ${plural(filesIn(d), 'file')}, ${fmtSize(size(d))}. The newest is ${P.name(flat(d).sort((a, b) => node(b).m - node(a).m)[0] || 'nothing')}.`; }
      else if (!access(p).ok) { await use('Read', p, 'Reading', 'PATH_EXCLUDED'); m.t = `I cannot open ${P.name(p)}. ${access(p).text}.`; }
      else { await use('Read', p, 'Reading ' + P.name(p)); const t = isText(p) ? mask(node(p).c).text : ''; if (!t) m.t = `${P.name(p)} is ${kind(p)[0].toLowerCase()}, ${fmtSize(size(p))}. I can see its details, but not what is in it.`; else { const hs = outline(p, t).map(x => x[1]), w = (t.match(/\S+/g) || []).length, open = (t.match(/- \[ \]/g) || []).length; m.t = `**${P.name(p)}** has ${plural(w, 'word')}${hs.length ? ` in ${plural(hs.length, 'part')}: ${hs.slice(0, 5).join(', ')}` : ''}.${open ? ` ${plural(open, 'task')} still open.` : ''}\n\n> ${t.split('\n').filter(l => l.trim() && !/^[#|\-`<{]/.test(l)).slice(0, 2).join(' ').slice(0, 220) || t.slice(0, 160)}`; } }
    } else m.t = 'This is a model of the app, so I follow a script. These work:\n\n- Fix the typos in chapter two\n- Replace “Weir House” with “The Boathouse”\n- Rename budget.csv to launch-budget.csv\n- Tidy up Research\n- Where do I mention the ledger?\n- Write a packing list for the marsh walk';
  } catch (e) { if (e !== 'stopped') throw e; m.t = m.t || 'Stopped.'; }
  const more = m.more || [], full = m.t; delete m.more; C.live = null; m.t = ''; c.msgs.push(m); c.at = Date.now();
  const w = full.split(/(?<=\s)/);
  for (let i = 0; i < w.length && !C.stop; i += 4) { m.t = w.slice(0, i + 4).join(''); C.live = 'Writing'; C.at = c.id; drawChat(); await wait(28); }
  m.t = C.stop && full !== 'Stopped.' ? (m.t.trim() || 'Stopped.') : full; C.live = null;
  const read = m.tools.reduce((a, t) => a + t.tok, 0), turns = m.tools.length + 1, n = before.used + tok(q);
  m.u = { model, in: n * turns + read, cached: before.n || turns > 1 ? Math.round(n * (turns - 1) + (before.n ? before.used : 0)) : 0, out: tok(full) + m.tools.length * 60 + { low: 40, medium: 180, high: 700 }[S.effort], ms: Math.round(performance.now() - t0) };
  addUsage(m.u);
  c.msgs.push(...more); C.sent = null; persist(); bus('review'); drawChat();
}
function askAbout(ps) { C.attach = [...new Set([...C.attach, ...ps])].slice(0, 6); if (chat().msgs.length) ACT.newchat(true); tabTo('chat'); if (!touch()) $('#say').focus(); }
function renameChat(id) { const c = S.chats.find(x => x.id === id); panel('rename', 'Name this chat', `<form class="form" data-form="chatname" data-id="${id}"><input class="in" id="cn" value="${esc(c.title)}" maxlength="80" aria-label="Name"><button class="btn ink">Save</button></form>`); $('#cn').focus(); $('#cn').select(); }

Object.assign(ACT, {
  send: () => {
    const q = C.draft.trim(); if (!q || C.live) return;
    if (/^\/\w+$/.test(q)) { const x = SLASH.find(s => s[0] === q.slice(1)); if (x) { C.draft = ''; $('#slash').hidden = true; $('#say').value = ''; return x[2](); } }
    if (S.ui.budget && monthCost() >= S.ui.budget) return toast(`This month's limit of $${S.ui.budget} is used up`, { label: `Raise it to $${S.ui.budget + 10}`, fn: () => { S.ui.budget += 10; persist(); drawChat(); } });
    const c = chat(); if (!c.msgs.length) c.title = q.length > 44 ? q.slice(0, 42) + '…' : q;
    C.sent = C.attach.slice(); c.msgs.push({ me: 1, t: q, files: C.attach }); C.attach = []; C.draft = ''; $('#say').value = ''; if (touch()) $('#say').blur();
    $('#msgs').scrollTop = 1e9; think(q);
  },
  stop: () => { C.stop = true; },
  slash: el => { C.draft = ''; $('#say').value = ''; $('#slash').hidden = true; SLASH.find(s => s[0] === el.dataset.k)[2](); },
  newchat: keep => { let c = S.chats.find(x => !x.msgs.length); if (!c) { c = { id: uid(), title: 'New chat', at: Date.now(), msgs: [] }; S.chats.push(c); } c.at = Date.now(); S.chat = c.id; if (keep !== true) C.attach = []; persist(); if (narrow()) closeSide(); drawChat(); if (!touch()) $('#say')?.focus(); },
  chat: el => { S.chat = el.dataset.id; persist(); if (narrow()) closeSide(); drawChat(); },
  chatmenu: el => {
    const c = S.chats.find(x => x.id === el.dataset.id), run = chatRun(c, true);
    menu(el, [{ t: 'Rename', i: 'textbox', f: () => renameChat(c.id) }, { t: c.pin ? 'Unpin' : 'Pin to the top', i: 'push-pin', f: () => { c.pin = c.pin ? undefined : 1; persist(); drawChat(); } }, run && { t: 'What it changed', i: 'list-checks', f: () => reviewRun(run) }, { t: 'Copy the whole chat', i: 'copy', f: () => copyText(c.msgs.map(m => (m.me ? 'You: ' : 'Claude: ') + (m.t || '')).join('\n\n')) }, '-',
      { t: 'Delete', i: 'trash', bad: 1, f: () => { const at = S.chats.indexOf(c); S.chats.splice(at, 1); if (!S.chats.length) S.chats.push({ id: uid(), title: 'New chat', at: Date.now(), msgs: [] }); if (S.chat === c.id) S.chat = S.chats.slice().sort((a, b) => b.at - a.at)[0].id; persist(); drawChat(); toast(`Deleted ${c.title}`, { label: 'Put back', fn: () => { S.chats.push(c); persist(); DRAW[S.ui.tab](); } }); } }]);
  },
  unattach: el => { C.attach = C.attach.filter(p => p !== el.dataset.p); drawChat(); }, attach: () => palette('', p => { C.attach = [...new Set([...C.attach, p])]; drawChat(); $('#say').focus(); }),
  modemenu: el => menu(el, Object.entries(MODES).map(([k, [t, s]]) => ({ t, s, on: S.mode === k, f: () => { S.mode = k; persist(); drawChat(); } }))),
  modelmenu: el => menu(el, [...Object.entries(MODELS).map(([k, x]) => ({ t: x.t, s: `${x.s}. $${x.in} in, $${x.out} out per million`, on: (chat().model || S.model) === k, f: () => { chat().model = S.model = k; persist(); drawChat(); } })), '-', { seg: Object.entries(EFFORT), v: S.effort, f: v => { S.effort = v; persist(); drawChat(); } }]),
  compact: () => { const c = chat(), was = meter(c).used, old = c.short; if (c.msgs.length < 2) return toast('There is nothing to shorten yet'); c.short = { at: c.msgs.length, t: `So far: ${c.msgs.filter(m => m.me).map(m => m.t).join('; ')}`.slice(0, 900) }; persist(); drawChat(); toast(`From ${fmtTok(was)} to ${fmtTok(meter(c).used)} tokens`, { label: 'Undo', fn: () => { c.short = old; persist(); drawChat(); } }); },
  msgcopy: el => copyText(chat().msgs[+el.dataset.i].t || ''), msgedit: el => { const c = chat(), i = +el.dataset.i, cut = c.msgs.slice(i); if (C.live) return; C.draft = cut[0].t; c.msgs = c.msgs.slice(0, i); if (c.short?.at > i) delete c.short; persist(); drawChat(); $('#say').value = C.draft; $('#say').focus(); if (cut.length > 1) toast('The replies after it are gone. File changes stay', { label: 'Bring back', fn: () => { c.msgs.push(...cut); C.draft = ''; drawChat(); } }); },
  msgagain: () => { const c = chat(); let i = c.msgs.length - 1; while (i >= 0 && !c.msgs[i].me) i--; if (i < 0 || C.live) return; const q = c.msgs[i]; c.msgs = c.msgs.slice(0, i + 1); C.sent = q.files?.slice() || null; think(q.t); },
});
