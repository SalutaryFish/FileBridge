// Makes the example big: about 40 places, a thousand files, two weeks of agents' work.
// The same on every load, so nothing here is random between visits.
(function () {
  let seed = 41;
  const rnd = () => { seed = (seed + 0x6D2B79F5) | 0; let t = Math.imul(seed ^ (seed >>> 15), 1 | seed); t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t; return ((t ^ (t >>> 14)) >>> 0) / 4294967296; };
  const int = (a, b) => a + Math.floor(rnd() * (b - a + 1)), pick = a => a[Math.floor(rnd() * a.length)], some = (a, n) => { const l = a.slice(), o = []; while (o.length < n && l.length) o.push(l.splice(Math.floor(rnd() * l.length), 1)[0]); return o; };
  const S = window.SEED, N = S.nodes, H = 36e5, now = Date.now(), ago = h => now - h * H, two = n => String(n).padStart(2, '0');
  const cap = s => s[0].toUpperCase() + s.slice(1);

  // ---------- Files
  const dir = (p, h) => { if (p && !N[p]) { dir(p.split('/').slice(0, -1).join('/'), h); N[p] = { t: 'd', m: ago(h), k: ago(h + int(200, 6000)) }; } };
  const file = (p, c, h, x) => { dir(p.split('/').slice(0, -1).join('/'), h); N[p] = Object.assign({ t: 'f', c, m: ago(h), k: ago(h + int(24, 5000)), o: rnd() < .6 ? ago(int(1, 900)) : undefined }, x); return p; };
  const deny = ['**/.env*', '**/*.pem', '**/*.key', '**/Cookies/**', '**/*-wal'];
  const place = (name, icon, about, perm, x) => S.places.push(Object.assign({ name, icon, about, perm: perm === 'ask' ? 'write' : perm, ask: perm !== 'write', del: false, allow: ['**'], deny: deny.slice() }, x));

  // Atlas: a website with a few hundred source files
  place('Atlas', 'globe-hemisphere-west', 'Picked folder', 'write', { del: true, deny: deny.concat('deploy/**') });
  const parts = ['button', 'card', 'dialog', 'drawer', 'field', 'footer', 'gallery', 'header', 'icon', 'legend', 'list', 'map', 'marker', 'menu', 'pager', 'panel', 'popover', 'route', 'scale', 'search', 'sheet', 'slider', 'table', 'tabs', 'tile', 'toast', 'toggle', 'tooltip'];
  const js = (n, w) => `import { h } from "../h.js";\n\n/** ${cap(n)}: ${w}. */\nexport function ${n}(props = {}) {\n  const { label = "${cap(n)}", open = false } = props;\n  return h("div", { class: "${n}", "data-open": open }, label);\n}\n`;
  for (const a of ['components', 'layers', 'pages']) for (const n of parts) if (a === 'components' || rnd() < .75) {
    file(`Atlas/src/${a}/${n}/${n}.js`, js(n, pick(['drawn once per view', 'keeps its own state', 'used on every page', 'loads when it is needed'])), int(60, 900));
    file(`Atlas/src/${a}/${n}/${n}.css`, `.${n} {\n  display: grid;\n  gap: ${int(4, 16)}px;\n  padding: ${int(6, 20)}px;\n  color: var(--ink);\n}\n\n.${n}[data-open="true"] {\n  background: var(--raised);\n}\n`, int(60, 900));
  }
  for (const n of ['coast', 'rivers', 'contours', 'paths', 'harbours', 'lights', 'depths', 'parishes', 'woods', 'bridges', 'mills', 'ferries']) file(`Atlas/data/${n}.json`, JSON.stringify({ layer: n, version: int(2, 9), source: 'survey-2026', features: int(120, 9000), visible: rnd() < .7 }, null, 2) + '\n', int(100, 1400));
  for (let i = 0; i < 24; i++) file(`Atlas/tiles/z${8 + i % 4}/tile-${two(i)}.png`, '', int(200, 900), { bin: 1, size: int(18e3, 240e3) });
  file('Atlas/README.md', '# Atlas\n\nA map of the coast that works without a network.\n\n- `src/components`: what you see\n- `src/layers`: what the map draws\n- `data`: the survey\n', 70);
  file('Atlas/package.json', JSON.stringify({ name: 'atlas', version: '3.2.0', type: 'module', scripts: { dev: 'node tools/dev.js', test: 'node --test' } }, null, 2) + '\n', 72);
  file('Atlas/deploy/server.key', '-----BEGIN KEY-----\nexample only\n-----END KEY-----\n', 2200); file('Atlas/deploy/hosts.txt', 'host-a.atlas.example\nhost-b.atlas.example\n', 2200);
  file('Atlas/src/h.js', 'export const h = (tag, props, ...kids) => ({ tag, props, kids });\n', 1300);

  // Darkroom: photos by day
  place('Darkroom', 'aperture', 'app.darkroom', 'ask');
  for (let d = 0; d < 22; d++) { const t = new Date(now - (d * 5 + 2) * 24 * H), day = `${t.getFullYear()}-${two(t.getMonth() + 1)}-${two(t.getDate())}`; for (let i = 0; i < int(9, 26); i++) { const n = `IMG_${4100 + d * 40 + i}`, h = d * 120 + 48 + i * .05; file(`Darkroom/2026/${day}/${n}.${rnd() < .7 ? 'jpg' : 'dng'}`, '', h, { bin: 1, size: rnd() < .7 ? int(2e6, 7e6) : int(18e6, 31e6), k: ago(h), tags: rnd() < .05 ? ['green'] : undefined }); } }
  file('Darkroom/contact-sheet.csv', 'File,Stars,Used in\n' + Array.from({ length: 40 }, (_, i) => `IMG_${4100 + i * 7}.jpg,${int(1, 5)},${pick(['', 'Almanac', 'Atlas', 'Fieldnotes'])}`).join('\n') + '\n', 40);

  // Recipes: many small notes
  place('Recipes', 'cooking-pot', 'Picked folder', 'write');
  const dish = ['Barley soup', 'Beetroot tart', 'Black bread', 'Braised leeks', 'Butter beans', 'Carrot cake', 'Celeriac mash', 'Chickpea stew', 'Cider cake', 'Damson jam', 'Fennel salad', 'Fish pie', 'Flatbread', 'Ginger biscuits', 'Green sauce', 'Hazelnut torte', 'Kedgeree', 'Lamb hotpot', 'Lemon curd', 'Lentil dal', 'Marmalade', 'Mushroom ragu', 'Mussels', 'Oat biscuits', 'Onion soup', 'Pea risotto', 'Pear crumble', 'Pickled plums', 'Plum pudding', 'Porridge', 'Potato farls', 'Quince jelly', 'Rhubarb fool', 'Roast squash', 'Rye crackers', 'Seed cake', 'Smoked haddock', 'Soda bread', 'Spiced nuts', 'Split pea soup', 'Tomato tart', 'Treacle loaf', 'Walnut pesto', 'White beans', 'Winter slaw'];
  for (const n of dish) file(`Recipes/${pick(['Baking', 'Mains', 'Soups', 'Preserves', 'Sides'])}/${n.toLowerCase().replace(/ /g, '-')}.md`, `# ${n}\n\nServes ${int(2, 8)}. About ${int(3, 18) * 5} minutes.\n\n- ${int(1, 6) * 50} g ${pick(['flour', 'butter', 'lentils', 'oats', 'sugar'])}\n- ${int(1, 4)} ${pick(['onions', 'eggs', 'lemons', 'carrots'])}\n- A pinch of salt\n\nMix, rest, and cook untill done.\n`, int(80, 3000));

  // Ledger: a table for every month
  place('Ledger', 'coins', 'app.ledger', 'ask', { deny: deny.concat('accounts/**') });
  for (let i = 0; i < 48; i++) { const y = 2026 - Math.floor(i / 12), m = 12 - i % 12; file(`Ledger/${y}/${y}-${two(m)}.csv`, 'Date,What,Amount\n' + Array.from({ length: 9 }, () => `${two(int(1, 28))}/${two(m)}/${y},${pick(['Groceries', 'Rent', 'Train', 'Phone', 'Books', 'Paper', 'Gas'])},${(rnd() * 180 + 4).toFixed(2)}`).join('\n') + '\n', i * 720 + 90); }
  file('Ledger/accounts/bank.txt', 'online banking\nuser: marta\npassword: tide-and-ledger-9\n', 900);

  // And many small ones, as a phone really has
  const small = [['Almanac', 'moon-stars'], ['Binder', 'notebook'], ['Bookmarks', 'bookmarks-simple'], ['Cartwheel', 'bicycle'], ['Clipper', 'scissors'], ['Dispatch', 'paper-plane-tilt'], ['Errands', 'check-square'], ['Gantry', 'kanban'], ['Harvest', 'plant'], ['Herbarium', 'leaf'], ['Jotter', 'note-pencil'], ['Kiln', 'fire'], ['Lantern', 'lamp'], ['Mosaic', 'squares-four'], ['Nocturne', 'music-notes'], ['Orchard', 'tree'], ['Parcel', 'package'], ['Quarry', 'cube'], ['Rolodex', 'address-book'], ['Sextant', 'compass'], ['Sketchbook', 'paint-brush'], ['Tackle', 'fish'], ['Tidepool', 'waves'], ['Umbra', 'sun-horizon'], ['Vellum', 'scroll'], ['Waypoint', 'map-pin'], ['Workshop', 'wrench'], ['Yarrow', 'flower'], ['Zephyr', 'wind']];
  const names = ['notes', 'ideas', 'inbox', 'index', 'summary', 'plan', 'log', 'list', 'draft', 'archive', 'sources', 'changes'];
  small.forEach(([n, ic], i) => {
    place(n, ic, i % 5 === 2 ? 'Picked folder' : 'app.' + n.toLowerCase(), pick(['read', 'read', 'ask', 'write', 'off']));
    for (const f of some(names, int(4, 10))) file(`${n}/${rnd() < .35 ? pick(['Archive', 'Exports', 'Shared']) + '/' : ''}${f}.${pick(['md', 'md', 'txt', 'json', 'csv'])}`, '', int(10, 2600));
    for (const p in N) if (p.startsWith(n + '/') && N[p].t === 'f') N[p].c = p.endsWith('.json') ? JSON.stringify({ app: n, saved: '2026-12-01', items: int(3, 90) }, null, 2) + '\n' : p.endsWith('.csv') ? 'Name,Value\n' + Array.from({ length: 6 }, (_, j) => `${n} ${j + 1},${int(2, 400)}`).join('\n') + '\n' : `${p.endsWith('.md') ? '# ' : ''}${n} ${p.split('/').pop().split('.')[0]}\n\n${Array.from({ length: int(3, 9) }, () => '- ' + cap(pick(['check', 'move', 'write up', 'ask about', 'measure', 'draw', 'return'])) + ' the ' + pick(['north wall', 'second list', 'long table', 'blue folder', 'old survey', 'spare parts', 'winter order'])).join('\n')}\n`;
    if (rnd() < .3) file(`${n}/settings.json`, JSON.stringify({ theme: 'auto', api_key: `${n.toLowerCase()}_live_${int(1e6, 9e6)}${int(1e6, 9e6)}`, sync: true }, null, 2) + '\n', int(300, 2000));
  });

  // ---------- Computers
  const comp = (id, name, client, mode, h) => S.computers.push({ id, name, client, mode, seen: ago(h) });
  comp('k3', 'Studio Mac', 'Claude Code', 'auto', .01); comp('k4', 'Kitchen iPad', 'Codex', 'plan', 30); comp('k5', 'Build server', 'Claude Code', 'edits', 1.5); comp('k6', 'Office desktop', 'Codex', 'edits', 5); comp('k7', 'Old laptop', 'Claude Code', 'manual', 380);
  comp('k8', 'Garage PC', 'Codex', 'manual', 90); comp('k9', 'Travel laptop', 'Claude Code', 'edits', 200); comp('k10', 'Test bench', 'Claude Code', 'auto', 28); comp('k11', 'Media box', 'Codex', 'plan', 700); comp('k12', 'Library desk', 'Claude Code', 'manual', 52);

  // ---------- What agents did, oldest first, so each file ends up as the last change left it
  const files = f => Object.keys(N).filter(p => N[p].t === 'f' && f(p)), ev = [];
  const who = { mac: 'Claude Code on Studio Mac', work: 'Claude Code on Work laptop', build: 'Claude Code on Build server', office: 'Codex on Office desktop', linux: 'Codex in Linux', chat: 'Claude' };
  let rn = 0;
  const run = (h, w, title, x) => { const id = 'b' + ++rn; S.runs[id] = Object.assign({ id, who: who[w], title, at: ago(h), end: ago(h) }, x); let t = h; return (e, dt = .012) => { t = Math.max(.02, t - dt * (.5 + rnd())); const o = Object.assign({ id: 'x' + ev.length, run: id, who: who[w], at: ago(t), st: 'done' }, e); S.runs[id].end = o.at; ev.push(o); return o; }; };
  const edit = (r, p, f, x) => { const b = N[p]?.c, a = b && f(b); if (!b || a === b) return; const e = r({ kind: 'edit', path: p, before: b, after: a, ...x }); if (e.st === 'done') Object.assign(N[p], { c: a, m: e.at, by: e.who }); };
  const make = (r, p, c, x) => { const e = r({ kind: 'create', path: p, after: c, ...x }); if (e.st === 'done') file(p, c, 0, { m: e.at, k: e.at, by: e.who }); };
  const reads = (r, ps) => ps.forEach(p => r({ kind: 'read', path: p, st: 'ok' }, .003));
  const stop = (r, p, code, kind = 'read') => r({ kind, path: p, st: 'stopped', code }, .003);
  const line = '// Copyright 2026 Atlas. MIT licence.\n';

  let r = run(330, 'office', 'Dates in the ledgers as year-month-day'); const led = files(p => /^Ledger\/20/.test(p)); reads(r, led.slice(0, 20));
  led.forEach(p => edit(r, p, c => c.replace(/^(\d\d)\/(\d\d)\/(\d{4})/gm, '$3-$2-$1'))); stop(r, 'Ledger/accounts/bank.txt', 'PATH_EXCLUDED');
  r = run(262, 'work', 'Fix the spelling in the recipes'); files(p => p.startsWith('Recipes/')).forEach(p => { if (rnd() < .8) edit(r, p, c => c.replace('untill', 'until')); });
  r = run(240, 'chat', 'Weekly plan'); make(r, 'Daybook/week-51.md', '# Week 51\n\n- Proofs back from the printer\n- Walk to the weir\n- Send the invites\n'); 
  r = run(214, 'mac', 'More room in every component'); files(p => /^Atlas\/src\/components\/.*css$/.test(p)).forEach(p => edit(r, p, c => c.replace(/gap: (\d+)px/, (_, n) => `gap: ${+n + 2}px`)));
  r = run(190, 'build', 'Remove tiles nobody loads'); files(p => /Atlas\/tiles\/z11/.test(p)).forEach(p => { const e = r({ kind: 'delete', path: p, gone: Object.assign({}, N[p]) }); delete N[p]; });
  r = run(170, 'work', 'Rename the December photos'); { const ps = files(p => /Darkroom\/2026\/2026-12/.test(p)).slice(0, 24); reads(r, ps.slice(0, 6)); const mv = ps.map((p, i) => [p, p.replace(/IMG_\d+/, `harbour-${two(i + 1)}`)]); mv.forEach(([a, b]) => { N[b] = N[a]; delete N[a]; }); r({ kind: 'move', path: ps[0], moves: mv, note: 'Names say what is in them' }); }
  const verbs = ['Tidy the lists', 'Shorter summaries', 'Bring the notes up to date', 'Same headings everywhere', 'Mark what is finished', 'Add the winter orders', 'Check the plans', 'Sort the sources'];
  for (let i = 0; i < 26; i++) {
    const h = 160 - i * 6 + rnd() * 3, pl = pick(small)[0], w = pick(['mac', 'work', 'build', 'office', 'linux', 'chat']); r = run(h, w, `${verbs[i % verbs.length]} in ${pl}`);
    const ps = files(p => p.startsWith(pl + '/') && !/json|csv/.test(p)); reads(r, some(ps, 3));
    some(ps, int(1, 6)).forEach(p => edit(r, p, c => { const l = c.trimEnd().split('\n'), k = int(2, l.length - 1); if (rnd() < .5) l[k] = l[k].replace(/^- .*/, x => x + ', done'); else l.splice(k, 0, '- ' + pick(['Order more paper', 'Ask Hana about the key', 'Measure it again', 'Bring the ladder back'])); return l.join('\n') + '\n'; }, rnd() < .08 ? { st: 'declined' } : {}));
    if (rnd() < .25) make(r, `${pl}/week-${40 + i}.md`, `# ${pl}, week ${40 + i}\n\nNothing broke. ${int(2, 9)} things moved on.\n`);
    if (rnd() < .3) stop(r, `${pl}/settings.json`, pick(['PATH_EXCLUDED', 'READ_ONLY']), pick(['read', 'edit']));
  }
  r = run(21, 'mac', 'Move the version to 3.3'); edit(r, 'Atlas/package.json', c => c.replace('3.2.0', '3.3.0')); edit(r, 'Atlas/README.md', c => c + '\n## 3.3\n\nEvery component got more room.\n');
  r = run(3.2, 'build', 'Survey version in the map data'); files(p => p.startsWith('Atlas/data/')).forEach(p => edit(r, p, c => c.replace('survey-2026', 'survey-2026-12')));
  stop(r, 'Atlas/deploy/server.key', 'PATH_EXCLUDED'); stop(r, 'Atlas/deploy/hosts.txt', 'PATH_EXCLUDED');

  // Waiting for a yes
  r = run(.9, 'office', 'Close the December ledger'); led.slice(0, 6).forEach(p => edit(r, p, c => { const n = c.trim().split('\n').slice(1).reduce((a, l) => a + +l.split(',')[2], 0); return c + `Total,,${n.toFixed(2)}\n`; }, { st: 'wait', note: 'Adds the total at the end', why: ['This place always asks'] }));
  r = run(.5, 'build', 'Remove old styles'); files(p => /Atlas\/src\/pages\/.*css$/.test(p)).slice(0, 14).forEach(p => r({ kind: 'delete', path: p, st: 'wait', note: 'No page loads it any more', why: ['Deleting always asks'] }));
  r = run(.3, 'work', 'Sort the photos of the marsh'); { const ps = files(p => /^Darkroom\/2026\/2026-1[12]/.test(p) && p.endsWith('.dng')).slice(0, 11); r({ kind: 'move', path: ps[0], moves: ps.map(p => [p, p.replace(/^Darkroom\/2026\/([\d-]+)\//, 'Darkroom/Raw/$1/')]), st: 'wait', note: 'Raw files into a folder of their own', why: ['More than 5 files change at once', 'This place always asks'] }); }
  r = run(.22, 'office', 'Short summaries'); make(r, 'Darkroom/summary.md', '# Darkroom, December\n\n14 days, 240 pictures. The best light was on the 9th.\n', { st: 'wait', note: 'You asked for two lines', why: ['This creates a new file', 'This place always asks'] });

  // Working right now: js/agents.js carries on with this list
  const todo = files(p => /^Atlas\/src\/(components|layers)\/.*js$/.test(p)); r = run(.06, 'mac', 'Licence line in every source file');
  reads(r, todo.slice(0, 5)); todo.slice(0, 9).forEach(p => edit(r, p, c => line + c, {}, .004));
  S.work = [{ run: 'b' + rn, who: who.mac, title: 'Licence line in every source file', dir: 'Atlas/src', todo: todo.slice(9), done: 9, total: todo.length, file: todo[9], line }];

  for (const e of ev) if (e.before !== undefined || (e.kind === 'create')) { const x = (e.before || '').split('\n'), y = (e.after || '').split('\n'); let s = 0, t = 0; while (s < x.length && s < y.length && x[s] === y[s]) s++; while (t < x.length - s && t < y.length - s && x[x.length - 1 - t] === y[y.length - 1 - t]) t++; e.del = e.kind === 'create' ? 0 : x.length - s - t; e.add = y.length - s - t - (e.kind === 'create' ? 1 : 0); }
  S.events = [...ev, ...S.events].sort((a, b) => a.at - b.at);
  for (const p in N) if (N[p].t === 'd') { const m = Math.max(0, ...Object.keys(N).filter(q => q.startsWith(p + '/') && N[q].t === 'f').map(q => N[q].m)); if (m) N[p].m = m; }

  // ---------- Older chats, and what they cost
  const topics = ['Names for the second ledger', 'Why the build is slow', 'Packing list for January', 'Rhubarb without sugar', 'Which photos to print', 'Letter to the printer', 'Tide tables explained', 'Shorter opening line', 'Budget for the launch', 'A better file layout', 'Swap two columns in a table', 'Questions for Priya', 'What the harbour master knows', 'Clean up the bookmarks', 'Compare two drafts', 'Birds seen in December', 'Fix the calendar file', 'Rename the scans', 'Regular expression for dates', 'Plan the marsh walk', 'Herringbone in eight rows', 'Summary of the survey', 'Moving house checklist', 'Invite text, warmer', 'Find the missing receipt', 'Colour of the cover'];
  topics.forEach((t, i) => { const h = i < 3 ? 6 + i * 3 : i < 7 ? 26 + i * 2 : i * 21, n = int(2, 9); S.chats.push({ id: 'h' + i, title: t, at: ago(h), pin: i === 8 ? 1 : undefined, msgs: [{ me: 1, t: t + '?' }, { t: `Here is a short answer about “${t.toLowerCase()}”. This older chat is an example, so there is not much more in it.`, u: { in: 6200 + n * 1900, cached: n > 2 ? 5800 : 0, out: 90 + n * 60, ms: 1800 + n * 400, model: pick(['opus', 'sonnet', 'sonnet', 'haiku']) } }] }); });
  for (let d = 27; d >= 1; d--) for (const m of ['opus', 'sonnet', 'haiku']) { const k = { opus: 1, sonnet: 1.6, haiku: 3 }[m] * (new Date(now - d * 24 * H).getDay() % 6 ? 1 : .3) * (.3 + rnd()); S.usage.push({ d: now - d * 24 * H, m, in: Math.round(400e3 * k), cached: Math.round(330e3 * k), out: Math.round(11e3 * k) }); }
  S.pins.push('Atlas/src/components', 'Recipes/Baking'); 
})();
