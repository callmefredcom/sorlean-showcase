// Margin Dental Laboratory: a case board on SORlean's API. This file draws the board and sends requests. It holds no
// rule: which cases a person sees, what an action answers and why it is refused all come from the database. The lists
// it offers (steps, restorations, materials, reasons) are read from the contract the installation generates.
(function () {
  "use strict";
  const SLUG = "dentallab";
  const API = "/" + SLUG;
  const $ = (id) => document.getElementById(id);
  const st = {
    seats: [], seat: null, me: {}, users: {}, counts: {}, cases: [], parties: {}, setting: null, turnarounds: [],
    invoices: null, enums: {}, args: {}, about: null, calls: 0, filter: "all", open: null, view: "board"
  };
  // display only: the colour a shade tab is drawn in
  const SHADES = { A1: "#F2E6CC", A2: "#ECDBB6", A3: "#E4CDA0", "A3.5": "#DABD88", A4: "#CCA870", B1: "#F3EAD2", B2: "#EDDFB9",
    B3: "#E1CB92", C1: "#E4DCC8", C2: "#D7CBAE", C3: "#C8B995", D2: "#E5D8C2", D3: "#D9C8A9" };

  // ---- small helpers
  function h(tag, attrs, ...kids) {
    const el = document.createElement(tag);
    for (const k in attrs || {}) {
      const v = attrs[k];
      if (v == null || v === false) continue;
      if (k === "class") el.className = v;
      else if (k === "text") el.textContent = v;
      else if (k.slice(0, 2) === "on") el.addEventListener(k.slice(2), v);
      else el.setAttribute(k, v === true ? "" : v);
    }
    add(el, kids);
    return el;
  }
  function add(el, kids) {
    kids.forEach((c) => {
      if (c == null || c === false) return;
      if (Array.isArray(c)) add(el, c);
      else el.appendChild(typeof c === "string" || typeof c === "number" ? document.createTextNode(String(c)) : c);
    });
  }
  function svg(tag, attrs, ...kids) {
    const el = document.createElementNS("http://www.w3.org/2000/svg", tag);
    for (const k in attrs || {}) if (attrs[k] != null) el.setAttribute(k, attrs[k]);
    kids.forEach((c) => { if (c != null) el.appendChild(typeof c === "string" ? document.createTextNode(c) : c); });
    return el;
  }
  const iso = (d) => d.getFullYear() + "-" + String(d.getMonth() + 1).padStart(2, "0") + "-" + String(d.getDate()).padStart(2, "0");
  const today = () => iso(new Date());
  const plusDays = (n) => { const d = new Date(); d.setDate(d.getDate() + n); return iso(d); };
  const days = (date) => Math.round((new Date(date + "T00:00:00") - new Date(today() + "T00:00:00")) / 86400000);
  const short = (date) => date ? new Date(date + "T00:00:00").toLocaleDateString("en-GB", { day: "numeric", month: "short" }) : "";
  const long = (date) => date ? new Date(date + "T00:00:00").toLocaleDateString("en-GB", { weekday: "short", day: "numeric", month: "short", year: "numeric" }) : "none";
  const label = (s) => { const t = String(s || "").replace(/_/g, " "); return t.charAt(0).toUpperCase() + t.slice(1); };
  const first = (name) => String(name || "").split(" ")[0];
  const initials = (name) => String(name || "").split(" ").map((w) => w.charAt(0)).join("").slice(0, 2).toUpperCase();
  const amount = (n) => Number(n).toLocaleString("en-GB", { minimumFractionDigits: 2, maximumFractionDigits: 2 });
  const userName = (id) => id == null ? "Not assigned" : st.users[id] || "Technician " + id;
  const practice = (c) => st.parties[c.party_id] || "Practice " + c.party_id;
  const byId = (id) => st.cases.find((c) => c.id === id);

  function toast(text, refused) {
    const t = h("div", { class: "toast" + (refused ? " refused" : ""), text: text });
    $("toasts").appendChild(t);
    setTimeout(() => t.remove(), 3600);
  }

  // ---- the API: every call is logged on the wire
  function api(method, path, body, opts) {
    opts = opts || {};
    const seat = opts.open ? null : opts.seat || st.seat;
    const headers = { Accept: "application/json" };
    if (seat) headers.Authorization = "Bearer " + seat.key;
    if (body !== undefined) headers["Content-Type"] = "application/json";
    const rehearse = method !== "GET";
    if (rehearse) headers.Prefer = "dry-run";
    const t0 = performance.now();
    return fetch(path, { method: method, headers: headers, body: body === undefined ? undefined : JSON.stringify(body) }).then((res) =>
      res.text().then((text) => {
        let data = null;
        try { data = text ? JSON.parse(text) : null; } catch (e) { data = { detail: text.slice(0, 300) }; }
        const out = { ok: res.ok, status: res.status, data: data, rehearsed: res.headers.get("Preference-Applied") === "dry-run" };
        logCall(method, path, body, out, Math.round(performance.now() - t0), rehearse, seat, opts.show);
        return out;
      })
    ).catch(() => {
      const out = { ok: false, status: 0, data: { code: "network", detail: "The request did not reach the server." }, rehearsed: false };
      logCall(method, path, body, out, Math.round(performance.now() - t0), rehearse, seat);
      return out;
    });
  }
  function shown(data) {   // long lists are cut on the wire, never in what the page uses
    if (data && Array.isArray(data.data) && data.data.length > 2) {
      return { data: data.data.slice(0, 2), "…": (data.data.length - 2) + " more rows" };
    }
    return data;
  }
  function logCall(method, path, body, out, ms, rehearse, seat, show) {
    st.calls += 1;
    const refused = !out.ok, d = out.data || {};
    const curl = "curl -X " + method + " '" + location.origin + path + "'" +
      (seat ? " \\\n  -H \"Authorization: Bearer $KEY\"" : "") +
      (rehearse ? " \\\n  -H \"Prefer: dry-run\"" : "") +
      (body !== undefined ? " \\\n  -H \"Content-Type: application/json\" \\\n  -d '" + JSON.stringify(body) + "'" : "");
    const why = refused ? (d.code || "error") : method !== "GET" ? (out.rehearsed ? "rehearsed, rolled back" : "committed") : "";
    $("wire-count").textContent = st.calls + (st.calls === 1 ? " call" : " calls");
    $("wire-last").replaceChildren(
      h("span", { class: "verb", text: method }), " " + path + " ",
      h("span", { class: "status" + (refused ? " refused" : ""), text: String(out.status) }), why ? " " + why : "");
    const copy = h("button", { class: "copy", type: "button", text: "Copy as curl", onclick: () => {
      const done = () => toast("Copied. Put your own key in $KEY.");
      if (navigator.clipboard && navigator.clipboard.writeText) navigator.clipboard.writeText(curl).then(done, () => toast("Select the text to copy it.", true));
      else toast("Select the text to copy it.", true);
    } });
    const item = h("li", null, h("details", { class: "call" + (refused ? " is-refused" : ""), open: method !== "GET" },
      h("summary", null,
        h("span", { class: "verb", text: method }),
        h("span", { class: "path", text: path }),
        h("span", { class: "status" + (refused ? " refused" : ""), text: out.status + " · " + ms + " ms" }),
        h("span", { class: "as", text: seat ? "as " + seat.login : "no key" }),
        why ? h("span", { class: "why" + (refused ? " refused" : ""), text: refused ? why + (d.detail ? ": " + d.detail : "") : why }) : null),
      h("div", { class: "call-grid" },
        h("div", null, h("div", { class: "eyebrow" }, "Request", copy), h("pre", { text: curl })),
        h("div", null, h("div", { class: "eyebrow", text: refused ? "Refusal (application/problem+json)" : "Answer" }),
          h("pre", { text: JSON.stringify(show ? show(out.data) : shown(out.data), null, 2) })))));
    $("calls").insertBefore(item, $("calls").firstChild);
  }

  // an action's answer, inline: what it returned, or the refusal with its code, message, hint and field
  function answer(r, okView) {
    if (r.ok) {
      return h("div", { class: "answer ok", role: "status" },
        h("div", { class: "answer-head" }, h("span", { class: "code", text: String(r.status) }), h("b", { text: "Accepted" })),
        okView(r.data),
        h("p", { class: "hint", text: r.rehearsed ? "Rehearsed: the database ran it and answered, then rolled back. Nothing was saved." : "Saved." }));
    }
    const d = r.data || {};
    return h("div", { class: "answer refused", role: "alert" },
      h("div", { class: "answer-head" },
        h("span", { class: "code", text: r.status + " " + (d.code || "") }),
        h("b", { text: r.status === 403 ? "Not allowed" : r.status === 404 ? "Not found for you" : "Refused by the database" }),
        d.field ? h("span", { class: "field-tag", text: "field: " + d.field }) : null),
      h("p", { class: "detail", text: d.detail || "" }),
      d.hint ? h("p", { class: "hint", text: d.hint }) : null);
  }
  // marks the input a refusal names, with the message beside it
  function fieldErrors(form, r) {
    form.querySelectorAll(".field.invalid").forEach((f) => { f.classList.remove("invalid"); f.querySelector(".err").textContent = ""; });
    const name = !r.ok && r.data && r.data.field;
    const f = name && form.querySelector('.field[data-field="' + name + '"]');
    if (f) { f.classList.add("invalid"); f.querySelector(".err").textContent = r.data.detail || ""; }
  }
  let serial = 0;
  function field(name, text, control) {
    serial += 1;
    control.id = "f-" + name + "-" + serial;
    return h("div", { class: "field", "data-field": name }, h("label", { for: control.id, text: text }), control, h("div", { class: "err" }));
  }
  function select(options, blank) {
    return h("select", null, blank != null ? h("option", { value: "", text: blank }) : null,
      options.map((o) => Array.isArray(o) ? h("option", { value: o[0], text: o[1] }) : h("option", { value: o, text: label(o) })));
  }
  function chips(title, list) {
    return h("div", { class: "try" }, h("span", { class: "eyebrow", text: title }),
      list.map((p) => h("button", { type: "button", class: "chip", text: p[0], onclick: p[1] })));
  }

  // ---- what is drawn of a case
  function urgency(c) {
    if (c.state === "shipped") return { k: "done", text: "✓ " + short(c.shipped_on) };
    const d = days(c.due_on);
    const text = d < 0 ? -d + " d late" : d === 0 ? "due today" : d === 1 ? "tomorrow" : "in " + d + " d";
    return { k: c.state === "on_hold" ? "held" : d < 0 ? "late" : d <= 1 ? "now" : d <= 4 ? "week" : "later", text: text };
  }
  function swatch(shade) {
    if (!shade) return h("span", { class: "shade none", text: "no shade" });
    const sw = h("span", { class: "swatch", "aria-hidden": "true" });
    sw.style.background = SHADES[shade] || "#E8E0CF";
    return h("span", { class: "shade" }, sw, shade);
  }
  const UPPER = [18, 17, 16, 15, 14, 13, 12, 11, 21, 22, 23, 24, 25, 26, 27, 28];
  const LOWER = [48, 47, 46, 45, 44, 43, 42, 41, 31, 32, 33, 34, 35, 36, 37, 38];
  function toothStrip(teeth) {   // both arches as two rows of ticks, the teeth of the case filled
    const g = svg("svg", { class: "strip", viewBox: "0 0 168 15", "aria-hidden": "true", focusable: "false" });
    [UPPER, LOWER].forEach((row, r) => row.forEach((t, i) => {
      g.appendChild(svg("rect", { x: i * 10 + (i > 7 ? 8 : 0), y: r * 9, width: 8, height: 6, rx: 1.5, class: teeth.indexOf(t) >= 0 ? "on" : "off" }));
    }));
    return g;
  }
  function toothChart(teeth) {   // the two arches seen from the front of the open mouth
    const g = svg("svg", { class: "chart", viewBox: "8 -6 304 248", role: "img",
      "aria-label": teeth.length ? "Tooth chart: " + teeth.join(", ") : "Tooth chart: full arch, no single tooth recorded" });
    g.appendChild(svg("line", { x1: 160, y1: 6, x2: 160, y2: 230, class: "midline" }));
    g.appendChild(svg("text", { x: 72, y: 122, class: "side" }, "R"));
    g.appendChild(svg("text", { x: 248, y: 122, class: "side", "text-anchor": "end" }, "L"));
    [[UPPER, 1], [LOWER, -1]].forEach((arch) => arch[0].forEach((t, i) => {
      const a = Math.PI - (i + 0.5) * Math.PI / 16, up = arch[1], kind = t % 10;
      const rx = 112, ry = 84, base = up > 0 ? 110 : 126, cx = 160 + rx * Math.cos(a), cy = base - up * ry * Math.sin(a);
      const w = kind >= 6 ? 15 : kind >= 4 ? 13 : 12.5, d = kind >= 6 ? 18 : kind >= 4 ? 15.5 : 14;
      const rot = Math.atan2(-up * ry * Math.cos(a), -rx * Math.sin(a)) * 180 / Math.PI;
      const on = teeth.indexOf(t) >= 0;
      g.appendChild(svg("rect", { x: (cx - w / 2).toFixed(1), y: (cy - d / 2).toFixed(1), width: w, height: d, rx: kind >= 4 ? 4 : 5, class: "tooth" + (on ? " on" : ""),
        transform: "rotate(" + rot.toFixed(1) + " " + cx.toFixed(1) + " " + cy.toFixed(1) + ")" }));
      if (on) {
        g.appendChild(svg("text", { x: (160 + (rx + 20) * Math.cos(a)).toFixed(1), y: (base - up * (ry + 19) * Math.sin(a) + 3.5).toFixed(1),
          class: "tooth-no", "text-anchor": "middle" }, String(t)));
      }
    }));
    return g;
  }
  function card(c, withState) {
    const u = urgency(c), original = c.original_id && byId(c.original_id);
    return h("button", { class: "card u-" + u.k + (c.check_result === "failed" ? " failed" : ""), type: "button", "data-ref": c.reference,
      "aria-current": st.open === c.id ? "true" : null, onclick: () => openCase(c.id) },
      h("span", { class: "c-top" }, h("span", { class: "ref", text: c.reference }), h("span", { class: "due num", text: u.text })),
      h("span", { class: "c-what" }, label(c.restoration), h("span", { class: "sep", text: " · " }), label(c.material).toLowerCase()),
      h("span", { class: "c-mid" }, swatch(c.shade), h("span", { class: "teeth num", text: c.teeth.length ? c.teeth.join(" ") : "full arch" })),
      toothStrip(c.teeth),
      h("span", { class: "c-foot" }, h("span", { class: "practice", text: practice(c) }),
        withState ? h("span", { class: "pill s-" + c.state, text: label(c.state) }) : null,
        h("span", { class: "who-dot" + (c.owner_id == null ? " none" : ""), title: userName(c.owner_id), text: c.owner_id == null ? "?" : initials(userName(c.owner_id)) })),
      c.check_result === "failed" ? h("span", { class: "flag", text: "Quality check failed" }) : null,
      c.state === "on_hold" ? h("span", { class: "flag quiet", text: "Held at " + label(c.held_state).toLowerCase() }) : null,
      c.original_id ? h("span", { class: "remake", text: "Remake of " + (original ? original.reference : "case " + c.original_id) }) : null);
  }

  // ---- data
  function load() {
    $("view").replaceChildren(h("p", { class: "loading", text: "Asking the database…" }));
    return Promise.all([
      api("GET", API + "/lab_cases?limit=200"),
      api("GET", "/core/parties?is_customer=true&limit=200"),
      api("GET", API + "/settings"),
      api("GET", API + "/turnarounds"),
      api("GET", "/accounting/journal_entries?type=customer_invoice&state=draft&limit=50")
    ]).then((r) => {
      st.cases = r[0].ok ? r[0].data.data : [];
      st.parties = {};
      (r[1].ok ? r[1].data.data : []).forEach((p) => { st.parties[p.id] = p.name; });
      st.setting = r[2].ok && r[2].data.data.length ? r[2].data.data[0] : null;
      st.turnarounds = r[3].ok ? r[3].data.data : [];
      st.invoices = r[4];
    });
  }
  function stateList() {
    if (st.enums.state) return st.enums.state;
    const seen = [];
    st.cases.forEach((c) => { if (seen.indexOf(c.state) < 0) seen.push(c.state); });
    return seen;
  }
  function sorted(list) {
    return list.slice().sort((a, b) => {
      if ((a.state === "shipped") !== (b.state === "shipped")) return a.state === "shipped" ? 1 : -1;
      if (a.state === "shipped") return a.shipped_on < b.shipped_on ? 1 : -1;
      return a.due_on < b.due_on ? -1 : a.due_on > b.due_on ? 1 : a.reference < b.reference ? -1 : 1;
    });
  }

  // ---- the board: one column per state on a wide screen, one queue on a phone
  function viewBoard() {
    const states = stateList(), open = st.cases.filter((c) => c.state !== "shipped" && c.state !== "on_hold");
    const figures = [
      ["In progress", open.length, ""],
      ["Late", open.filter((c) => days(c.due_on) < 0).length, "late"],
      ["Due by tomorrow", open.filter((c) => { const d = days(c.due_on); return d >= 0 && d <= 1; }).length, "now"],
      ["On hold", st.cases.filter((c) => c.state === "on_hold").length, "held"],
      ["Shipped", st.cases.filter((c) => c.state === "shipped").length, "done"]
    ];
    const head = h("div", { class: "board-head" },
      h("div", { class: "figures" }, figures.map((f) => h("div", { class: "figure " + f[2] }, h("b", { class: "num", text: String(f[1]) }), h("span", { text: f[0] })))),
      h("div", { class: "legend", "aria-label": "Due date colours" }, h("span", { class: "eyebrow", text: "Due" }),
        [["late", "late"], ["now", "today, tomorrow"], ["week", "within 4 days"], ["later", "later"]].map((l) => h("span", { class: "key u-" + l[0], text: l[1] }))),
      h("button", { class: "btn", type: "button", id: "new-case", text: "New case", onclick: newCase }));
    const cols = h("div", { class: "board" }, states.map((s, i) => {
      const list = sorted(st.cases.filter((c) => c.state === s));
      return h("section", { class: "col col-" + s, "aria-label": label(s) },
        h("header", { class: "col-head" }, h("span", { class: "step num", text: String(i + 1).padStart(2, "0") }), h("h2", { text: label(s) }),
          h("span", { class: "n num", text: String(list.length) })),
        list.length ? h("div", { class: "stack" }, list.map((c) => card(c, false))) : h("p", { class: "none", text: "No case" }));
    }));
    cols.style.setProperty("--cols", String(states.length));
    const filtered = sorted(st.cases.filter((c) => st.filter === "all" || c.state === st.filter));
    const queue = h("div", { class: "queue" },
      h("div", { class: "filters", role: "group", "aria-label": "Filter by step" },
        [["all", "All", st.cases.length]].concat(states.map((s) => [s, label(s), st.cases.filter((c) => c.state === s).length])).map((f) =>
          h("button", { class: "filter", type: "button", "aria-pressed": String(st.filter === f[0]), onclick: () => { st.filter = f[0]; viewBoard(); } },
            f[1], h("span", { class: "n num", text: String(f[2]) })))),
      filtered.length ? h("div", { class: "stack" }, filtered.map((c) => card(c, true))) : h("p", { class: "none", text: "No case at this step." }));
    $("view").replaceChildren(head, st.cases.length ? cols : null, st.cases.length ? queue
      : h("p", { class: "empty", text: "The database returned no case for this person." }));
  }

  // ---- the case sheet
  function openCase(id) {
    const c = byId(id);
    if (!c) { toast("That case is not on the board you see.", true); return; }
    st.open = id;
    document.querySelectorAll(".card[aria-current]").forEach((el) => el.removeAttribute("aria-current"));
    document.querySelectorAll('.card[data-ref="' + c.reference + '"]').forEach((el) => el.setAttribute("aria-current", "true"));
    const u = urgency(c), original = c.original_id && byId(c.original_id), remake = st.cases.find((x) => x.original_id === c.id);
    const close = h("button", { class: "icon", type: "button", "aria-label": "Close the case", text: "×", onclick: closeCase });
    const facts = [
      ["Practice", practice(c)], ["Patient code", c.patient_code || "none"], ["Technician", userName(c.owner_id)],
      ["Received", long(c.received_on)], ["Due", long(c.due_on)], c.state === "shipped" ? ["Shipped", long(c.shipped_on)] : ["Urgency", u.text]
    ];
    $("sheet").replaceChildren(
      h("header", { class: "sheet-head" },
        h("div", null, h("span", { class: "eyebrow", text: label(c.restoration) + " · " + label(c.material).toLowerCase() }),
          h("h2", { class: "ref", id: "sheet-title", text: c.reference })),
        h("span", { class: "pill s-" + c.state, text: label(c.state) }), close),
      h("div", { class: "sheet-body" },
        c.original_id ? h("p", { class: "linked" }, "Remake of ",
          original ? h("button", { class: "link", type: "button", text: original.reference, onclick: () => openCase(original.id) }) : "case " + c.original_id,
          " · reason: " + label(c.remake_reason).toLowerCase() + (c.remake_note ? ". " + c.remake_note : "")) : null,
        remake ? h("p", { class: "linked" }, "Remade as ", h("button", { class: "link", type: "button", text: remake.reference, onclick: () => openCase(remake.id) }),
          " · reason: " + label(remake.remake_reason).toLowerCase()) : null,
        h("div", { class: "sheet-top" },
          h("dl", { class: "facts" }, facts.map((f) => h("div", null, h("dt", { text: f[0] }), h("dd", { class: f[0] === "Urgency" ? "num u-" + u.k : "", text: f[1] })))),
          h("figure", { class: "chart-box" }, toothChart(c.teeth),
            h("figcaption", null, swatch(c.shade), h("span", { class: "num", text: c.teeth.length ? "Teeth " + c.teeth.join(", ") : "Full arch" })))),
        c.check_result ? h("p", { class: "note " + c.check_result }, h("b", { text: "Quality check " + c.check_result }),
          " by " + (c.checker_name || "someone") + (c.check_note ? ": " + c.check_note : "")) : null,
        c.state === "on_hold" ? h("p", { class: "note held" }, h("b", { text: "On hold at " + label(c.held_state).toLowerCase() }), c.hold_note ? ": " + c.hold_note : "") : null,
        advanceForm(c), remakeForm(c), directForm(c)));
    // on a wide screen the sheet sits under the bars, so the seats stay in reach
    $("sheet").style.setProperty("--head", Math.max(0, Math.round(document.querySelector(".sub").getBoundingClientRect().bottom)) + "px");
    $("sheet").hidden = false;
    document.body.classList.add("sheet-open");
    close.focus();
  }
  function closeCase() {
    const c = st.open && byId(st.open);
    $("sheet").hidden = true;
    $("sheet").replaceChildren();
    document.body.classList.remove("sheet-open");
    st.open = null;
    document.querySelectorAll(".card[aria-current]").forEach((el) => el.removeAttribute("aria-current"));
    const back = c && Array.from(document.querySelectorAll('.card[data-ref="' + c.reference + '"]')).find((el) => el.offsetParent);
    if (back) back.focus();
  }

  function advanceForm(c) {
    const a = st.args.advance || {};
    const to = select(a.to || [], "The next step (none sent)"), check = select(a.check_result || [], "None sent");
    const note = h("input", { type: "text", placeholder: "What was found, or why it is held" });
    const box = h("div", { class: "answer-slot" });
    const send = h("button", { class: "btn primary", type: "submit", text: "Advance the case" });
    const set = (t, k, n) => { to.value = t; check.value = k; note.value = n; };
    const form = h("form", { class: "panel", "data-form": "advance", novalidate: true },
      h("h3", null, "Move the case ", h("code", { text: "lab_case_advance" })),
      h("div", { class: "grid2" }, field("to", "Send it to", to), field("check_result", "Quality check", check)),
      field("note", "Note", note),
      chips("Fill in", [
        ["The next step", () => set("", "", "")],
        ["Skip a step", () => set(c.state === "finishing" || c.state === "quality_check" ? "milling" : "shipped", "", "")],
        ["Ship with no check", () => set("shipped", "", "")],
        ["Pass the check", () => set("", "passed", "Contacts, margins and shade good.")],
        ["Fail the check", () => set("", "failed", "Open margin on the distal side.")],
        ["Put on hold", () => set("on_hold", "", "Waiting for a new scan from the practice.")]
      ]),
      send, box);
    form.addEventListener("submit", (e) => {
      e.preventDefault();
      const body = { lab_case_id: c.id };
      if (to.value) body.to = to.value;
      if (check.value) body.check_result = check.value;
      if (note.value.trim()) body.note = note.value.trim();
      send.disabled = true;
      api("POST", API + "/actions/lab_case_advance", body).then((r) => {
        send.disabled = false;
        fieldErrors(form, r);
        box.replaceChildren(answer(r, (d) => h("p", { class: "detail" }, c.reference + " would now be at ", h("b", { text: label(d.result).toLowerCase() }), ".")));
      });
    });
    return form;
  }

  function remakeForm(c) {
    const a = st.args.remake || {};
    const reason = select(a.reason || [], null), note = h("input", { type: "text", placeholder: "What went wrong" }), due = h("input", { type: "date" });
    const box = h("div", { class: "answer-slot" });
    const send = h("button", { class: "btn", type: "submit", text: "Open a remake" });
    const form = h("form", { class: "panel", "data-form": "remake", novalidate: true },
      h("h3", null, "Make it again ", h("code", { text: "lab_case_remake" })),
      h("div", { class: "grid2" }, field("reason", "Reason", reason), field("due_on", "Due on (optional)", due)),
      field("note", "Note", note),
      chips("Fill in", [
        ["Shade, with a note", () => { reason.value = "shade"; note.value = "Too light against the neighbouring teeth."; due.value = ""; }],
        ["Other, no note", () => { reason.value = "other"; note.value = ""; due.value = ""; }],
        ["Due tomorrow", () => { reason.value = "fit"; note.value = ""; due.value = plusDays(1); }]
      ]),
      send, box);
    form.addEventListener("submit", (e) => {
      e.preventDefault();
      const body = { lab_case_id: c.id, reason: reason.value };
      if (note.value.trim()) body.note = note.value.trim();
      if (due.value) body.due_on = due.value;
      send.disabled = true;
      api("POST", API + "/actions/lab_case_remake", body).then((r) => {
        send.disabled = false;
        fieldErrors(form, r);
        box.replaceChildren(answer(r, (d) => h("p", { class: "detail" }, "A new case, id ", h("b", { text: String(d.result) }), ", would be opened for the same practice and technician, linked to " + c.reference + ".")));
      });
    });
    return form;
  }

  // the same row written without the actions: the database answers those too
  function directForm(c) {
    const box = h("div", { class: "answer-slot" });
    const write = (body) => api("PATCH", API + "/lab_cases/" + c.id, body).then((r) => {
      box.replaceChildren(answer(r, (d) => h("p", { class: "detail" }, "The row would read: technician ", h("b", { text: userName(d.owner_id) }), ", due ", h("b", { text: long(d.due_on) }), ".")));
    });
    const people = st.seats.filter((s) => s.kind !== "agent" && st.me[s.login]);
    return h("div", { class: "panel", "data-form": "direct" },
      h("h3", null, "Write the row directly ", h("code", { text: "PATCH lab_cases/" + c.id })),
      h("div", { class: "try" },
        h("button", { type: "button", class: "chip", text: "Set the state to shipped", onclick: () => write({ state: "shipped" }) }),
        h("button", { type: "button", class: "chip", text: "Due tomorrow", onclick: () => write({ due_on: plusDays(1) }) }),
        people.map((s) => h("button", { type: "button", class: "chip", text: "Assign to " + first(s.name), onclick: () => write({ owner_id: st.me[s.login].id }) }))),
      box);
  }

  // ---- a new case: a form in a modal, focus kept inside, Escape closes
  function modal(title, lede, content, focusEl) {
    const back = $("modal"), opener = document.activeElement;
    const close = () => { back.hidden = true; back.replaceChildren(); document.removeEventListener("keydown", key); if (opener && opener.focus) opener.focus(); };
    const box = h("div", { class: "modal", role: "dialog", "aria-modal": "true", "aria-labelledby": "m-title" },
      h("header", null, h("h3", { id: "m-title", text: title }), h("button", { class: "icon", type: "button", "aria-label": "Close", text: "×", onclick: close })),
      h("p", { class: "lede", text: lede }), content);
    function key(e) {
      if (e.key === "Escape") close();
      if (e.key === "Tab") {
        const f = Array.from(box.querySelectorAll("button, input, select, textarea, a[href]")).filter((el) => !el.disabled);
        const i = f.indexOf(document.activeElement);
        if (e.shiftKey && i <= 0) { e.preventDefault(); f[f.length - 1].focus(); }
        else if (!e.shiftKey && i === f.length - 1) { e.preventDefault(); f[0].focus(); }
      }
    }
    back.replaceChildren(box);
    back.hidden = false;
    back.onclick = (e) => { if (e.target === back) close(); };
    document.addEventListener("keydown", key);
    (focusEl || box.querySelector("input, select, button")).focus();
  }
  function newCase() {
    const e = st.enums, people = st.seats.filter((s) => s.kind !== "agent" && st.me[s.login]);
    const party = select(Object.keys(st.parties).map((id) => [id, st.parties[id]]), null);
    const ref = h("input", { type: "text", value: "MDL-2422" });
    const restoration = select(e.restoration || [], null), material = select(e.material || [], null);
    const shade = select((e.shade || []).filter(Boolean).map((s) => [s, s]), "None");
    const teeth = h("input", { type: "text", value: "24, 25, 26", inputmode: "numeric" });
    const owner = select(people.map((s) => [String(st.me[s.login].id), s.name]), "Not assigned");
    const due = h("input", { type: "date", value: plusDays(21) });
    const box = h("div", { class: "answer-slot" });
    const send = h("button", { class: "btn primary", type: "submit", text: "Create the case" });
    const form = h("form", { class: "panel flat", "data-form": "new", novalidate: true },
      h("div", { class: "grid2" }, field("party_id", "Practice", party), field("reference", "Reference", ref)),
      h("div", { class: "grid2" }, field("restoration", "Restoration", restoration), field("material", "Material", material)),
      h("div", { class: "grid2" }, field("shade", "Shade", shade), field("teeth", "Teeth (two-digit numbers)", teeth)),
      h("div", { class: "grid2" }, field("owner_id", "Technician", owner), field("due_on", "Due on", due)),
      chips("Fill in", [["Due tomorrow", () => { due.value = plusDays(1); }], ["Due in three weeks", () => { due.value = plusDays(21); }]]
        .concat(people.map((s) => ["Give it to " + first(s.name), () => { owner.value = String(st.me[s.login].id); }]))),
      send, box);
    form.addEventListener("submit", (ev) => {
      ev.preventDefault();
      const body = { party_id: Number(party.value), reference: ref.value.trim(), restoration: restoration.value, material: material.value,
        teeth: teeth.value.split(/[^0-9]+/).filter(Boolean).map(Number), due_on: due.value };
      if (shade.value) body.shade = shade.value;
      if (owner.value) body.owner_id = Number(owner.value);
      send.disabled = true;
      api("POST", API + "/lab_cases", body).then((r) => {
        send.disabled = false;
        fieldErrors(form, r);
        box.replaceChildren(answer(r, (d) => h("p", { class: "detail" }, "Case ", h("b", { text: d.reference }), " would be received today, at ",
          h("b", { text: label(d.state).toLowerCase() }), ", for " + userName(d.owner_id) + ".")));
      });
    });
    modal("New case", "A plain POST to /dentallab/lab_cases. The turnaround and the technician's maximum are triggers on the table, so they answer here as well.", form, party);
  }

  // ---- month-end: the invoices, the thresholds the rules read, the benches
  function viewOffice() {
    const inv = st.invoices, rows = inv && inv.ok ? inv.data.data : [];
    const invoices = h("section", { class: "block" },
      h("h2", { text: "Invoices waiting to be posted" }),
      h("p", { class: "lede", text: "The laboratory invoices each practice once a month. Posting is SORlean's own action; this company's hook on its event holds an invoice while one of the practice's cases has failed its quality check." }),
      inv && !inv.ok ? answer(inv, () => null)
        : rows.length ? h("ul", { class: "invoices" }, rows.map((e) => {
          const box = h("div", { class: "answer-slot" });
          const failed = st.cases.filter((c) => c.party_id === e.party_id && c.check_result === "failed");
          return h("li", null,
            h("div", { class: "inv" },
              h("div", { class: "inv-who" }, h("b", { text: st.parties[e.party_id] || "Practice " + e.party_id }),
                h("span", { text: (e.ref || "Invoice") + " · draft" }),
                failed.length ? h("span", { class: "flag", text: failed.map((c) => c.reference).join(", ") + ": quality check failed" }) : null),
              h("div", { class: "inv-total num" }, amount(e.net_total), h("span", { text: "before tax" })),
              h("button", { class: "btn", type: "button", text: "Post", "data-party": st.parties[e.party_id] || "", onclick: () => {
                api("POST", "/accounting/actions/journal_entry_post", { journal_entry_id: e.id }).then((r) => {
                  box.replaceChildren(answer(r, (d) => h("p", { class: "detail" }, "The invoice would be posted as ", h("b", { text: String(d.result) }), ". Every rule passed, this company's own included.")));
                });
              } })),
            box);
        })) : h("p", { class: "none", text: "No draft invoice." }));

    const active = st.cases.filter((c) => c.state !== "shipped" && c.state !== "on_hold" && c.owner_id != null);
    const owners = [];
    active.forEach((c) => { if (owners.indexOf(c.owner_id) < 0) owners.push(c.owner_id); });
    const max = st.setting ? st.setting.max_active_cases : null;
    const settingBox = h("div", { class: "answer-slot" });
    const benches = h("section", { class: "block" },
      h("h2", { text: "Benches" }),
      h("p", { class: "lede", text: "Cases in progress per technician, on the board this person sees." + (max ? " The maximum is " + max + ", read from dentallab.settings." : "") }),
      owners.length ? h("ul", { class: "benches" }, owners.map((id) => {
        const n = active.filter((c) => c.owner_id === id).length;
        const bar = h("span", { class: "bar" + (max && n >= max ? " full" : "") }, h("i"));
        bar.firstChild.style.width = Math.min(100, max ? n / max * 100 : 0) + "%";
        return h("li", null, h("span", { class: "bench-name", text: userName(id) }), bar, h("span", { class: "num", text: n + (max ? " / " + max : "") }));
      })) : h("p", { class: "none", text: "No case in progress." }),
      st.setting ? h("div", { class: "try" }, h("span", { class: "eyebrow", text: "Try" }),
        h("button", { class: "chip", type: "button", text: "Raise the maximum to 99", onclick: () => {
          api("PATCH", API + "/settings/" + st.setting.id, { max_active_cases: 99 }).then((r) => {
            settingBox.replaceChildren(answer(r, (d) => h("p", { class: "detail" }, "The maximum would be ", h("b", { text: String(d.max_active_cases) }), ". Only the lab manager may change it.")));
          });
        } })) : null,
      settingBox);

    const turn = h("section", { class: "block" },
      h("h2", { text: "Minimum turnaround" }),
      h("p", { class: "lede", text: "Working days, Monday to Friday, between the day a case is received and its due date. Read from dentallab.turnarounds; a due date inside it is refused." }),
      st.turnarounds.length ? h("table", { class: "table" },
        h("thead", null, h("tr", null, h("th", { text: "Restoration" }), h("th", { class: "r", text: "Working days" }))),
        h("tbody", null, st.turnarounds.slice().sort((a, b) => a.min_working_days - b.min_working_days).map((t) =>
          h("tr", null, h("td", { text: label(t.restoration) }), h("td", { class: "r num", text: String(t.min_working_days) })))))
        : h("p", { class: "none", text: "None set." }),
      h("button", { class: "btn", type: "button", text: "New case", onclick: newCase }));
    $("view").replaceChildren(h("div", { class: "office" }, invoices, h("div", { class: "office-side" }, benches, turn)));
  }

  function viewAbout() {
    const a = st.about || {}, adds = a.adds || {};
    $("view").replaceChildren(h("div", { class: "about" },
      h("section", { class: "block" },
        h("p", { class: "eyebrow", text: "SORlean showcase · dental laboratory" }),
        h("h1", { text: "The board shows the cases. The database decides which one may move." }),
        h("p", { class: "lede", text: "Margin Dental Laboratory makes crowns, bridges and dentures for dental practices. This page is its own front end: static files that call SORlean's API. It holds no rule. Every refusal you see is PostgreSQL's answer, and the same answer reaches an agent or curl." }),
        h("div", { class: "links" },
          h("a", { class: "btn primary", href: $("source").href, rel: "noopener", text: "Read the SQL" }),
          h("a", { class: "btn", href: "/showcase", text: "All examples" }),
          h("a", { class: "btn", href: "/", text: "What is SORlean" }))),
      h("section", { class: "block" },
        h("h2", { text: "Added to SORlean for this laboratory" }),
        h("ol", { class: "rules" }, (a.rules || []).map((t) => h("li", { text: t }))),
        adds.tables ? h("p", { class: "adds num", text: adds.tables + " tables · " + adds.actions + " actions · " + adds.hooks + " hook · " + adds.roles + " roles · " + adds.assertions + " test assertions" }) : null),
      h("section", { class: "block" },
        h("h2", { text: "Four seats, one API" }),
        h("ul", { class: "seat-list" }, st.seats.map((s) => h("li", null,
          h("b", { text: s.name }), h("span", { text: s.description }),
          h("span", { class: "num", text: (st.counts[s.login] == null ? "…" : st.counts[s.login]) + " cases" })))))));
  }

  // ---- routing, seats, chrome
  function route() {
    const v = (location.hash.replace(/^#\/?/, "") || "board").split("/")[0];
    st.view = v === "office" || v === "about" ? v : "board";
    document.querySelectorAll("#views a[data-view]").forEach((a) => {
      if (a.dataset.view === st.view) a.setAttribute("aria-current", "page"); else a.removeAttribute("aria-current");
    });
    if (!st.seat) return;
    if (st.view === "office") viewOffice(); else if (st.view === "about") viewAbout(); else viewBoard();
  }
  function roleName(s) {
    if (s.kind === "agent") return "AI agent";
    const r = (s.roles || []).find((x) => x.indexOf(SLUG + "_") === 0);
    return r ? "Lab " + r.slice(SLUG.length + 1) : "Staff";
  }
  function drawSeats() {
    $("seats").replaceChildren(...st.seats.map((s) =>
      h("button", { class: "seat", type: "button", role: "radio", "aria-checked": String(s === st.seat), title: s.description, "data-login": s.login, onclick: () => signIn(s) },
        h("b", { text: s.kind === "agent" ? "Agent" : first(s.name) }),
        h("small", { text: roleName(s) }),
        h("span", { class: "n num", text: st.counts[s.login] == null ? "·" : String(st.counts[s.login]) }))));
  }
  function drawWho() {
    const s = st.seat, me = st.me[s.login] || {}, order = ["read", "write", "admin"];
    const grant = (domain) => {
      const best = (me.permissions || []).filter((x) => x.domain === domain || x.domain === "*").sort((a, b) => order.indexOf(b.level) - order.indexOf(a.level))[0];
      return h("span", { class: "grant" + (best ? "" : " no") }, domain + ": ", h("b", { text: best ? best.level + ", " + best.scope : "no access" }));
    };
    $("who").replaceChildren(h("b", { text: s.name }), h("span", { class: "role", text: roleName(s) }),
      h("span", { class: "desc", text: s.description }), grant(SLUG), grant("accounting"));
  }
  function signIn(seat) {
    if (st.open) closeCase();
    st.seat = seat; st.filter = "all";
    drawSeats(); drawWho();
    return load().then(() => { st.counts[seat.login] = st.cases.length; drawSeats(); route(); });
  }

  function start() {
    $("today").textContent = long(today());
    window.addEventListener("hashchange", route);
    document.addEventListener("keydown", (e) => { if (e.key === "Escape" && $("modal").hidden && st.open) closeCase(); });
    $("wire-toggle").addEventListener("click", () => {
      const open = $("wire-body").hidden;
      $("wire-body").hidden = !open;
      $("wire-toggle").setAttribute("aria-expanded", String(open));
      $("wire").classList.toggle("open", open);
      $("wire-toggle").querySelector(".wire-open").textContent = open ? "Close" : "Open";
    });

    api("GET", "/heads/index.json", undefined, { open: true }).then((r) => {
      st.about = (r.ok && Array.isArray(r.data) ? r.data : []).find((e) => e.slug === SLUG) || null;
      if (st.about && st.about.source) $("source").href = st.about.source;
      if (st.view === "about" && st.seat) viewAbout();
    });
    // the lists the forms offer come from the contract this installation generated from the schema
    const contract = api("GET", "/openapi/domains/" + SLUG + ".json", undefined, { open: true,
      show: (d) => ({ paths: Object.keys((d && d.paths) || {}), "…": "the whole contract of the domain" }) }).then((r) => {
      if (!r.ok) return;
      const props = (((r.data.components || {}).schemas || {}).DentallabLabCase || {}).properties || {};
      Object.keys(props).forEach((k) => { if (props[k].enum) st.enums[k] = props[k].enum.filter((v) => v != null); });
      const args = (name) => {
        const op = (r.data.paths || {})[API + "/actions/" + name], out = {};
        const p = op ? op.post.requestBody.content["application/json"].schema.properties : {};
        Object.keys(p).forEach((k) => { if (p[k].enum) out[k] = p[k].enum; });
        return out;
      };
      st.args = { advance: args("lab_case_advance"), remake: args("lab_case_remake") };
    });
    const seats = api("GET", "/demo/users?showcase=" + SLUG, undefined, { open: true,
      show: (d) => Array.isArray(d) ? d.map((u) => Object.assign({}, u, { key: "(a demo key, left out of the wire)" })) : d });
    Promise.all([seats, contract]).then((r) => {
      if (!r[0].ok || !r[0].data.length) throw new Error("no seats");
      st.seats = r[0].data;
      drawSeats();
      // who each seat is: its user id names the technician on a card, its grants say what it may do
      return Promise.all(st.seats.map((s) => api("GET", "/me", undefined, { seat: s }).then((m) => {
        if (m.ok) { st.me[s.login] = Object.assign({ id: m.data.user.id }, m.data); st.users[m.data.user.id] = s.name; }
      })));
    }).then(() => {
      const phone = window.matchMedia("(max-width: 760px)").matches;
      return signIn(st.seats.find((s) => (phone ? /bruno$/ : /ingrid$/).test(s.login)) || st.seats[0]);
    }).then(() => {
      // the same request as each other seat: the number of cases the database returns to each person
      st.seats.filter((s) => s !== st.seat).forEach((s) => {
        api("GET", API + "/lab_cases?limit=200", undefined, { seat: s }).then((r) => {
          if (st.counts[s.login] == null) st.counts[s.login] = r.ok ? r.data.data.length : 0;
          drawSeats();
          if (st.view === "about") viewAbout();
        });
      });
    }).catch(() => {
      $("view").replaceChildren(h("p", { class: "empty", text: "No demo seats here. This front end signs in with the seats of a SORlean showcase; on your own installation it would take your key." }));
    });
    route();
  }
  start();
})();
