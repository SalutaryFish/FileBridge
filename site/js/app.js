// The shell: tabs, menus, panels, the command palette, dragging, shortcuts.
const TAB = {
  files: ["Files", "folders"],
  chat: ["Chat", "chats-circle"],
  terminal: ["Terminal", "terminal-window"],
  review: ["Review", "list-checks"],
  bridge: ["Bridge", "laptop"],
  access: ["Access", "shield-check"],
  prefs: ["Settings", "gear-six"],
};
const app = $("#app");
const narrow = () => app.clientWidth < 760,
  touch = () => matchMedia("(pointer: coarse)").matches;
const DRAW = {
  files: () => {
    drawFiles();
    E.path && !$("#ehead").firstChild && drawEditor();
  },
  chat: () => drawChat(),
  terminal: () => drawTerm(!touch()),
  review: () => drawReview(),
  bridge: () => drawBridge(),
  access: () => drawAccess(),
  prefs: () => drawPrefs(),
};
/** Shows a tab without drawing it. tabTo() draws it as well. */
function showTab(k) {
  S.ui.tab = k;
  persist();
  Object.keys(TAB).forEach((t) => ($("#v-" + t).hidden = t !== k));
  delete app.dataset.open;
  badges();
  closeMenu();
  if (location.hash.slice(1) !== k)
    try {
      history.replaceState(null, "", "#" + k);
    } catch {}
}
function tabTo(k) {
  if (S.ui.tab !== k) showTab(k);
  sidesDrawn();
  if (k === "files" && E.path) drawEditor();
}
function badges() {
  const n = waiting().length,
    busy = S.work.length && S.bridge && !S.paused,
    more = hiddenOf("tabs");
  const btn = (k) =>
    `<button data-key="tab-${k}" data-act="tab" data-t="${k}" aria-current="${S.ui.tab === k ? "page" : "false"}" aria-label="${TAB[k][0]}${k === "review" && n ? `, ${n} waiting` : ""}">${ico(TAB[k][1])}<span>${TAB[k][0]}</span>${k === "review" && n ? `<em>${n}</em>` : k === "bridge" && S.bridge ? `<i class="on ${busy ? "pulse" : ""}"></i>` : ""}</button>`;
  const inMore = more.includes(S.ui.tab);
  morph(
    $("#tabs"),
    `<div class="brand">${ico("bridge")}<b>File-Bridge</b><small>model</small></div>${shown("tabs").map(btn).join("")}` +
      (narrow()
        ? more.length
          ? `<button data-key="tab-more" data-act="moretabs" aria-current="${inMore ? "page" : "false"}" aria-label="More">${ico(inMore ? TAB[S.ui.tab][1] : "dots-three-circle")}<span>${inMore ? TAB[S.ui.tab][0] : "More"}</span>${n && more.includes("review") ? `<em>${n}</em>` : ""}</button>`
          : ""
        : `<i class="sp"></i>${more.map(btn).join("")}<hr><button data-act="palette">${ico("command")}<span>Find</span></button><button data-act="frame">${ico("device-mobile")}<span>Phone size</span></button>`),
  );
  const p = $("#paused");
  p.hidden = !S.paused;
}
function look() {
  const t = S.ui.theme,
    r = document.documentElement,
    u = S.ui;
  if (t === "auto") {
    if (look.host == null) r.removeAttribute("data-theme");
    else r.setAttribute("data-theme", look.host);
  } else r.setAttribute("data-theme", t);
  r.dataset.accent = u.accent;
  Object.assign(app.dataset, { rows: u.rows, text: u.text });
  app.classList.toggle("zebra", u.zebra);
  app.classList.toggle("nolabels", !u.labels);
  for (const [k, v] of [["work", u.cWork], ["wait", u.cWait], ["fresh", u.cFresh]])
    app.style.setProperty("--h-" + k, `var(--c-${v})`);
}

// ---------- Menus: a list by the button, or a sheet from below on a phone
let menuItems = [];
function menu(at, list) {
  menuItems = list
    .filter(
      (x, i, l) => x && !(x === "-" && (!i || !l.slice(i + 1).some(Boolean))),
    )
    .filter((x, i, l) => !(x === "-" && l[i - 1] === "-"));
  const m = $("#menu"),
    sheet = narrow();
  m.className = sheet ? "sheet" : "";
  m.innerHTML =
    `${sheet ? '<i class="grab"></i>' : ""}` +
    menuItems
      .map((x, i) =>
        x === "-"
          ? "<hr>"
          : x.seg
            ? `<span class="seg txt full">${x.seg.map(([k, t]) => `<button data-i="${i}" data-seg="${k}" aria-pressed="${x.v === k}">${esc(t)}</button>`).join("")}</span>`
          : x.h
            ? `<h4>${esc(x.h)}</h4>`
            : `<button role="menuitem" data-i="${i}" class="${x.bad ? "bad" : ""}">${x.dot ? `<span class="dot t-${x.dot}"></span>` : x.i ? ico(x.i) : ico("check", x.on ? "" : "none")}<span>${esc(x.t)}${x.s ? `<small>${esc(x.s)}</small>` : ""}</span>${x.on && (x.i || x.dot) ? ico("check") : ""}${x.k && (!sheet || !/[⌘⌃⌫↑]|F2|Space/.test(x.k)) ? `<kbd>${esc(x.k)}</kbd>` : ""}</button>`,
      )
      .join("");
  $("#shade").hidden = false;
  m.hidden = false;
  $("#shade").className = sheet ? "dim" : "";
  if (!sheet) {
    const a = app.getBoundingClientRect(),
      r =
        at instanceof Element && at.isConnected
          ? at.getBoundingClientRect()
          : {
              left: at.x ?? a.left + 40,
              right: at.x ?? a.left + 40,
              bottom: at.y ?? a.top + 80,
              top: at.y ?? a.top + 80,
            };
    const w = m.offsetWidth,
      h = m.offsetHeight;
    m.style.left =
      Math.max(8, Math.min(r.left - a.left, a.width - w - 8)) + "px";
    const y = r.bottom - a.top + 4;
    m.style.top =
      Math.max(
        8,
        y + h > a.height - 8
          ? Math.min(r.top - a.top - h - 4, a.height - h - 8)
          : y,
      ) + "px";
  } else m.style.left = m.style.top = "";
  $("button", m)?.focus({ preventScroll: true });
}
function closeMenu() {
  $("#menu").hidden = true;
  $("#shade").hidden = true;
}

