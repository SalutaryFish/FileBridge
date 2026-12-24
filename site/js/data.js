// Example files. The app names are made up. Everything here lives in the browser only.
(function () {
  const H = 3600e3, now = Date.now(), ago = h => now - h * H;
  const f = (c, h, x) => Object.assign({ t: 'f', c, m: ago(h), k: ago(h + 200) }, x);
  const d = (h, x) => Object.assign({ t: 'd', m: ago(h), k: ago(h + 400) }, x);

  const heron = `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 480 320"><rect width="480" height="320" fill="#dfe6ea"/><circle cx="372" cy="78" r="34" fill="#f3b64c"/><path d="M0 220q120-34 240 0t240-6v106H0z" fill="#8aa4b0"/><path d="M0 250q120-24 240 4t240-8v74H0z" fill="#5f7d8c"/><path d="M196 252v-62m16 62v-58" stroke="#2f3a40" stroke-width="4"/><path d="M150 178c8-34 48-46 78-30 12-28 6-56 24-70 14-10 28-4 30 8l40 8-42 4c-6 8-14 10-16 24-4 38-22 66-60 70-24 2-48-4-54-14z" fill="#3f4d55"/><circle cx="268" cy="84" r="3" fill="#fff"/></svg>`;
  const cover = `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 300 420"><rect width="300" height="420" fill="#1b1740"/><path d="M0 300q75-40 150 0t150 0v120H0z" fill="#4a41d4"/><path d="M0 334q75-34 150 0t150 0v86H0z" fill="#ada8ff"/><circle cx="220" cy="96" r="30" fill="#f5f5f7"/><text x="28" y="196" font-family="Georgia,serif" font-size="38" fill="#fff">The Slow</text><text x="28" y="238" font-family="Georgia,serif" font-size="38" fill="#fff">Harbour</text></svg>`;
  const pattern = `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 160 160"><defs><pattern id="w" width="20" height="20" patternUnits="userSpaceOnUse"><rect width="20" height="20" fill="#eae8fd"/><rect width="10" height="10" fill="#4a41d4"/><rect x="10" y="10" width="10" height="10" fill="#ada8ff"/></pattern></defs><rect width="160" height="160" fill="url(#w)"/></svg>`;

  const days = ['2026-12-14', '2026-12-16', '2026-12-18', '2026-12-21'];
  const seen = [['Grey heron', 'Marsh gate', 2], ['Kingfisher', 'Weir', 1], ['Teal', 'North pool', 14], ['Snipe', 'Marsh gate', 3], ['Little egret', 'Weir', 2], ['Wigeon', 'North pool', 31], ['Reed bunting', 'Hide 2', 5], ['Water rail', 'Hide 2', 1]];
  const db = { sightings: { cols: ['id', 'date', 'species', 'where', 'count'], rows: [] }, places: { cols: ['id', 'name', 'lat', 'lon'], rows: [[1, 'Marsh gate', 52.611, 1.44], [2, 'Weir', 52.608, 1.452], [3, 'North pool', 52.617, 1.447], [4, 'Hide 2', 52.614, 1.439]] }, settings: { cols: ['key', 'value'], rows: [['units', 'metric'], ['sync_token', 'fn_9d2c81b7a4e0f3'], ['theme', 'auto']] } };
  for (let i = 0; i < 48; i++) { const s = seen[[0, 2, 5, 2, 1, 6, 2, 0, 3, 5, 4, 2, 0, 7, 5, 6][(i * 3 + (i >> 4)) % 16]]; db.sightings.rows.push([i + 1, days[i % 4], s[0], s[1], Math.max(1, s[2] + (i * 7) % 5 - 2)]); }

  const nodes = {
    'Daybook': d(2), 'Daybook/launch-plan.txt': f('Launch on Monday\nSend invites\nBook the room\nOrder 40 name badges\nTest the projector the day before\n', 3, { star: 1, tags: ['iris'] }),
    'Daybook/todo.md': f('# This week\n\n- [x] Send chapter one to Priya\n- [ ] Book the room for the launch\n- [ ] Pick a cover\n- [ ] Back up Fieldnotes\n- [ ] Renew the marsh permit before 9 January\n\n## Someday\n\n- [ ] Learn to weave a herringbone\n- [ ] Bind the walking notes into one book\n', 5),
    'Daybook/budget.csv': f('Item,Planned,Spent,Paid by\nRoom hire,180,180,Card\nPrinting,420,398.5,Card\nPostage,96,41.2,Cash\nCoffee and cake,150,0,\nBadges,38,0,\nDesigner,600,300,Transfer\n', 28),
    'Daybook/calendar.json': f(JSON.stringify({ month: '2027-01', events: [{ day: 4, title: 'Proofs due', all_day: true }, { day: 9, title: 'Marsh permit ends', all_day: true }, { day: 18, title: 'Launch', start: '18:30', place: 'Weir House' }] }, null, 2) + '\n', 30),
    'Daybook/Journal': d(24), 'Daybook/Journal/2026-12-22.md': f('# Tuesday\n\nWalked the long way round. Wind from the north, two herons at the marsh gate.\n\nRewrote the opening of chapter two. It starts later now, with the boat already gone.\n', 46),
    'Daybook/Journal/2026-12-23.md': f('# Wednesday\n\nProofs came. The blue is too dark on paper, ask Priya for a lighter one.\n\n> Fewer words about the weather.\n', 24),
    'Daybook/Journal/2026-12-22 copy.md': f('# Tuesday\n\nWalked the long way round. Wind from the north, two herons at the marsh gate.\n\nRewrote the opening of chapter two. It starts later now, with the boat already gone.\n', 40),

    'Inkwell': d(6), 'Inkwell/Drafts': d(6),
    'Inkwell/Drafts/chapter-01.md': f('# The Slow Harbour\n\n## One\n\nThe harbour had been slow for so long that nobody called it that any more. They called it *quiet*, which was kinder.\n\nMarta kept the ledger. Every boat that came in, she wrote down; every boat that left, she wrote down twice, once for the day and once for luck.\n\n| Day | In | Out |\n|---|---|---|\n| Monday | 3 | 2 |\n| Tuesday | 0 | 1 |\n| Wednesday | 1 | 1 |\n\n## What she did not write\n\nOn the ninth of November a boat left that had never come in. She sat with the pen for a while.\n\n1. It had no name on it.\n2. It had no light on it.\n3. The rope was still tied to the ring.\n', 20, { tags: ['green'], star: 1, h: [{ at: ago(90), by: 'You', c: '# The Slow Harbour\n\n## One\n\nThe harbour was slow. Everyone said so.\n\nMarta kept the ledger. Every boat that came in, she wrote down.\n' }, { at: ago(52), by: 'Claude', c: '# The Slow Harbour\n\n## One\n\nThe harbour had been slow for so long that nobody called it that any more. They called it quiet, which was kinder.\n\nMarta kept the ledger. Every boat that came in, she wrote down; every boat that left, she wrote down twice.\n' }] }),
    'Inkwell/Drafts/chapter-02.md': f('# Two\n\nBy the time the harbour master arrived teh boat was already gone.\n\n"You wrote it twice," he said.\n\n"I write them all twice."\n\n"But you wrote it *before*."\n\nMarta closed the ledger. Outside, the harbour did what it always did, wich was very little.\n', 6, { tags: ['amber'] }),
    'Inkwell/Drafts/outline.md': f('# Outline\n\n1. The ledger, and the boat that left\n2. The harbour master asks\n3. Low tide: what the ring was tied to\n4. Marta goes out\n5. The second ledger\n\n## Threads\n\n- [x] Why she writes everything twice\n- [ ] Who taught her\n- [ ] The light that is never mentioned\n', 52),
    'Inkwell/Research': d(120), 'Inkwell/Research/tide-tables.csv': f('Date,High,Height m,Low\n2026-11-09,06:12,2.4,12:31\n2026-11-10,07:01,2.6,13:20\n2026-11-11,07:48,2.7,14:07\n2026-11-12,08:33,2.7,14:52\n', 300),
    'Inkwell/Research/knots.md': f('# Knots Marta would know\n\n- **Round turn and two half hitches**: tying to a ring. Holds while wet, comes undone when you ask.\n- **Bowline**: a loop that will not slip.\n- **Cleat hitch**: for boats that mean to leave.\n', 310),
    'Inkwell/cover.svg': f(cover, 70, { tags: ['iris'] }),
    'Inkwell/settings.plist': f('<?xml version="1.0" encoding="UTF-8"?>\n<plist version="1.0">\n<dict>\n\t<key>FontName</key>\n\t<string>Iowan Old Style</string>\n\t<key>FontSize</key>\n\t<integer>18</integer>\n\t<key>TypewriterMode</key>\n\t<true/>\n\t<key>auth_token</key>\n\t<string>ink_live_7f3a9c21d8e04b65</string>\n\t<key>RecentFiles</key>\n\t<array>\n\t\t<string>chapter-02.md</string>\n\t\t<string>outline.md</string>\n\t</array>\n</dict>\n</plist>\n', 72),

    'Fieldnotes': d(30), 'Fieldnotes/fieldnotes.sqlite': f('', 30, { db, size: 184320 }),
    'Fieldnotes/Walks': d(33), 'Fieldnotes/Walks/2026-12-18 marsh.md': f('# Marsh loop, 18 December\n\n6.2 km, 2 h 10 min, wind N 4\n\n| Species | Count | Where |\n|---|---|---|\n| Grey heron | 2 | Marsh gate |\n| Teal | 14 | North pool |\n| Kingfisher | 1 | Weir |\n\nThe path past Hide 2 is under water.\n', 146),
    'Fieldnotes/Walks/2026-12-21 weir.md': f('# Weir and back, 21 December\n\n3.8 km, 1 h 05 min, still\n\n- Little egret, 2, on the lower step\n- Water rail heard, not seen\n', 76),
    'Fieldnotes/Photos': d(76), 'Fieldnotes/Photos/heron.svg': f(heron, 146, { star: 1 }),
    'Fieldnotes/Photos/heron-raw.dng': f('', 146, { bin: 1, size: 24117248 }), 'Fieldnotes/Photos/weir-raw.dng': f('', 76, { bin: 1, size: 22860390 }),
    'Fieldnotes/export.zip': f('', 90, { size: 48211, zip: [['Walks/2026-11-30 north pool.md', '# North pool, 30 November\n\nWigeon, 31. Counted twice.\n'], ['Walks/2026-12-03 hide 2.md', '# Hide 2, 3 December\n\nReed bunting, 5.\n'], ['species.csv', 'Species,First seen\nTeal,2026-10-02\nSnipe,2026-11-11\n']] }),

    'Postmark': d(9), 'Postmark/invite.html': f('<style>\n  body { font: 17px/1.5 Georgia, serif; margin: 0; background: #f2f2f5; color: #16161b; }\n  .card { max-width: 420px; margin: 32px auto; background: #fff; padding: 32px; border-top: 6px solid #4a41d4; }\n  h1 { font-size: 28px; margin: 0 0 8px; }\n  .when { color: #4a41d4; }\n</style>\n<div class="card">\n  <h1>The Slow Harbour</h1>\n  <p class="when">Monday 18 January, 18:30</p>\n  <p>Come and hear the first chapter, before anyone else does. Cake at the back.</p>\n  <p>Weir House, by the water.</p>\n</div>\n', 9),
    'Postmark/guests.csv': f('Name,Email,Reply,Seats\nPriya N.,priya@postmark.example,Yes,2\nTomas W.,tomas@postmark.example,Yes,1\nHana O.,hana@postmark.example,Maybe,2\nJoe B.,joe@postmark.example,,1\nAnders L.,anders@postmark.example,No,0\n', 12),
    'Postmark/.env': f('SMTP_HOST=mail.postmark.example\nSMTP_PASSWORD=blue-ledger-99\nAPI_KEY=pm_test_41c0a97be2\n', 400),
    'Postmark/accounts.txt': f('Mail server\nuser: marta\npassword: slow-harbour-22\n\nPrinter\ncustomer 4471\ncard 4242 4242 4242 4242\n', 210, { tags: ['red'] }),
    'Postmark/send-log.txt': f(Array.from({ length: 60 }, (_, i) => `2026-12-${String(10 + i % 12).padStart(2, '0')} ${String(8 + i % 10).padStart(2, '0')}:${String(i * 7 % 60).padStart(2, '0')}  ${i % 9 === 4 ? 'BOUNCED' : 'sent   '}  guest-${100 + i}@postmark.example`).join('\n') + '\n', 9),

    'Loom': d(14), 'Loom/README.md': f('# Loom\n\nDraws woven patterns from a short text recipe.\n\n```js\nweave("ABAB BABA", { size: 20 })\n```\n\n## Run it\n\n```sh\nsh build.sh\n```\n\nPatterns repeat every eight rows unless you say otherwise.\n', 60),
    'Loom/package.json': f(JSON.stringify({ name: 'loom', version: '1.4.0', type: 'module', scripts: { build: 'sh build.sh', test: 'node test/weave.test.js' }, license: 'MIT' }, null, 2) + '\n', 60),
    'Loom/build.sh': f('#!/bin/sh\nset -e\nmkdir -p out\nfor p in patterns/*.txt; do\n  echo "weaving $p"\n  node src/cli.js "$p" > "out/$(basename "$p" .txt).svg"\ndone\n', 60),
    'Loom/src': d(14), 'Loom/src/weave.js': f('import { parse } from "./recipe.js";\n\n// Colours for thread A and thread B.\nconst THREADS = { A: "#4a41d4", B: "#ada8ff" };\n\n/** Draws a recipe such as "ABAB BABA" as an SVG string. */\nexport function weave(recipe, { size = 20, repeat = 8 } = {}) {\n  const rows = parse(recipe);\n  let out = "";\n  for (let y = 0; y < repeat; y++) {\n    const row = rows[y % rows.length];\n    for (let x = 0; x < row.length; x++) {\n      out += `<rect x="${x * size}" y="${y * size}" width="${size}" height="${size}" fill="${THREADS[row[x]]}"/>`;\n    }\n  }\n  // TODO: join neighbours of the same colour into one shape\n  return `<svg xmlns="http://www.w3.org/2000/svg">${out}</svg>`;\n}\n', 14),
    'Loom/src/recipe.js': f('/** Splits a recipe into rows of threads. */\nexport function parse(text) {\n  const rows = text.trim().split(/\\s+/);\n  const width = rows[0].length;\n  for (const r of rows) {\n    if (r.length !== width) throw new Error("Every row needs " + width + " threads: " + r);\n    if (/[^AB]/.test(r)) throw new Error("Only A and B are threads: " + r);\n  }\n  return rows;\n}\n', 60),
    'Loom/patterns': d(60), 'Loom/patterns/herringbone.txt': f('AABB\nBAAB\nBBAA\nABBA\n', 60), 'Loom/patterns/plain.txt': f('AB\nBA\n', 60), 'Loom/patterns/plain.svg': f(pattern, 60),
    'Loom/test': d(60), 'Loom/test/weave.test.js': f('import { weave } from "../src/weave.js";\nimport assert from "node:assert";\n\nassert.match(weave("AB BA"), /^<svg/);\nassert.throws(() => weave("ABC"));\nconsole.log("2 passed");\n', 60),

    'Linux': d(1), 'Linux/notes.txt': f('Claude Code lives here. `fb get` brings files over from a place.\n', 48),
    'Linux/bench.tsv': f('test\tfile_bridge\tbefore\nfork\t22400\t1776\nstat\t572000\t43550\nsmall_files\t168000\t3491\n', 100)
  };

  const deny = ['**/.env*', '**/*.pem', '**/*.key', '**/Cookies/**', '**/*-wal'];
  const place = (name, icon, about, x) => Object.assign({ name, icon, about, perm: 'write', ask: true, del: false, allow: ['**'], deny: deny.slice() }, x);
  const at = ago;
  window.SEED = {
    v: 2, nodes, first: Object.keys(nodes),
    places: [
      place('Daybook', 'calendar-blank', 'Picked folder'), place('Inkwell', 'pen-nib', 'app.inkwell', { ask: false }),
      place('Fieldnotes', 'binoculars', 'app.fieldnotes', { perm: 'read' }), place('Postmark', 'envelope-simple', 'app.postmark', { deny: deny.concat('accounts.txt') }),
      place('Loom', 'grid-nine', 'Picked folder', { ask: false, del: true }), place('Linux', 'terminal-window', 'Inside File-Bridge', { ask: false, del: true, linux: 1 })
    ],
    runs: {
      r1: { id: 'r1', who: 'Claude Code on Work laptop', title: 'Move the launch to Friday', at: at(.14), end: at(.1) },
      r2: { id: 'r2', who: 'Codex in Linux', title: 'Count sightings per month', at: at(.08), end: at(.05) },
      c1: { id: 'c1', who: 'Claude', title: 'Chapter two', at: at(5), end: at(4.9), chat: 'c1' }
    },
    events: [
      { id: 'e1', run: 'c1', at: at(5), who: 'Claude', kind: 'read', path: 'Inkwell/Drafts/chapter-02.md', st: 'ok' },
      { id: 'e2', run: 'r2', at: at(.08), who: 'Codex in Linux', kind: 'read', path: 'Postmark/.env', st: 'stopped', code: 'PATH_EXCLUDED' },
      { id: 'e3', run: 'r1', at: at(.14), who: 'Claude Code on Work laptop', kind: 'search', path: 'Daybook', text: 'Monday', st: 'ok' },
      { id: 'p1', run: 'r1', at: at(.1), who: 'Claude Code on Work laptop', kind: 'edit', st: 'wait', path: 'Daybook/launch-plan.txt', before: nodes['Daybook/launch-plan.txt'].c, after: 'Launch on Friday\nSend invites\nBook the room\nOrder 45 name badges\nTest the projector the day before\nAsk Priya to say a few words\n', note: 'You asked to move the launch to Friday and update the numbers', why: ['This place always asks'], add: 3, del: 2 },
      { id: 'p2', run: 'r2', at: at(.05), who: 'Codex in Linux', kind: 'handover', st: 'wait', path: 'Fieldnotes/fieldnotes.sqlite', note: 'To count sightings per month with python', why: ['File-Bridge cannot check this kind of file for private values'] }
    ],
    work: [],
    chats: [
      { id: 'c1', title: 'Chapter two', at: at(5), msgs: [{ me: 1, t: 'How does chapter two open?' }, { tools: [{ verb: 'Read', path: 'Inkwell/Drafts/chapter-02.md', tok: 71 }], u: { in: 6420, cached: 0, out: 212, ms: 3900, model: 'opus' }, t: 'It opens after the event: the harbour master arrives and the boat has already left. The tension comes from Marta having written the departure down *before* it happened.\n\nI noticed two typos while reading, “teh” and “wich”. Want me to fix them?' }] },
      { id: 'c2', title: 'New chat', at: at(0), msgs: [] }
    ],
    chat: 'c2', mode: 'edits', model: 'opus', effort: 'medium',
    computers: [{ id: 'k1', name: 'Work laptop', client: 'Claude Code', mode: 'edits', seen: at(.1) }, { id: 'k2', name: 'Linux on this iPhone', client: 'Codex', mode: 'manual', seen: at(.05), linux: 1 }],
    bridge: true, paused: false, pins: ['Inkwell/Drafts', 'Fieldnotes/Walks'], term: [], recent: ['Inkwell/Drafts/chapter-02.md', 'Daybook/launch-plan.txt', 'Loom/src/weave.js'], usage: [],
    // Every setting, with what it starts as. js/settings.js draws them.
    ui: {
      tab: 'files', theme: 'auto', accent: 'iris', text: 'm', rows: 'regular', zebra: true,
      tabs: ['files', 'chat', 'terminal', 'review', '|', 'bridge', 'access', 'prefs'], start: 'last', labels: true,
      view: 'list', cols: ['size', 'kind', 'changed', 'created', '|', 'opened', 'items', 'by', 'access', 'tags', 'private', 'length', 'ext', 'where'], colw: {}, folders: true, hidden: false, ext: true, dirSize: true, dates: 'ago', open: 'editor', agentEyes: false,
      views: ['recent', 'starred', 'large', 'dups', 'agents', 'private', 'trash', '|'],
      marks: true, markUp: true, cWork: 'blue', cWait: 'amber', cFresh: 'green', freshMin: 60,
      group: 'run', diff: 'unified', hist: true, next: true, face: 0,
      thinking: false, tokens: true, budget: 20, warn: 80, askOver: 5, newMode: 'manual', newPerm: 'read',
      swipeR: 'back', swipeL: true, swipeTabs: true, tfont: 13, tcursor: 'bar', wrap: true, font: 13, autosave: true,
      sides: {}, w: {}
    }
  };
})();
