// What agents may do: the rules decide, you approve, everything can be taken back. No drawing here.
const MODES = {
  manual: ['Manual', 'Asks before every change'],
  edits: ['Accept edits', 'Saves edits, asks before new files and moves'],
  plan: ['Plan', 'Reads only, then writes a plan'],
  auto: ['Auto', 'Asks only when a rule says so'],
};
const wait = ms => new Promise(r => setTimeout(r, matchMedia('(prefers-reduced-motion: reduce)').matches ? Math.min(ms, 60) : ms));

/** An agent wants a change. It happens now, waits in Review, or is refused. */
function propose(x, mode) {
  const c = S.computers.find(k => x.who === `${k.client} on ${k.name}` || (k.linux && x.who === k.client + ' in Linux'));
  mode ??= c ? c.mode : S.mode;
  const p = x.moves?.[0]?.[0] ?? x.path, paths = x.moves ? x.moves.flat() : [x.path], pl = placeOf(p);
  const stop = (path, code, err) => { log(x.who, x.kind, path, code, x.run); return { err }; };
  if (S.paused) return stop(p, 'BRIDGE_PAUSED', 'BRIDGE_PAUSED: File access is paused.');
  const no = paths.find(q => !access(q).ok);
  if (no) return stop(no, 'PATH_EXCLUDED', `The rules for ${P.place(no)} do not let agents reach ${P.rel(no) || no}: ${access(no).text.toLowerCase()}.`);
  if (x.kind !== 'handover' && pl.perm !== 'write') return stop(p, 'READ_ONLY', `${pl.name} is read only for agents.`);
  if (x.kind === 'delete' && !pl.del) return stop(p, 'DELETE_OFF', `Deleting is turned off for ${pl.name}.`);
  if (mode === 'plan') return { plan: true };
  const why = [];
  if (pl.ask && x.kind !== 'handover') why.push('This place always asks'); else if (mode === 'manual') why.push('Manual mode asks for every change');
  if (x.kind === 'delete') why.push('Deleting always asks');
  if (x.kind === 'create' && mode !== 'auto') why.push('This creates a new file');
  if (x.kind === 'move' && mode !== 'auto') why.push('This moves or renames something');
  if (x.moves?.length > S.ui.askOver) why.push(`More than ${S.ui.askOver} files change at once`);
  if (x.kind === 'handover') why.push(secretsIn(x.path).length ? 'Linux would get passwords or other private values unhidden' : 'File-Bridge cannot check this kind of file for private values');
  const e = tally({ ...x, path: x.path ?? p, why });
  if (why.length) return { ask: addEvent({ ...e, st: 'wait' }) };
  const bad = apply(e);
  return bad ? { err: bad } : { done: addEvent(e) };
}
/** Lines added and removed, kept on the entry so long lists need not work them out. */
function tally(e) {
  if (e.kind === 'edit' || e.kind === 'create') [e.add, e.del] = counts(diff(e.kind === 'create' ? '' : e.before, e.after));
  if (e.kind === 'create') { e.del = 0; e.add = Math.max(0, e.add - (e.after.endsWith('\n') ? 1 : 0)); }
  return e;
}
/** Carries out a change. `skip` holds the parts of an edit that were left out. Returns why not, if not. */
function apply(e, skip) {
  const n = node(e.path), name = P.name(e.path);
  if (e.kind === 'edit') {
    if (!n) return `${name} is no longer there.`;
    if (n.c !== e.before) return `${name} changed since it was read, so nothing was saved.`;
    if (skip?.size) { e.after = patched(diff(e.before, e.after), skip); tally(e); }
    tx('Edit ' + name, () => write(e.path, e.after, e.who), e.who);
  } else if (e.kind === 'create') {
    if (n) return `${name} already exists.`;
    tx('Create ' + name, () => write(e.path, e.after, e.who), e.who);
  } else if (e.kind === 'move') {
    if (e.moves.some(([a, b]) => !node(a) || node(b))) return 'Something changed since, so nothing was moved.';
    tx('Move ' + name, () => e.moves.forEach(([a, b]) => { mkdirs(P.dir(b)); rekey(a, b); }), e.who);
    e.moves.forEach(([a, b]) => moved(a, b));
  } else if (e.kind === 'delete') {
    if (!n) return `${name} is already gone.`;
    e.gone = clone(n);
    tx('Delete ' + name, () => put(e.path, null), e.who);
  } else if (e.kind === 'handover') {
    if (!n) return `${name} is no longer there.`;
    tx('Give Linux ' + name, () => rekey(e.path, free('Linux/' + name), true), e.who);
  }
  e.st = 'done';
}