// ---------- Panels slide in beside the work. Nothing has to be dismissed first.
const PANEL = { kind: null };
function panel(k, title, html, arg) {
  PANEL.kind = k;
  PANEL.arg = arg;
  if (narrow()) closeSide();
  const p = $("#panel");
  p.onclick = p.oninput = null;
  p.hidden = false;
  p.dataset.k = k;
  $("#ptitle").textContent = title;
  $("#pbody").innerHTML = html;
  $("#pbody").scrollTop = 0;
  if (k === "look" && isText(arg)) fillFrames(p, node(arg).c);
}
function closePanel() {
  PANEL.kind = null;
  const p = $("#panel");
  p.hidden = true;
  p.onclick = p.oninput = null;
  $("#pbody").innerHTML = "";
}
let toastTimer, toastFn;
function toast(t, a) {
  const el = $("#toast");
  toastFn = a?.fn;
  el.innerHTML = `<span>${esc(t)}</span>${a ? `<button data-act="${a.fn ? "toastfn" : a.act}">${esc(a.label)}</button>` : ""}`;
  el.hidden = false;
  el.classList.remove("show");
  void el.offsetWidth;
  el.classList.add("show");
  clearTimeout(toastTimer);
  toastTimer = setTimeout(() => (el.hidden = true), a ? 6000 : 3000);
}
async function face(why, then) {
  const f = $("#face");
  f.innerHTML = `<i class="ph ph-scan-smiley"></i><span>${esc(why)}</span>`;
  f.className = "go";
  f.hidden = false;
  await wait(720);
  f.className = "go ok";
  f.firstChild.className = "ph ph-check-circle";
  await wait(320);
  f.hidden = true;
  then();
}
async function copyText(t) {
  try {
    await navigator.clipboard.writeText(t);
    toast("Copied");
  } catch {
    panel(
      "copy",
      "Copy this",
      `<textarea class="in" id="copybox" rows="12" readonly aria-label="Text to copy">${esc(t)}</textarea>`,
    );
    $("#copybox").select();
  }
}

// ---------- Find anything: files, commands (>), lines (:), text (#)
const COMMANDS = [
  ["New file", "file-plus", () => ACT.newfile()],
  [
    "New folder",
    "folder-plus",
    () => {
      const p = newItem(target(), "New folder", null);
      reveal(p);
      F.rename = p;
      drawFiles();
    },
  ],
  ["Bring in files from this device", "upload-simple", () => ACT.upload()],
  [
    "Search inside files",
    "magnifying-glass",
    () => {
      showTab("files");
      searchPanel();
    },
  ],
  [
    "Rename many files",
    "textbox",
    () => {
      E.path = null;
      showTab("files");
      if (!pane().sel.size)
        pane().sel = new Set(items().filter((p) => !isDir(p)));
      drawFiles();
      pane().sel.size
        ? batchPanel()
        : toast("Open a folder with files in it first");
    },
  ],
  [
    "Two folders side by side",
    "square-split-horizontal",
    () => {
      E.path = null;
      showTab("files");
      ACT.split();
    },
  ],
  [
    "What takes up space",
    "treasure-chest",
    () => {
      showTab("files");
      mapPanel();
    },
  ],
  ["Find duplicates", "copy-simple", () => viewAll("dups")],
  ["Largest files", "chart-bar-horizontal", () => viewAll("large")],
  ["Trash", "trash", () => viewAll("trash")],
  ["Files with private values", "eye-slash", () => viewAll("private")],
  [
    "See only what agents see",
    "robot",
    () => {
      showTab("files");
      ACT.eyes();
    },
  ],
  ["Undo", "arrow-u-up-left", () => ACT.undo()],
  ["Redo", "arrow-u-up-right", () => ACT.redo()],
  [
    "Outline of this file",
    "list-dashes",
    () =>
      E.path && isText(E.path)
        ? outlinePanel()
        : toast("Open a text file first"),
  ],
  [
    "Versions of this file",
    "clock-counter-clockwise",
    () => (E.path ? openFile(E.path, "history") : toast("Open a file first")),
  ],
  [
    "Approve everything waiting",
    "scan-smiley",
    () => (waiting().length ? ACT.approveall() : toast("Nothing is waiting")),
  ],
  [
    "Pause all agents",
    "pause",
    () => pause(!S.paused),
  ],
  [
    "Light or dark",
    "circle-half",
    () => {
      const d = getComputedStyle(document.documentElement).colorScheme.includes(
        "dark",
      );
      S.ui.theme = d ? "light" : "dark";
      look();
      persist();
    },
  ],
  [
    "Close all open files",
    "x",
    () => {
      E.tabs.forEach((t) => saveNow(t));
      E.tabs = [];
      E.path = null;
      drawFiles();
    },
  ],
  ["Keyboard shortcuts", "keyboard", () => keysPanel()],
  ["Usage and cost", "gauge", () => openPrefs("usage")],
  ["Add a computer", "laptop", () => (tabTo("bridge"), ACT.newcomp())],
  ["What was stopped by your rules", "prohibit", () => reviewWith(() => {}, "stopped")],
  ...Object.entries(TAB).map(([k, [t, i]]) => ["Go to " + t, i, () => tabTo(k)]),
];
/** A quick view over every place. */
function viewAll(v) {
  go("");
  pane().view = "";
  setView(v);
}
/** Settings can be found from anywhere too. */
const prefHits = (q) =>
  PREFS.flatMap((s) => s.l.filter((p) => p.t).map((p) => ({ t: p.t, i: "gear-six", s: "Settings, " + s.t, f: () => openPrefs(s.k), m: fuzzy(q, p.t) })))
    .filter((x) => x.m?.score > 14)
    .sort((a, b) => b.m.score - a.m.score);
let palPick = null,
  palAt = 0,
  palList = [];
function palette(q = "", pick) {
  palPick = pick || null;
  const p = $("#pal");
  p.hidden = false;
  $("#shade").hidden = false;
  $("#shade").className = "dim";
  const i = $("#palq");
  i.value = q;
  i.placeholder = pick
    ? "Pick a file"
    : "Find a file.  > commands   # text   : line";
  palDraw();
  i.focus();
  i.setSelectionRange(99, 99);
}
function closePal() {
  $("#pal").hidden = true;
  $("#shade").hidden = true;
}
function palDraw() {
  const q = $("#palq").value,
    k = palPick ? "" : q[0],
    r = q.slice(1).trim();
  palAt = 0;
  if (k === ">")
    palList = COMMANDS.map(([t, i, f]) => ({
      t,
      i,
      f,
      m: r ? fuzzy(r, t) : { score: 0, at: [] },
    }))
      .filter((x) => x.m)
      .sort((a, b) => b.m.score - a.m.score);
  else if (k === "#") {
    const re = r.length > 1 && makeRe(r, {});
    palList = re
      ? grep(re)
          .flatMap((f) =>
            f.hits
              .slice(0, 3)
              .map((h) => ({
                t: h.l.trim().slice(0, 90),
                i: kind(f.p)[1],
                s: `${P.name(f.p)}, line ${h.n}`,
                f: () => openFile(f.p, "edit", h.n),
              })),
          )
          .slice(0, 40)
      : [];
  } else if (k === ":") {
    const n = parseInt(r);
    palList =
      E.path && isText(E.path)
        ? [
            {
              t: n
                ? `Go to line ${n}`
                : `Type a line, 1 to ${textOf(tab()).split("\n").length}`,
              i: "hash",
              f: () => {
                if (n) {
                  const t = tab();
                  if (t.mode !== "split") t.mode = "edit";
                  drawEditor();
                  goLine(Math.min(n, t.doc?.lineCount() || n));
                }
              },
            },
          ]
        : [{ t: "Open a text file first", i: "hash", f: () => {} }];
  } else {
    const all = Object.keys(S.nodes).filter(
      (p) =>
        !inTrash(p) &&
        (S.ui.hidden || q[0] === "." || !P.name(p).startsWith(".")),
    );
    palList = (
      q
        ? all
            .map((p) => ({ p, m: fuzzy(q, p) }))
            .filter((x) => x.m)
            .sort((a, b) => b.m.score - a.m.score)
        : S.recent.filter(node).map((p) => ({ p }))
    )
      .slice(0, 30)
      .map(({ p, m }) => ({
        t: P.name(p),
        i: kind(p)[1],
        s: P.dir(p),
        m: m && {
          at: m.at.map((i) => i - P.dir(p).length - (P.dir(p) ? 1 : 0)),
        },
        f: () => (palPick ? palPick(p) : openPath(p)),
      }));
    if (q && !palPick)
      COMMANDS.map(([t, i, f]) => ({ t, i, f, s: "Command", m: fuzzy(q, t) }))
        .filter((x) => x.m?.score > 12)
        .slice(0, 3)
        .forEach((x) => palList.push(x));
    if (q.length > 2 && !palPick) palList.push(...prefHits(q).slice(0, 4));
  }
  $("#pall").innerHTML =
    (q || palPick || !palList.length ? "" : "<h4>Recent</h4>") +
    palList
      .map(
        (x, i) =>
          `<button class="opt ${i ? "" : "at"}" data-i="${i}">${ico(x.i)}<span>${x.m ? lit(x.t, x.m.at) : esc(x.t)}</span><em>${esc(x.s || "")}</em></button>`,
      )
      .join("") +
    (palList.length
      ? ""
      : `<p class="mut pad">${k === "#" ? "Type at least two letters to search inside files." : "Nothing matches. Start with > for commands."}</p>`);
}
const palRun = (i) => {
  const x = palList[i];
  closePal();
  x?.f();
};
$("#palq").oninput = palDraw;
$("#palq").onkeydown = (e) => {
  const o = $$("#pall .opt");
  if (e.key === "ArrowDown" || e.key === "ArrowUp") {
    e.preventDefault();
    o[palAt]?.classList.remove("at");
    palAt =
      (palAt + (e.key === "ArrowDown" ? 1 : -1) + o.length) % (o.length || 1);
    o[palAt]?.classList.add("at");
    o[palAt]?.scrollIntoView({ block: "nearest" });
  } else if (e.key === "Enter") {
    e.preventDefault();
    palRun(palAt);
  }
};
$("#pall").onclick = (e) => {
  const b = e.target.closest("[data-i]");
  if (b) palRun(+b.dataset.i);
};
function keysPanel() {
  const m = /Mac|iPhone|iPad/.test(navigator.platform) ? "⌘" : "Ctrl ";
  panel(
    "keys",
    "Keyboard shortcuts",
    [
      [
        "Anywhere",
        [
          [m + "K", "Find a file"],
          [m + "⇧P", "Commands"],
          [m + "⇧F", "Search inside files"],
          [m + "Z", "Undo the last file change"],
        ],
      ],
      [
        "In a folder",
        [
          ["↑ ↓", "Move"],
          ["⇧ click", "Select a range"],
          ["Space", "Quick look"],
          ["Enter", "Open"],
          ["F2", "Rename"],
          [m + "C, X, V, D", "Copy, cut, paste, duplicate"],
          [m + "A", "Select everything"],
          ["⌫", "Delete"],
          ["Backspace, " + m + "↑", "Up a folder"],
          [m + "L", "Type a path"],
        ],
      ],
      [
        "In Review",
        [
          ["J K, ↑ ↓", "Next and previous"],
          ["→ ←", "Unfold and fold a task"],
          ["A", "Approve"],
          ["D", "Decline"],
          ["U", "Undo"],
          ["X", "Select"],
          ["/", "Search"],
        ],
      ],
      [
        "While editing",
        [
          [m + "F", "Find and replace"],
          [m + "D", "Select the next match too"],
          [m + "/", "Comment out"],
          [m + "⇧D", "Duplicate the line"],
          ["Alt drag", "Edit several lines at once"],
          [m + "S", "Save now"],
        ],
      ],
    ]
      .map(
        ([h, l]) =>
          `<h4>${h}</h4><dl class="keysl">${l.map(([a, b]) => `<dt><kbd>${a}</kbd></dt><dd>${b}</dd>`).join("")}</dl>`,
      )
      .join(""),
  );
}