let faceAt = 0;
/** Face ID, unless it was checked within the time chosen in Settings. */
function sure(why, then) {
  if (S.ui.face && Date.now() - faceAt < S.ui.face * 6e4) return then();
  face(why, () => { faceAt = Date.now(); then(); });
}
const SKIP = {}, NOTE = {};
function approve(ids, then) {
  sure(ids.length > 1 ? `Approve ${ids.length} changes` : 'Approve', () => {
    const bad = [], good = [];
    for (const id of ids) {
      const e = S.events.find(x => x.id === id && x.st === 'wait');
      if (!e) continue;
      const w = apply(e, new Set(SKIP[id] || []));
      e.at = Date.now();
      if (w) { bad.push(w); e.st = 'declined'; e.failed = w; } else good.push(e);
    }
    S.events.sort((a, b) => a.at - b.at);
    settled();
    toast(bad[0] ? bad[0] + (bad.length > 1 ? ` And ${bad.length - 1} more like it.` : '') : good.length > 1 ? `Saved ${good.length} changes` : 'Approved and saved', good.length && { label: 'Undo', fn: () => undoEvents(good) });
    then?.();
  });
}
function decline(ids, note) {
  const l = S.events.filter(e => ids.includes(e.id) && e.st === 'wait');
  l.forEach(e => { e.st = 'declined'; e.answer = note || undefined; });
  settled();
  toast(note ? `Declined. ${short(l[0]?.who)} got your note` : l.length > 1 ? `Declined ${l.length} changes` : 'Declined. Nothing changed', { label: 'Bring back', fn: () => { l.forEach(e => (e.st = 'wait')); settled(); } });
}
function settled() { touchEvents(); persist(); bus('review'); }

/** Why an entry cannot be undone now, or null. */
function stuck(e) {
  if (e.st !== 'done') return 'Nothing to undo';
  if (e.kind === 'handover') return 'Linux already has its copy';
  if (e.kind === 'edit' || e.kind === 'create') return !node(e.path) ? `${P.name(e.path)} is no longer there` : node(e.path).c !== e.after ? `${P.name(e.path)} changed again since` : null;
  if (e.kind === 'move') return e.moves.some(([a, b]) => !node(b) || node(a)) ? 'Some of these files moved again since' : null;
  if (e.kind === 'delete') return node(e.path) ? `There is a new ${P.name(e.path)}` : e.gone ? null : 'No copy was kept';
  return 'Nothing to undo';
}
/** Takes back any of the changes, newest first, as one step that Undo can put back. */
function undoEvents(list) {
  const l = list.slice().sort((a, b) => b.at - a.at), ok = [], bad = [];
  const t = tx(l.length > 1 ? `Undo ${l.length} changes` : 'Undo a change', () => {
    for (const e of l) {
      const w = stuck(e);
      if (w) { bad.push(w); continue; }
      if (e.kind === 'edit') write(e.path, e.before);
      else if (e.kind === 'create') put(e.path, null);
      else if (e.kind === 'move') e.moves.forEach(([a, b]) => { mkdirs(P.dir(a)); rekey(b, a); });
      else if (e.kind === 'delete') { mkdirs(P.dir(e.path)); put(e.path, e.gone); }
      e.st = 'undone';
      ok.push(e);
    }
  });
  t.flip = back => { ok.forEach(e => (e.st = back ? 'done' : 'undone')); settled(); };
  settled();
  toast(ok.length ? `Undid ${ok.length > 1 ? ok.length + ' changes' : P.name(ok[0].path)}${bad.length ? `. ${bad.length} could not be: ${bad[0].toLowerCase()}` : ''}` : bad[0] || 'Nothing to undo', ok.length ? { act: 'undo', label: 'Put back' } : null);
}

// ---------- Work that goes on while you look
/** Marks a file as being worked on for a moment. */
function busy(who, title, file) {
  const w = { who, title, file };
  S.work.push(w); touchEvents(); bus('heat');
  return () => { S.work = S.work.filter(x => x !== w); touchEvents(); bus('heat'); };
}
setInterval(() => {
  if (!S || S.paused || !S.bridge || document.hidden) return;
  S.work = S.work.filter(w => w.todo || w.file);
  const w = S.work.find(x => x.todo);
  if (!w) return;
  const p = w.todo.shift(), n = node(p);
  if (n && isText(p) && access(p).write && !tab(p)?.dirty && !n.c.startsWith(w.line)) {
    const before = n.c, after = w.line + before;
    tx('Edit ' + P.name(p), () => write(p, after, w.who), w.who);
    addEvent(tally({ who: w.who, run: w.run, kind: 'edit', path: p, before, after, st: 'done' }));
  }
  w.done++; w.file = w.todo[0];
  if (!w.todo.length) S.work = S.work.filter(x => x !== w);
  const c = S.computers.find(k => w.who.endsWith(' on ' + k.name));
  if (c) c.seen = Date.now();
  touchEvents(); persist(); bus('heat');
}, 5000);