Object.assign(ACT, {
  tab: (el) => {
    const k = el.dataset.t,
      same = S.ui.tab === k;
    closePanel();
    E.from = null;
    // Tapping the tab you are on goes to its start.
    if (same && k === "files") return E.path ? ACT.browse() : go("");
    if (same && narrow()) return closeSide();
    tabTo(k);
  },
  moretabs: (el) =>
    menu(el, [
      ...hiddenOf("tabs").map((k) => ({ t: TAB[k][0], i: TAB[k][1], on: S.ui.tab === k, k: k === "review" && waiting().length ? waiting().length + " waiting" : "", f: () => tabTo(k) })),
      "-",
      { t: "Find anything", i: "magnifying-glass", f: () => palette() },
      { t: S.paused ? "Resume all agents" : "Pause all agents", i: S.paused ? "play" : "pause", f: () => pause(!S.paused) },
      { t: "Arrange the tabs", i: "arrows-down-up", f: () => openPrefs("tabs") },
    ]),
  resume: () => pause(false),
  palette: () => {
    if (narrow()) closeSide();
    palette();
  },
  side: (el) => (sideOpen(el.dataset.s) ? closeSide(el.dataset.s) : openSide(el.dataset.s)),
  closepanel: () => closePanel(),
  frame: () => {
    document.body.classList.toggle("framed");
    badges();
    sidesDrawn();
  },
  toastfn: () => {
    $("#toast").hidden = true;
    toastFn?.();
  },
});

// ---------- Events, all in one place
document.addEventListener("click", (e) => {
  if (e.target.id === "shade") {
    closeMenu();
    closePal();
    return;
  }
  if (e.target.id === "veil") return S.ui.tab === "review" && R.from ? ((R.from = null), closeSide()) : closeSide();
  const m = e.target.closest("#menu [data-i]");
  if (m) {
    const x = menuItems[+m.dataset.i];
    closeMenu();
    x.f?.(m.dataset.seg);
    return;
  }
  const a = e.target.closest("[data-act]");
  if (a && !a.disabled) {
    const pn = a.closest(".pane");
    if (pn) F.on = +pn.dataset.pane;
    ACT[a.dataset.act]?.(a, e);
    return;
  }
  const ev = e.target.closest("[data-ev], [data-grp]");
  if (ev) {
    if (held) {
      held = false;
      return;
    }
    const id = ev.dataset.ev,
      g = ev.dataset.grp;
    if (R.sel.size && touchTap) return id ? ACT.evtick({ dataset: { id } }) : ACT.grptick({ dataset: { k: g } });
    if (id) return showEv(id);
    if (S.ui.group === "run") return showEv("run:" + g);
    return ACT.grpopen({ dataset: { k: g } });
  }
  const it = e.target.closest("#panes .row, .cell, .crow"),
    pn = e.target.closest(".pane");
  if (pn && F.on !== +pn.dataset.pane) {
    F.on = +pn.dataset.pane;
    if (!it) return drawFiles();
  }
  if (it) {
    if (e.target.closest("input")) return;
    if (held) {
      held = false;
      return;
    }
    const p = it.dataset.p,
      x = pane(),
      col = it.classList.contains("crow");
    if (inTrash(p)) {
      x.sel.has(p) ? x.sel.delete(p) : x.sel.add(p);
      return drawFiles();
    }
    if (touchTap && x.sel.size && !col) {
      x.sel.has(p) ? x.sel.delete(p) : x.sel.add(p);
      return drawFiles();
    }
    if (touchTap && !(col && isDir(p))) return openPath(p);
    if (col && isDir(p) && !e.metaKey && !e.ctrlKey && !e.shiftKey) {
      x.back.push(x.dir);
      x.dir = p;
      x.sel.clear();
      return drawFiles();
    }
    const twice = e.detail > 1;
    selectRow(p, e);
    if (twice) return openPath(p);
    drawFiles();
    $(".pane.on .list")?.focus({ preventScroll: true });
    return;
  }
  if (
    pn &&
    e.target.closest(".list") &&
    !e.target.closest("button") &&
    pane().sel.size
  ) {
    pane().sel.clear();
    drawFiles();
  }
});
let touchTap = false,
  held = false,
  holdTimer;
document.addEventListener("pointerdown", (e) => {
  touchTap = e.pointerType === "touch";
  held = false;
  const ev = e.target.closest("[data-ev], [data-grp]");
  if (ev && touchTap && !e.target.closest("button"))
    holdTimer = setTimeout(() => {
      held = true;
      navigator.vibrate?.(8);
      ev.dataset.ev ? ACT.evtick({ dataset: { id: ev.dataset.ev } }) : ACT.grptick({ dataset: { k: ev.dataset.grp } });
    }, 460);
  const it = e.target.closest("#panes .row, .cell, .crow");
  if (it && touchTap && !e.target.closest("button, input")) {
    const { clientX: x, clientY: y } = e;
    holdTimer = setTimeout(() => {
      held = true;
      navigator.vibrate?.(8);
      const pn = it.closest(".pane");
      if (pn) F.on = +pn.dataset.pane;
      rowMenu({ x, y }, picked(it));
    }, 460);
  }
});
for (const k of ["pointerup", "pointercancel", "pointermove", "scroll"])
  document.addEventListener(
    k,
    (e) => {
      if (
        k !== "pointermove" ||
        Math.abs(e.movementX) + Math.abs(e.movementY) > 4
      )
        clearTimeout(holdTimer);
    },
    true,
  );