// ---------- Things a connected computer can be asked to do in this model
const swap = (p, a, b, note) => ({ kind: 'edit', path: p, before: node(p)?.c, after: node(p)?.c.replace(a, b), note });
const ASKS = [
  { t: 'Tick off the backup', x: () => node('Daybook/todo.md')?.c.includes('- [ ] Back up Fieldnotes') && [swap('Daybook/todo.md', '- [ ] Back up Fieldnotes', '- [x] Back up Fieldnotes', 'The backup finished without errors')] },
  { t: 'Read the mail settings', x: () => [{ kind: 'read', path: 'Postmark/.env' }] },
  { t: 'A third thread colour', x: () => node('Loom/src/weave.js')?.c.includes('B: "#ada8ff" }') && [swap('Loom/src/weave.js', 'B: "#ada8ff" }', 'B: "#ada8ff", C: "#f3b64c" }', 'Adds a third thread colour')] },
  { t: 'Finish the spelling in the recipes', x: () => { const l = live().filter(p => p.startsWith('Recipes/') && node(p).c?.includes('untill')).slice(0, 12); return l.length && l.map(p => swap(p, 'untill', 'until', 'One word')); } },
  { t: 'A summary of the book', x: () => [{ kind: 'create', path: free('Inkwell/Drafts/summary.md'), after: '# The Slow Harbour, in short\n\nMarta records every boat twice. One leaves that never came in, and she had already written it down.\n', note: 'You asked for a two-line summary' }] },
  { t: 'Remove the woven test files', x: () => { const l = live().filter(p => p.startsWith('Loom/patterns/')); return l.length && l.map(p => ({ kind: 'delete', path: p, note: 'The tests make their own' })); } },
];
let askAt = 0;
async function letWork(c) {
  const who = c.linux ? c.client + ' in Linux' : `${c.client} on ${c.name}`;
  if (S.paused) return toast('Agents are paused', { label: 'Resume', fn: () => pause(false) });
  if (!S.bridge) return toast('Turn the Bridge on first');
  let a, l;
  for (let i = 0; i < ASKS.length && !l; i++) { a = ASKS[askAt++ % ASKS.length]; l = a.x(); }
  if (!l) return toast('It has done everything this model knows');
  const run = runFor(who, a.t), out = [];
  for (const x of l) {
    c.seen = Date.now();
    const done = busy(who, a.t, x.path);
    await wait(l.length > 3 ? 450 : 1100);
    if (x.kind === 'read') { const ok = access(x.path).ok; log(who, 'read', x.path, ok ? 'OK' : 'PATH_EXCLUDED', run); out.push(ok ? {} : { err: 1 }); } else out.push(propose({ who, run, ...x }));
    done();
  }
  const w = out.filter(o => o.ask).length, d = out.filter(o => o.done), e = out.filter(o => o.err).length;
  toast(`${c.name}: ${a.t.toLowerCase()}. ${[d.length && `${d.length} saved`, w && `${w} waiting for you`, e && `${e} stopped by your rules`].filter(Boolean).join(', ')}`, { label: 'See it', fn: () => reviewRun(run) });
}
function pause(on) {
  S.paused = on;
  log('You', on ? 'pause' : 'resume', '');
  touchEvents(); bus('rules');
  toast(on ? 'All agents are paused' : 'Agents can work again');
}
const setRule = (n, f, text) => { const p = S.places.find(x => x.name === n); f(p); log('You', 'rule', n); S.events.at(-1).text = text; persist(); bus('rules'); };
/** The four levels a place can have. */
const LEVELS = { off: ['Off', 'prohibit', 'Agents do not know it is there'], read: ['Read', 'eye', 'Agents can look, never change'], ask: ['Ask', 'hand-palm', 'Every change waits for your yes'], write: ['Edit', 'pencil-simple', 'Agents change files, you can undo'] };
const levelOf = p => p.perm === 'write' ? (p.ask ? 'ask' : 'write') : p.perm;
function setLevel(names, k) {
  const l = S.places.filter(p => names.includes(p.name) && levelOf(p) !== k), rank = Object.keys(LEVELS);
  if (!l.length) return;
  const was = l.map(p => [p, p.perm, p.ask]), what = l.length > 1 ? `${l.length} places` : l[0].name;
  const go = () => {
    l.forEach(p => { p.perm = k === 'ask' ? 'write' : k; if (k === 'ask' || k === 'write') p.ask = k === 'ask'; log('You', 'rule', p.name); S.events.at(-1).text = LEVELS[k][0]; });
    persist(); bus('rules');
    toast(`${what}: ${LEVELS[k][0].toLowerCase()}`, { label: 'Undo', fn: () => { was.forEach(([p, a, b]) => { p.perm = a; p.ask = b; }); persist(); bus('rules'); } });
  };
  l.some(p => rank.indexOf(k) > rank.indexOf(levelOf(p))) ? sure(`Let agents do more in ${what}`, go) : go();
}