document.addEventListener("contextmenu", (e) => {
  const it = e.target.closest(".row, .cell, .crow, .si[data-drop]"),
    pn = e.target.closest(".pane");
  if (e.target.closest("input, textarea, .CodeMirror, [contenteditable]"))
    return;
  if (it || pn) e.preventDefault();
  if (touchTap) return;
  if (pn) F.on = +pn.dataset.pane;
  if (it?.dataset.p) {
    if (!pane().sel.has(it.dataset.p)) {
      pane().sel = new Set([it.dataset.p]);
      drawFiles();
    }
    rowMenu({ x: e.clientX, y: e.clientY }, [...pane().sel]);
  } else if (it) rowMenu({ x: e.clientX, y: e.clientY }, [it.dataset.drop]);
  else if (pn)
    menu({ x: e.clientX, y: e.clientY }, [
      { t: "New file", i: "file-plus", f: () => ACT.newfile() },
      {
        t: "New folder",
        i: "folder-plus",
        f: () => {
          const p = newItem(target(), "New folder", null);
          F.rename = p;
          drawFiles();
        },
      },
      F.clip && {
        t: "Paste " + count(F.clip.paths),
        i: "clipboard-text",
        f: paste,
      },
      "-",
      { t: "Select everything", i: "selection-all", f: () => ACT.all() },
      { t: "Details", i: "info", f: () => infoPanel([]) },
    ]);
});
document.addEventListener("dragstart", (e) => {
  const it = e.target.closest?.("[draggable][data-p]");
  if (!it || touchTap || narrow()) return e.preventDefault();
  const pn = it.closest(".pane");
  if (pn) F.on = +pn.dataset.pane;
  F.drag = picked(it);
  e.dataTransfer.effectAllowed = "copyMove";
  e.dataTransfer.setData("text/plain", F.drag.join("\n"));
  const g = $("#ghost");
  g.textContent = count(F.drag);
  e.dataTransfer.setDragImage(g, -10, -6);
});
const dropAt = (e) => {
  const d = e.target.closest?.("[data-drop]");
  return d &&
    (F.drag || e.dataTransfer?.types.includes("Files")) &&
    !F.drag?.some((p) => P.under(d.dataset.drop, p))
    ? d
    : null;
};
document.addEventListener("dragover", (e) => {
  const d = dropAt(e);
  $$(".over").forEach((x) => x !== d && x.classList.remove("over"));
  if (d) {
    e.preventDefault();
    e.dataTransfer.dropEffect =
      F.drag && !(e.altKey || e.ctrlKey) ? "move" : "copy";
    d.classList.add("over");
  } else if (e.dataTransfer?.types.includes("Files")) e.preventDefault();
});
document.addEventListener("drop", (e) => {
  const d = dropAt(e);
  $$(".over").forEach((x) => x.classList.remove("over"));
  if (e.dataTransfer?.types.includes("Files") && !F.drag) {
    e.preventDefault();
    const fs = [...e.dataTransfer.files];
    if (fs.length) bringIn(fs, d?.dataset.drop || target());
    return;
  }
  if (!d || !F.drag) return;
  e.preventDefault();
  const to = d.dataset.drop || null;
  if (!to) {
    F.drag = null;
    return toast("Drop it on a place or a folder");
  }
  const cp = e.altKey || e.ctrlKey,
    ps = F.drag,
    o = moveTo(ps, to, cp);
  if (!cp) o.forEach((q, i) => moved(ps[i], q));
  F.drag = null;
  pane().sel.clear();
  drawFiles();
  if (o.length) say(`${cp ? "Copied" : "Moved"} ${count(ps)} to ${P.name(to)}`);
});
document.addEventListener("dragend", () => {
  F.drag = null;
  $$(".over").forEach((x) => x.classList.remove("over"));
});
document.addEventListener("input", (e) => {
  const t = e.target;
  if (t.matches("[data-filter]")) {
    F.on = +t.closest(".pane").dataset.pane;
    pane().q = t.value;
    pane().max = PAGE;
    drawFiles();
  }
  const box = { sideq: [F, "sideQ", drawSide], chatq: [C, "q", drawThreads], rq: [R, "q", drawReview], bq: [B, "q", drawBridge], aq: [A, "q", drawAccess], tq: [A, "tq", drawAccess], "g-new": [A, "test", drawAccess], pq: [X, "q", drawPrefs] }[t.id];
  if (box) {
    box[0][box[1]] = t.value;
    if (t.id === "rq" && !narrow()) R.at = null;
    box[2]();
  }
  if (t.matches("[data-note]")) NOTE[t.dataset.note] = t.value;
  if (t.id === "f-q") findStep(1, true);
  if (t.matches("[data-db]")) {
    (tab() || E.tmp).dq = t.value;
    const at = t.selectionStart;
    redrawDb();
    const n = $("#db-q");
    n.focus();
    n.setSelectionRange(at, at);
  }
});
document.addEventListener("change", (e) => {
  const t = e.target;
  if (t.id === "picker") {
    bringIn([...t.files], target());
    t.value = "";
  }
  if (t.dataset.task != null) {
    const p = t.closest("[data-md]").dataset.md,
      c = tab(p) ? textOf(tab(p)) : node(p).c,
      l = c.split("\n");
    l[+t.dataset.task] = l[+t.dataset.task].replace(
      /\[[ x]\]/i,
      t.checked ? "[x]" : "[ ]",
    );
    editText(p, l.join("\n"));
  }
  if (t.matches("[data-dbg]")) {
    const x = tab() || E.tmp;
    x.group = t.value;
    x.dsort = null;
    redrawDb();
  }
  if (t.dataset.sw) {
    const [k, n] = t.dataset.sw.split(":"),
      on = t.checked,
      f = () => setRule(n, (p) => (p[k] = on), on ? "Deleting allowed" : "Deleting off");
    on ? sure(`Let agents delete in ${n}`, f) : f();
  }
  if (t.id === "power") {
    S.bridge = t.checked;
    log("You", "connect", "");
    S.events.at(-1).text = S.bridge ? "Bridge on" : "Bridge off";
    persist();
    drawBridge();
    badges();
  }
});
document.addEventListener("focusout", (e) => {
  const t = e.target;
  if (t.id === "rename" && F.rename) commitRename(t);
  if (t.dataset?.r && t.isContentEditable) {
    const p = $("table[data-csv]", $("#pv"))?.dataset.csv;
    if (!p) return;
    const sep = P.ext(p) === "tsv" ? "\t" : ",",
      r = parseCSV(textOf(tab(p)), sep),
      v = t.textContent.trim(),
      row = r[+t.dataset.r],
      c = +t.dataset.c;
    if (row && (row[c] ?? "") !== v) {
      while (row.length <= c) row.push("");
      row[c] = v;
      editText(p, toCSV(r, sep));
      const nx = e.relatedTarget?.dataset;
      drawPreview();
      if (nx?.r) $(`#pv td[data-r="${nx.r}"][data-c="${nx.c}"]`)?.focus();
    }
  }
  if (t.dataset?.jp && E.path) {
    const o = JSON.parse(textOf(tab())),
      path = JSON.parse(t.dataset.jp),
      k = path.pop(),
      h = path.reduce((a, b) => a[b], o),
      s = t.textContent,
      was = h[k];
    let v = s;
    if (typeof was !== "string")
      try {
        v = JSON.parse(s);
      } catch {}
    if (v !== was) {
      h[k] = v;
      editText(E.path, JSON.stringify(o, null, 2) + "\n");
      drawPreview();
    }
  }
});
document.addEventListener("submit", (e) => {
  e.preventDefault();
  const f = e.target,
    k = f.dataset.form;
  if (k === "chatname") {
    const c = S.chats.find((x) => x.id === f.dataset.id);
    c.title = $("#cn").value.trim() || c.title;
    persist();
    closePanel();
    drawChat();
  }
  if (k === "pair") {
    const n = $("#cname").value.trim();
    if (!n) return toast("Give this computer a name");
    if (S.computers.some((c) => c.name.toLowerCase() === n.toLowerCase()))
      return toast(`${n} is already on the list`);
    $("#cname").value = "";
    face(`Let ${n} connect`, () => {
      const L = "ABCDEFGHJKMNPQRSTVWXYZ23456789",
        g = () =>
          Array.from(
            { length: 4 },
            () => L[(Math.random() * L.length) | 0],
          ).join("");
      S.pair = { name: n, code: [g(), g(), g()].join("-") };
      S.computers.push({
        id: uid(),
        name: n,
        client: "Claude Code",
        mode: S.ui.newMode,
        seen: Date.now(),
      });
      S.bridge = true;
      persist();
      drawBridge();
      badges();
    });
  }
  if (k === "glob") {
    const i = $("input", f),
      v = i.value.trim(),
      b = e.submitter?.value || "allow",
      n = f.dataset.n;
    if (!v) return;
    A.test = i.value = "";
    const g = () => setRule(n, (p) => p[b].includes(v) || p[b].push(v), (b === "allow" ? "Allowed " : "Blocked ") + v);
    b === "allow" ? sure(`Loosen the rules for ${n}`, g) : g();
  }
  if (k === "place") {
    const n = $("#pname").value.trim(),
      w = badName(n);
    if (w) return toast(w);
    if (node(n) || S.places.some((p) => p.name === n))
      return toast(`${n} is already there`);
    face(`Let agents use ${n}`, () => {
      tx("Add " + n, () => put(n, { t: "d", m: Date.now(), k: Date.now() }));
      S.places.push({
        name: n,
        icon: "folder",
        about: "Picked folder",
        perm: S.ui.newPerm === "ask" ? "write" : S.ui.newPerm,
        ask: S.ui.newPerm !== "write",
        del: false,
        allow: ["**"],
        deny: ["**/.env*", "**/*.pem", "**/*.key"],
      });
      persist();
      closePanel();
      go(n);
    });
  }
});
document.addEventListener("keydown", (e) => {
  const mod = e.metaKey || e.ctrlKey,
    k = e.key.toLowerCase(),
    inText =
      e.target.matches("input, textarea, select, [contenteditable]") ||
      e.target.closest?.(".CodeMirror");
  if (e.target.id === "rename") {
    if (e.key === "Enter") {
      e.preventDefault();
      commitRename(e.target);
    }
    if (e.key === "Escape") {
      commitRename(e.target, true);
    }
    return;
  }
  if (e.target.id === "f-q" || e.target.id === "f-r") {
    if (e.key === "Enter") {
      e.preventDefault();
      e.target.id === "f-r" ? ACT.frep() : findStep(e.shiftKey ? -1 : 1);
    }
    if (e.key === "Escape") ACT.fclose();
  }
  if (e.target.matches("td[contenteditable], [data-jp]") && e.key === "Enter") {
    e.preventDefault();
    e.target.blur();
    return;
  }
  if (e.key === "Escape") {
    if (!$("#pal").hidden) return closePal();
    if (!$("#menu").hidden) return closeMenu();
    if (PANEL.kind) return closePanel();
    if (app.dataset.open) return S.ui.tab === "review" ? ACT.rback() : closeSide();
    if (S.ui.tab === "review" && R.sel.size) return ACT.bulknone();
    if (!inText && pane().sel.size) {
      pane().sel.clear();
      drawFiles();
    }
    return;
  }
  if (!$("#menu").hidden && /^Arrow(Up|Down)$/.test(e.key)) {
    e.preventDefault();
    const b = $$("#menu button"),
      i = b.indexOf(document.activeElement);
    b[(i + (e.key === "ArrowDown" ? 1 : -1) + b.length) % b.length].focus();
    return;
  }
  if (mod && (k === "k" || (k === "p" && !e.shiftKey))) {
    e.preventDefault();
    return palette();
  }
  if (mod && e.shiftKey && k === "p") {
    e.preventDefault();
    return palette(">");
  }
  if (mod && e.shiftKey && k === "f") {
    e.preventDefault();
    showTab("files");
    return searchPanel();
  }
  if (mod && k === "s") {
    e.preventDefault();
    return ACT.save();
  }
  if (S.ui.tab === "review" && !inText && !mod && !(/^( |Enter)$/.test(e.key) && e.target.closest("button, a, summary")) && $("#menu").hidden && $("#pal").hidden) {
    if (reviewKey(e)) e.preventDefault();
    return;
  }
  if (inText || S.ui.tab !== "files") return;
  if (mod && k === "z") {
    e.preventDefault();
    return e.shiftKey ? ACT.redo() : ACT.undo();
  }
  if (E.path) {
    if (mod && k === "f") {
      e.preventDefault();
      ACT.find();
    }
    return;
  }
  const x = pane(),
    l = items(x),
    cur = F.anchor && l.includes(F.anchor) ? l.indexOf(F.anchor) : -1,
    one = x.sel.size === 1 && [...x.sel][0];
  if (/^Arrow/.test(e.key) && !mod) {
    if (e.target.closest("button")) return;
    e.preventDefault();
    const g =
        S.ui.view === "grid"
          ? Math.max(
              1,
              Math.round(
                $(".pane.on .grid")?.clientWidth /
                  ($(".pane.on .cell")?.offsetWidth + 10 || 150),
              ),
            )
          : 1,
      d = {
        ArrowDown: g,
        ArrowUp: -g,
        ArrowRight: S.ui.view === "grid" ? 1 : 0,
        ArrowLeft: S.ui.view === "grid" ? -1 : 0,
      }[e.key];
    const n = l[Math.max(0, Math.min(l.length - 1, cur < 0 ? 0 : cur + d))];
    if (!n) return;
    if (e.shiftKey) {
      x.sel.add(n);
      F.anchor = n;
    } else selectRow(n);
    drawFiles();
    if (PANEL.kind === "look") lookPanel(n);
    $(`.pane.on [data-p="${CSS.escape(n)}"]`)?.scrollIntoView({
      block: "nearest",
    });
    $(".pane.on .list")?.focus({ preventScroll: true });
    return;
  }
  if (e.target.closest("button") && (e.key === "Enter" || e.key === " "))
    return;
  if (e.key === "Enter" && one) {
    e.preventDefault();
    openPath(one);
  } else if (e.key === " " && one) {
    e.preventDefault();
    PANEL.kind === "look"
      ? closePanel()
      : isDir(one)
        ? infoPanel([one])
        : lookPanel(one);
  } else if (e.key === "F2" && one) {
    F.rename = one;
    drawFiles();
  } else if (
    (e.key === "Delete" || (e.key === "Backspace" && mod)) &&
    x.sel.size
  ) {
    e.preventDefault();
    ACT.del();
  } else if (e.key === "Backspace" || (mod && e.key === "ArrowUp")) {
    e.preventDefault();
    ACT.up();
  } else if (mod && k === "a") {
    e.preventDefault();
    x.sel = new Set(l);
    drawFiles();
  } else if (mod && k === "c" && x.sel.size) clip([...x.sel]);
  else if (mod && k === "x" && x.sel.size) clip([...x.sel], true);
  else if (mod && k === "v") paste();
  else if (mod && k === "d" && x.sel.size) {
    e.preventDefault();
    duplicate([...x.sel]);
  } else if (mod && k === "l") {
    e.preventDefault();
    pathEdit();
  } else if (e.key === "?") keysPanel();
  else if (e.key === "/" && !mod) {
    e.preventDefault();
    $(".pane.on [data-filter]")?.focus();
  }
});
// Long lists grow as you reach their end.
document.addEventListener(
  "scroll",
  (e) => {
    const l = e.target;
    if (!l.classList?.contains("list") || l.scrollHeight - l.scrollTop - l.clientHeight > 500) return;
    $(".more[data-act=more], .more[data-act=rmore]", l)?.click();
  },
  true,
);

subs.push((q) => {
  if (q.has("files")) {
    for (const p of F.panes) {
      if (!isDir(p.dir)) p.dir = "";
      p.sel = new Set([...p.sel].filter(node));
    }
    reload();
  }
  // A rename or a drag in progress is left alone.
  if (S.ui.tab === "files") {
    if (F.drag) return;
    drawFiles();
    if (q.has("rules") && E.path) drawEditor();
  } else DRAW[S.ui.tab]?.();
  badges();
});
addEventListener("pagehide", () => {
  E.tabs.forEach((t) => saveNow(t));
  try {
    localStorage.setItem(KEY, JSON.stringify(S));
  } catch {}
});
let wasNarrow = null;
new ResizeObserver(() => {
  const n = narrow();
  app.classList.toggle("is-narrow", n);
  if (n !== wasNarrow) {
    wasNarrow = n;
    if (n && F.split) {
      F.split = false;
      F.panes = [pane()];
      F.on = 0;
    }
    if (S) {
      delete app.dataset.open;
      badges();
      sidesDrawn();
      if (S.ui.tab === "files" && E.path) drawEditor();
    }
  }
  E.cm?.refresh();
}).observe(app);

// What a day or a bar stands for, next to the pointer.
const tip = $("#tip");
document.addEventListener("pointerover", (e) => {
  const t = e.target.closest?.("[data-tip]");
  tip.hidden = !t;
  if (!t) return;
  tip.textContent = t.dataset.tip;
  const r = t.getBoundingClientRect(),
    a = app.getBoundingClientRect();
  tip.style.left = Math.max(8, Math.min(a.width - tip.offsetWidth - 8, r.left - a.left + r.width / 2 - tip.offsetWidth / 2)) + "px";
  tip.style.top = r.top - a.top - tip.offsetHeight - 6 + "px";
});

function start(d) {
  load();
  look.host = document.documentElement.getAttribute("data-theme");
  look();
  const h = location.hash.slice(1);
  app.classList.toggle("is-narrow", narrow());
  S.ui.tab = TAB[h] ? h : S.ui.start !== "last" ? S.ui.start : TAB[S.ui.tab] ? S.ui.tab : "files";
  if (d?.ui) Object.assign(C, d.ui);
  if (d?.open && node(d.open)) openFile(d.open);
  const k = S.ui.tab;
  showTab(k);
  if (k === "files" && !E.path && !narrow()) pane().dir = "Atlas/src";
  tabTo(k);
}
addEventListener("hashchange", () => {
  const h = location.hash.slice(1);
  if (TAB[h] && h !== S.ui.tab) tabTo(h);
});
window.claude?.hot?.snapshot(() => ({ open: E.path, ui: { draft: C.draft, attach: C.attach } }));
window.claude?.hot?.ready
  ? window.claude.hot.ready(start)
  : start(window.claude?.hot?.data ?? {});
