// Ashdown & Pryce: a law firm's docket on SORlean's API. This file sets the page and sends requests. It holds no
// rule: what a reader sees, what an action answers and why it is refused all come from the database.
(function () {
  "use strict";
  var SLUG = "lawfirm";
  var $ = function (id) { return document.getElementById(id); };
  var state = { seats: [], seat: null, me: null, matters: [], sides: {}, entries: [], names: {}, users: {}, setting: null,
                invoices: null, invoicesProblem: null, counts: {}, calls: 0, sel: null, about: null, ledgerAll: false };
  var AREAS = { corporate: "Corporate", commercial: "Commercial", employment: "Employment", property: "Property", disputes: "Disputes",
                intellectual_property: "Intellectual property", insolvency: "Insolvency" };
  var SIDES = { opposing: "Opposing party", co_defendant: "Co-defendant", witness: "Witness", expert: "Expert", insurer: "Insurer", other: "Other party" };
  var ROLES = { lawfirm_manager: "partner", lawfirm_fee_earner: "fee earner", lawfirm_reader: "reader", agent_readonly: "read-only agent" };

  // ---- small helpers
  function h(tag, attrs) {
    var el = document.createElement(tag), i, k, c;
    for (k in attrs || {}) {
      if (attrs[k] == null || attrs[k] === false) continue;
      if (k === "class") el.className = attrs[k];
      else if (k === "text") el.textContent = attrs[k];
      else if (k.slice(0, 2) === "on") el.addEventListener(k.slice(2), attrs[k]);
      else el.setAttribute(k, attrs[k] === true ? "" : attrs[k]);
    }
    for (i = 2; i < arguments.length; i++) {
      c = arguments[i];
      if (c == null || c === false) continue;
      if (Array.isArray(c)) c.forEach(function (x) { if (x != null && x !== false) el.appendChild(typeof x === "string" ? document.createTextNode(x) : x); });
      else el.appendChild(typeof c === "string" ? document.createTextNode(c) : c);
    }
    return el;
  }
  function fill(el) {   // replace an element's children, flattening lists and leaving out what is absent
    var out = [];
    (function add(c) { if (Array.isArray(c)) c.forEach(add); else if (c != null && c !== false) out.push(c); })(Array.prototype.slice.call(arguments, 1));
    el.replaceChildren.apply(el, out);
  }
  function today() { return new Date().toISOString().slice(0, 10); }   // the database's day (UTC)
  function addDays(n) { return new Date(Date.now() + n * 86400000).toISOString().slice(0, 10); }
  function days(date) { return Math.round((new Date(today() + "T00:00:00Z") - new Date(String(date).slice(0, 10) + "T00:00:00Z")) / 86400000); }
  function nice(date, short) {
    return date ? new Date(String(date).slice(0, 10) + "T00:00:00Z").toLocaleDateString("en-GB", { day: "numeric", month: short ? "short" : "long", year: "numeric", timeZone: "UTC" }) : "";
  }
  function dur(min) {
    min = Number(min) || 0;
    var hh = Math.floor(min / 60), mm = min % 60;
    return hh ? hh + " h" + (mm ? " " + String(mm).padStart(2, "0") : "") : mm + " min";
  }
  function money(n) { return "£" + Number(n).toLocaleString("en-GB", { minimumFractionDigits: 2, maximumFractionDigits: 2 }); }
  function first(name) { return String(name || "").split(" ")[0]; }
  function plural(n, one, many) { return n + " " + (n === 1 ? one : many); }
  function roleOf(seat) {
    var r = (seat.roles || []).filter(function (c) { return ROLES[c]; })[0];
    return ROLES[r] || seat.kind;
  }
  function toast(text, refused) {
    var t = h("div", { class: "toast" + (refused ? " refused" : ""), text: text });
    $("toasts").appendChild(t);
    setTimeout(function () { t.remove(); }, 4200);
  }

  // ---- the API: every call is set down on the wire
  function api(method, path, body, opts) {
    opts = opts || {};
    var seat = opts.seat || state.seat;
    var headers = { Authorization: "Bearer " + seat.key, Accept: "application/json" };
    if (body !== undefined) headers["Content-Type"] = "application/json";
    var rehearse = method !== "GET";
    if (rehearse) headers.Prefer = "dry-run";
    var t0 = performance.now();
    return fetch(path, { method: method, headers: headers, body: body === undefined ? undefined : JSON.stringify(body) }).then(function (res) {
      return res.text().then(function (text) {
        var data = null;
        try { data = text ? JSON.parse(text) : null; } catch (e) { data = { detail: text.slice(0, 300) }; }
        var out = { ok: res.ok, status: res.status, data: data, rehearsed: res.headers.get("Preference-Applied") === "dry-run" };
        if (!opts.quiet) out.n = logCall(method, path, body, out, Math.round(performance.now() - t0), rehearse, seat);
        return out;
      });
    });
  }
  function logCall(method, path, body, out, ms, rehearse, seat) {
    state.calls += 1;
    var n = state.calls;
    $("n-wire").textContent = n;
    $("wire-empty").hidden = true;
    var refused = !out.ok, d = out.data || {};
    var curl = "curl -X " + method + " \"" + location.origin + path + "\" \\\n  -H \"Authorization: Bearer $KEY\"" +
      (rehearse ? " \\\n  -H \"Prefer: dry-run\"" : "") +
      (body !== undefined ? " \\\n  -H \"Content-Type: application/json\" \\\n  -d '" + JSON.stringify(body).replace(/'/g, "'\\''") + "'" : "");
    var shown = out.data && Array.isArray(out.data.data) && out.data.data.length > 3
      ? { data: out.data.data.slice(0, 3), "…": (out.data.data.length - 3) + " more rows" } : out.data;
    var copy = h("button", { class: "linklike", type: "button", text: "Copy as curl", onclick: function () {
      if (navigator.clipboard) navigator.clipboard.writeText(curl).then(function () { toast("Copied. Put your own key in $KEY."); }, function () { toast("The browser kept the clipboard closed: select the text instead.", true); });
      else toast("The browser kept the clipboard closed: select the text instead.", true);
    } });
    var item = h("li", { id: "call-" + n }, h("details", { class: "call" + (refused ? " refused" : ""), open: method !== "GET" },
      h("summary", null,
        h("span", { class: "c-no", text: "No. " + n }),
        h("span", { class: "c-verb", text: method }),
        h("span", { class: "c-path", text: path }),
        h("span", { class: "c-status", text: out.status + (refused ? " " + (d.code || "error") : "") }),
        h("span", { class: "c-ms", text: ms + " ms" })),
      h("div", { class: "c-body" },
        h("div", null,
          h("p", { class: "c-label" }, "Request, as " + seat.login + " ", copy),
          h("pre", { text: curl })),
        h("div", null,
          h("p", { class: "c-label", text: refused ? "Refusal (application/problem+json)" : method !== "GET" ? (out.rehearsed ? "Answer: ran in the database, then rolled back" : "Answer: committed") : "Answer" }),
          h("pre", { text: JSON.stringify(shown, null, 2) })))));
    $("calls").insertBefore(item, $("calls").firstChild);
    return n;
  }

  // ---- what the database answers, set as a notice: the refusal with its code, hint and field, or the result
  function notice(r, okView) {
    var foot = h("p", { class: "n-foot" }, r.n ? h("a", { href: "#call-" + r.n, text: "Call No. " + r.n + " on the wire" }) : null);
    if (r.ok) {
      return h("div", { class: "notice granted", role: "status" }, okView(r.data),
        h("p", { class: "n-seal", text: r.rehearsed ? "Rehearsed: the database ran it and answered, then rolled it back. Nothing was kept." : "Recorded." }), foot);
    }
    var d = r.data || {}, code = d.code || "error";
    var head = /^conflict_/.test(code) ? "Notice of Conflict" : r.status === 403 ? "Not Permitted" : r.status === 404 ? "Not on this Reader's Docket" : "Refused";
    return h("div", { class: "notice refused", role: "alert", "data-code": code },
      h("p", { class: "n-head", text: head }),
      h("p", { class: "n-body", text: d.detail || "" }),
      d.hint ? h("p", { class: "n-hint" }, h("span", { class: "sc", text: "Remedy. " }), d.hint) : null,
      h("p", { class: "n-code" }, r.status + " ", h("b", { text: code }), d.field ? " · field " + d.field : ""),
      foot);
  }
  function put(box, node) { box.replaceChildren(node); if (node.scrollIntoView) node.scrollIntoView({ block: "nearest", behavior: "smooth" }); }

  // ---- a decision is taken in a modal: focus kept inside, Escape closes
  function modal(title, lede, body, buttons) {
    var back = $("modal"), opener = document.activeElement, box = h("div", { class: "m-answer" });
    function close() { back.hidden = true; back.replaceChildren(); document.removeEventListener("keydown", key); if (opener && opener.focus) opener.focus(); }
    function key(e) {
      if (e.key === "Escape") { close(); return; }
      if (e.key !== "Tab") return;
      var f = Array.prototype.slice.call(back.querySelectorAll("button, textarea, input, a[href]")), i = f.indexOf(document.activeElement);
      e.preventDefault();
      f[(i + (e.shiftKey ? f.length - 1 : 1)) % f.length].focus();
    }
    var bar = h("div", { class: "m-bar" }, h("button", { class: "btn", type: "button", text: "Close", onclick: close }),
      buttons.map(function (b) { return h("button", { class: "btn primary", type: "button", text: b.label, onclick: function () { b.run(box); } }); }));
    back.replaceChildren(h("div", { class: "modal", role: "dialog", "aria-modal": "true", "aria-labelledby": "m-title" },
      h("h3", { id: "m-title", text: title }), h("p", { class: "m-lede", text: lede }), body, box, bar));
    back.hidden = false;
    back.onclick = function (e) { if (e.target === back) close(); };
    document.addEventListener("keydown", key);
    (back.querySelector("textarea, input") || bar.lastChild).focus();
  }

  // ---- data: one reader's view of the firm
  function rows(r) { return r.ok && r.data && Array.isArray(r.data.data) ? r.data.data : []; }
  function load() {
    return api("GET", "/me").then(function (me) {
      state.me = me.ok ? me.data : { user: {}, permissions: [] };
      var c = state.me.user && state.me.user.company_id;
      state.reads = (state.me.permissions || []).some(function (p) { return p.domain === "accounting" || p.domain === "*"; });
      return Promise.all([
        api("GET", "/" + SLUG + "/matters?limit=200&order=reference"),
        api("GET", "/" + SLUG + "/matter_parties?limit=500"),
        api("GET", "/" + SLUG + "/time_entries?limit=1000&order=-worked_on"),
        api("GET", "/" + SLUG + "/settings"),
        // fee notes are asked for when GET /me lists a grant on accounting; without one the page says so, and offers to ask anyway
        state.reads ? invoices() : Promise.resolve(null),
        api("GET", "/core/parties?company_id=" + c + "&limit=500&fields=id,name", undefined, { quiet: true }),
        api("GET", "/core/app_users?company_id=" + c + "&limit=100&fields=id,login,party_id", undefined, { quiet: true })
      ]);
    }).then(function (r) {
      state.matters = rows(r[0]);
      state.sides = {};
      rows(r[1]).forEach(function (s) { (state.sides[s.matter_id] = state.sides[s.matter_id] || []).push(s); });
      state.entries = rows(r[2]);
      state.setting = rows(r[3])[0] || null;
      state.invoices = r[4] && r[4].ok ? rows(r[4]) : null;
      state.invoicesProblem = r[4] && !r[4].ok ? r[4] : null;
      state.names = {};
      rows(r[5]).forEach(function (p) { state.names[p.id] = p.name; });
      state.users = {};
      rows(r[6]).forEach(function (u) { state.users[u.id] = state.names[u.party_id] || u.login; });
    });
  }
  function invoices() { return api("GET", "/accounting/journal_entries?type=customer_invoice&order=-id&limit=100&fields=id,name,state,party_id,net_total,invoiced_on"); }
  function byId(id) { return state.matters.filter(function (m) { return String(m.id) === String(id); })[0]; }
  function byRef(refs) { return state.matters.filter(function (m) { return refs.indexOf(m.reference) >= 0; })[0]; }
  function client(m) { return state.names[m.party_id] || "Client"; }
  function opposing(m) { return (state.sides[m.id] || []).filter(function (s) { return s.side === "opposing"; }); }
  function earner(id) { var n = state.users[id] || "", p = n.split(" "); return p.length > 1 ? p[0].charAt(0) + ". " + p.slice(1).join(" ") : n; }
  function entriesOf(m) { return state.entries.filter(function (t) { return t.matter_id === m.id; }); }
  function unbilled(list) { return list.filter(function (t) { return !t.billed_on; }); }
  function minutes(list) { return list.reduce(function (a, t) { return a + Number(t.minutes); }, 0); }
  // a matter is cited the way a law report cites it: the client v. the other side, or Re the subject
  function cite(m) {
    var o = opposing(m);
    return o.length ? client(m) + " v. " + (state.names[o[0].party_id] || "another") + (o.length > 1 ? " and another" : "") : "Re " + client(m);
  }

  // ---- the docket
  function docketRow(m) {
    var list = entriesOf(m), open = unbilled(list);
    var small = m.state === "proposed" ? "waiting " + plural(days(m.created_at), "day", "days")
      : m.state === "closed" ? "closed " + nice(m.closed_on, true)
      : open.length ? dur(minutes(open)) + " unbilled" : "billed to date";
    return h("li", null, h("a", { class: "row", href: "#/matter/" + m.id, "aria-current": state.sel === m.id ? "true" : null },
      h("span", { class: "r-ref", text: m.reference }),
      h("span", { class: "r-case" },
        h("i", { text: cite(m) }),
        h("span", { class: "r-title", text: m.title }),
        h("span", { class: "r-meta", text: (AREAS[m.practice_area] || m.practice_area) + " · " + earner(m.owner_id) + (m.conflict_waiver_reason ? " · under waiver" : "") })),
      h("span", { class: "r-state " + m.state }, h("b", { text: m.state }), h("small", { text: small }))));
  }
  function drawDocket() {
    var groups = [
      ["proposed", "Awaiting the conflict check", function (a, b) { return a.created_at < b.created_at ? -1 : 1; }],
      ["open", "Open matters", function (a, b) { return a.reference < b.reference ? 1 : -1; }],
      ["closed", "Closed", function (a, b) { return a.closed_on < b.closed_on ? 1 : -1; }]];
    var parts = [h("h2", { class: "rule-head", text: "The Docket" })];
    if (!state.matters.length) {
      parts.push(h("p", { class: "empty", text: "No matter is on this reader's docket: the database returned none." }));
    }
    groups.forEach(function (g) {
      var list = state.matters.filter(function (m) { return m.state === g[0]; }).sort(g[2]);
      if (!list.length) return;
      parts.push(h("h3", { class: "group" }, g[1], h("span", { class: "g-n", text: String(list.length) })));
      parts.push(h("ol", { class: "rows" }, list.map(docketRow)));
    });
    $("docket").replaceChildren.apply($("docket"), parts);
  }

  // ---- one matter: its parties, its conflict check, its time
  function drawMatter() {
    var m = byId(state.sel), el = $("matter");
    if (!m) {
      el.replaceChildren(h("h2", { class: "rule-head", text: "The Matter" }),
        h("p", { class: "empty", text: state.matters.length ? "Choose a matter from the docket." : "Nothing to read here as this reader." }));
      return;
    }
    var list = entriesOf(m), open = unbilled(list), sides = state.sides[m.id] || [];
    var facts = m.state === "proposed" ? "Proposed " + nice(m.created_at) + ", and waiting for its conflict check since."
      : m.state === "open" ? "Open since " + nice(m.opened_on) + "."
      : "Opened " + nice(m.opened_on) + ", closed " + nice(m.closed_on) + ".";
    var checkBox = h("div", { class: "answer", id: "check-answer" }), timeBox = h("div", { class: "answer", id: "time-answer" }),
        ledgerBox = h("div", { class: "answer", id: "ledger-answer" }), sideBox = h("div", { class: "answer", id: "side-answer" });

    // the conflict check
    var waiver = h("textarea", { id: "f-waiver", rows: "2", placeholder: "Left empty, the matter takes the ordinary check." });
    var fWaiver = h("div", { class: "field" }, h("label", { for: "f-waiver", text: "Waiver reason, in writing (a partner's to give)" }), waiver, h("p", { class: "err" }));
    var check = h("form", { class: "form", novalidate: true },
      h("p", { class: "f-lede", text: "Opening a matter is one action, lawfirm.matter_open. The database reads every matter of the firm, whoever asks, and answers." }),
      fWaiver,
      h("div", { class: "f-bar" },
        h("button", { class: "btn primary", type: "submit", text: "Put it to the conflict check" }),
        h("button", { class: "linklike", type: "button", text: "write a waiver", onclick: function () { waiver.value = "Both clients have consented in writing, and the two matters share no confidential information."; waiver.focus(); } })));
    check.addEventListener("submit", function (e) { e.preventDefault(); openMatter(m, waiver.value); });

    // time recorded
    var shown = state.ledgerAll ? list : list.slice(0, 8);
    var ledger = list.length ? h("table", { class: "ledger" },
      h("thead", null, h("tr", null, h("th", { text: "Day" }), h("th", { class: "num", text: "Time" }), h("th", { text: "Narrative" }))),
      h("tbody", null, shown.map(function (t) {
        var inv = t.billed_on && state.invoices ? state.invoices.filter(function (i) { return i.id === t.billed_entry_id; })[0] : null;
        return h("tr", { class: t.billed_on ? "billed" : "" },
          h("td", { class: "day", text: nice(t.worked_on, true).replace(/ \d{4}$/, days(t.worked_on) > 300 ? "$&" : "") }),
          h("td", { class: "num", text: dur(t.minutes) }),
          h("td", null, t.narrative,
            h("span", { class: "l-meta" }, earner(t.fee_earner_id) + " · " + (t.billed_on ? "billed " + nice(t.billed_on, true) + (inv && inv.name ? ", " + inv.name : "") : "unbilled") + " · ",
              h("button", { class: "linklike", type: "button", text: "amend", "aria-label": "Amend the entry of " + nice(t.worked_on, true), onclick: function () { amend(m, t); } }), " · ",
              h("button", { class: "linklike", type: "button", text: "strike out", "aria-label": "Strike out the entry of " + nice(t.worked_on, true), onclick: function () { strike(m, t); } }))));
      }))) : h("p", { class: "empty", text: m.state === "proposed" ? "No time: a proposed matter takes none." : "No time recorded." });
    var more = list.length > shown.length ? h("button", { class: "linklike more", type: "button", text: "Show all " + list.length + " entries", onclick: function () { state.ledgerAll = true; drawMatter(); } }) : null;

    var me = state.me.user.id, mine = state.entries.filter(function (t) { return t.fee_earner_id === me && t.worked_on === today(); });
    var fDay = h("input", { type: "date", id: "f-day", value: today() }), fMin = h("input", { type: "number", id: "f-min", inputmode: "numeric", step: "6", value: "60" });
    var fNar = h("textarea", { id: "f-nar", rows: "2" });
    fNar.value = "Telephone conference with the client on next steps";
    var time = h("form", { class: "form", novalidate: true, id: "time-form" },
      h("p", { class: "f-lede", text: "One action, lawfirm.time_entry_log, as the reader. Recorded today by this reader, all matters together: " + dur(minutes(mine)) +
        (state.setting ? " of " + Number(state.setting.daily_max_hours) + " h." : ".") }),
      h("div", { class: "two" },
        h("div", { class: "field", "data-field": "worked_on" }, h("label", { for: "f-day", text: "Day worked" }), fDay, h("p", { class: "err" })),
        h("div", { class: "field", "data-field": "minutes" }, h("label", { for: "f-min", text: "Minutes" }), fMin, h("p", { class: "err" }))),
      h("div", { class: "field", "data-field": "narrative" }, h("label", { for: "f-nar", text: "Narrative, as the client will read it" }), fNar, h("p", { class: "err" })),
      h("p", { class: "try" }, h("span", { class: "sc", text: "Or try: " }),
        h("button", { class: "linklike", type: "button", text: "tomorrow", onclick: function () { fDay.value = addDays(1); } }), ", ",
        h("button", { class: "linklike", type: "button", text: "no minutes", onclick: function () { fMin.value = "0"; } }), ", ",
        h("button", { class: "linklike", type: "button", text: "a one-word narrative", onclick: function () { fNar.value = "Call"; } }), ", ",
        h("button", { class: "linklike", type: "button", text: "an eleven-hour day", onclick: function () { fMin.value = "660"; } })),
      h("div", { class: "f-bar" }, h("button", { class: "btn primary", type: "submit", text: "Record the time" })));
    time.addEventListener("submit", function (e) { e.preventDefault(); logTime(m, time); });

    fill(el,
      h("a", { class: "back", href: "#/", text: "‹ The docket" }),
      h("h2", { class: "rule-head", text: "The Matter" }),
      h("p", { class: "kicker" }, h("span", { class: "ref", text: m.reference }), " · " + (AREAS[m.practice_area] || m.practice_area) + " · ", h("b", { class: "st " + m.state, text: m.state })),
      h("h3", { class: "headline", text: cite(m) }),
      h("p", { class: "deck", text: m.title }),
      h("p", { class: "standfirst" }, "For ", h("span", { class: "sc", text: client(m) }), ", in the care of ", h("span", { class: "sc", text: state.users[m.owner_id] || "a fee earner" }), ". " + facts + " " +
        (list.length ? plural(list.length, "entry", "entries") + " of time, " + dur(minutes(list)) + " in all, " + (open.length ? dur(minutes(open)) + " of it unbilled." : "all of it billed.") : "")),
      h("dl", { class: "parties" },
        h("dt", { text: "Client" }), h("dd", { text: client(m) }),
        sides.map(function (s) { return [h("dt", { text: SIDES[s.side] || s.side }), h("dd", { text: state.names[s.party_id] || "A party" })]; }).reduce(function (a, b) { return a.concat(b); }, [])),
      m.conflict_waiver_reason ? h("div", { class: "waiver" },
        h("p", { class: "w-head", text: "Opened under a partner's waiver" }),
        h("p", null, h("span", { class: "sc", text: "The conflict. " }), m.conflict_found + "."),
        h("p", null, h("span", { class: "sc", text: "The reason. " }), m.conflict_waiver_reason),
        h("p", { class: "w-by", text: "Waived by " + (state.users[m.conflict_waived_by] || "a partner") + ", " + nice(m.opened_on) + "." })) : null,

      h("h4", { class: "sub", text: "The conflict check" }), check, checkBox,
      h("h4", { class: "sub", text: "Time recorded" }), ledger, more, ledgerBox,
      h("h4", { class: "sub", text: "Record time" }), time, timeBox,
      h("h4", { class: "sub", text: "By the side door" }),
      h("p", { class: "f-lede", text: "Four ways round the actions. Each is a plain request any client could send; the database answers each." }),
      h("ul", { class: "doors" },
        h("li", null, h("button", { class: "linklike", type: "button", id: "door-state", text: "Write the state directly", onclick: function () { door(m, "state"); } }), h("span", { text: " PATCH state = closed" })),
        h("li", null, h("button", { class: "linklike", type: "button", id: "door-client", text: "Change the client", onclick: function () { door(m, "client"); } }), h("span", { text: " PATCH party_id" })),
        h("li", null, h("button", { class: "linklike", type: "button", id: "door-opposing", text: "Add an opposing party", onclick: function () { door(m, "opposing"); } }), h("span", { text: " POST matter_parties" })),
        h("li", null, h("button", { class: "linklike", type: "button", id: "door-close", text: "Close the matter", onclick: function () { door(m, "close"); } }), h("span", { text: " POST actions/matter_close" }))),
      sideBox);
  }

  // ---- the requests. Each sends what the reader asked and sets down the answer.
  function openMatter(m, reason) {
    var body = { matter_id: m.id };
    if (String(reason || "").trim()) body.waiver_reason = reason;
    return api("POST", "/" + SLUG + "/actions/matter_open", body).then(function (r) {
      var f = $("f-waiver") && $("f-waiver").parentNode;
      if (f) { f.classList.toggle("invalid", !r.ok && r.data && r.data.field === "waiver_reason"); f.querySelector(".err").textContent = !r.ok && r.data && r.data.field === "waiver_reason" ? r.data.detail : ""; }
      put($("check-answer"), notice(r, function (d) {
        var res = d.result || {}, waived = res.conflict_check === "waived";
        return h("div", null,
          h("p", { class: "n-head", text: waived ? "Opened under Waiver" : "Certificate of Clearance" }),
          h("p", { class: "n-body", text: waived ? "Matter " + res.reference + " would stand open from " + nice(res.opened_on) + ", the conflict set aside by a partner and recorded on the matter."
            : "No conflict was found among the firm's matters. Matter " + res.reference + " would stand open from " + nice(res.opened_on) + "." }),
          waived ? h("p", { class: "n-hint" }, h("span", { class: "sc", text: "Set aside. " }), (res.conflicts || []).join("; ") + ".") : null,
          waived ? h("p", { class: "n-hint" }, h("span", { class: "sc", text: "The reason. " }), res.waiver_reason || "") : null);
      }));
    });
  }
  function logTime(m, form) {
    var body = { matter_id: m.id, worked_on: $("f-day").value, minutes: Number($("f-min").value || 0), narrative: $("f-nar").value };
    return api("POST", "/" + SLUG + "/actions/time_entry_log", body).then(function (r) {
      Array.prototype.forEach.call(form.querySelectorAll(".field"), function (f) {
        var hit = !r.ok && r.data && r.data.field === f.getAttribute("data-field");
        f.classList.toggle("invalid", hit);
        f.querySelector(".err").textContent = hit ? r.data.detail : "";
      });
      put($("time-answer"), notice(r, function (d) {
        var res = d.result || {};
        return h("div", null,
          h("p", { class: "n-head", text: "Time Recorded" }),
          h("p", { class: "n-body", text: dur(res.minutes) + " on matter " + res.matter + " for " + nice(res.worked_on) + ". That day would then stand at " +
            dur(res.day_minutes) + " for this reader, of " + dur(res.day_maximum_minutes) + " allowed." }));
      }));
    });
  }
  function amend(m, t) {
    var text = h("textarea", { id: "m-nar", rows: "3" });
    text.value = t.narrative;
    modal("Amend a narrative", "The entry of " + dur(t.minutes) + " on " + nice(t.worked_on) + ". A plain PATCH on the row: the database allows it until the entry is billed.",
      h("div", { class: "field" }, h("label", { for: "m-nar", text: "Narrative" }), text,
        h("p", { class: "try" }, h("button", { class: "linklike", type: "button", text: "cut it to one word", onclick: function () { text.value = "Call"; } }))),
      [{ label: "Send the correction", run: function (box) {
        api("PATCH", "/" + SLUG + "/time_entries/" + t.id, { narrative: text.value }).then(function (r) {
          box.replaceChildren(notice(r, function () { return h("div", null, h("p", { class: "n-head", text: "Narrative Amended" }), h("p", { class: "n-body", text: "The entry is unbilled, so its narrative may still be corrected." })); }));
          toast(r.ok ? "The correction was accepted, and rolled back." : (r.data.code || "refused") + ": the entry stays as it is.", !r.ok);
        });
      } }]);
  }
  function strike(m, t) {
    modal("Strike out this entry?", "The entry of " + dur(t.minutes) + " on " + nice(t.worked_on) + ", “" + t.narrative + "”. A plain DELETE on the row.", null,
      [{ label: "Strike it out", run: function (box) {
        api("DELETE", "/" + SLUG + "/time_entries/" + t.id).then(function (r) {
          box.replaceChildren(notice(r, function () { return h("div", null, h("p", { class: "n-head", text: "Entry Struck Out" }), h("p", { class: "n-body", text: "The entry is unbilled, so it may still be removed." })); }));
          toast(r.ok ? "Struck out, and rolled back." : (r.data.code || "refused") + ": the entry stays.", !r.ok);
        });
      } }]);
  }
  function other(m) {   // any other party the reader can see, to send in a request
    var x = state.matters.filter(function (o) { return o.party_id !== m.party_id; })[0];
    return x ? x.party_id : m.party_id;
  }
  function door(m, which) {
    var call = which === "state" ? api("PATCH", "/" + SLUG + "/matters/" + m.id, { state: "closed" })
      : which === "client" ? api("PATCH", "/" + SLUG + "/matters/" + m.id, { party_id: other(m) })
      : which === "opposing" ? api("POST", "/" + SLUG + "/matter_parties", { matter_id: m.id, party_id: other(m), side: "opposing" })
      : api("POST", "/" + SLUG + "/actions/matter_close", { matter_id: m.id });
    return call.then(function (r) {
      put($("side-answer"), notice(r, function (d) {
        return h("div", null, h("p", { class: "n-head", text: "Accepted" }),
          h("p", { class: "n-body", text: which === "close" ? "Matter " + m.reference + " would be closed on " + nice(d.result) + ". The conflict check counts its months from that day."
            : "The matter is still proposed, so what the conflict check will rely on may still change." }));
      }));
    });
  }
  function billedEntry(m) { return entriesOf(m).filter(function (t) { return t.billed_on; })[0]; }
  function post(inv, box) {
    var mine = unbilled(state.entries.filter(function (t) { var m = byId(t.matter_id); return m && m.party_id === inv.party_id; }));
    return api("POST", "/accounting/actions/journal_entry_post", { journal_entry_id: inv.id }).then(function (r) {
      put(box, notice(r, function (d) {
        return h("div", null, h("p", { class: "n-head", text: "Fee Note Posted" }),
          h("p", { class: "n-body", text: "Posted as " + d.result + "." }),
          h("p", { class: "n-hint", text: "In the same transaction this firm's hook, lawfirm.invoice_bill_time, stamped the client's unbilled time up to the invoice date as billed: " +
            plural(mine.length, "entry", "entries") + ", " + dur(minutes(mine)) + ", on this docket. From then on nobody amends them or strikes them out." }));
      }));
    });
  }

  // ---- the rail: the firm in brief, fee notes, the table of refusals, what was added
  var CASES = [
    ["conflict_opposing_party", "The client is on the other side of an open matter", function () { return byRef(["AP/0441", "AP/0445"]); }, function (m) { return openMatter(m, ""); }],
    ["conflict_recently_opposed", "… or was, on a matter closed within the look-back", function () { return byRef(["AP/0442"]); }, function (m) { return openMatter(m, ""); }],
    ["conflict_current_client", "The matter is against a current client", function () { return byRef(["AP/0444"]); }, function (m) { return openMatter(m, ""); }],
    ["waiver_partner_only", "A waiver from a reader who is no partner", function () { return byRef(["AP/0441", "AP/0445", "AP/0442", "AP/0444"]); },
      function (m) { $("f-waiver").value = "Both clients have consented in writing, and the two matters share no confidential information."; return openMatter(m, $("f-waiver").value); }],
    ["matter_not_proposed", "Opening a matter twice", function () { return pick("open"); }, function (m) { return openMatter(m, ""); }],
    ["matter_not_open", "Time on a matter not yet open", function () { return pick("proposed"); }, function (m) { return logTime(m, $("time-form")); }],
    ["entry_in_future", "Time dated tomorrow", function () { return pick("open"); }, function (m) { $("f-day").value = addDays(1); return logTime(m, $("time-form")); }],
    ["minutes_invalid", "Time of no minutes", function () { return pick("open"); }, function (m) { $("f-min").value = "0"; return logTime(m, $("time-form")); }],
    ["narrative_too_short", "A one-word narrative", function () { return pick("open"); }, function (m) { $("f-nar").value = "Call"; return logTime(m, $("time-form")); }],
    ["daily_maximum_exceeded", "An eleven-hour day", function () { return pick("open"); }, function (m) { $("f-min").value = "660"; return logTime(m, $("time-form")); }],
    ["time_entry_billed", "Amending time that went out on an invoice", function () { return state.matters.filter(function (m) { return m.state === "open" && billedEntry(m); })[0]; },
      function (m) { var t = billedEntry(m); return api("PATCH", "/" + SLUG + "/time_entries/" + t.id, { narrative: t.narrative + ", with a later addition" }).then(function (r) {
        put($("ledger-answer"), notice(r, function () { return h("div", null, h("p", { class: "n-head", text: "Narrative Amended" })); })); }); }],
    ["action_only", "Writing a matter's state directly", function () { return pick("open"); }, function (m) { return door(m, "state"); }],
    ["client_fixed", "Changing the client of an open matter", function () { return pick("open"); }, function (m) { return door(m, "client"); }],
    ["opposing_party_fixed", "Adding an opposing party after the check", function () { return pick("open"); }, function (m) { return door(m, "opposing"); }]
  ];
  function pick(st) {
    var cur = byId(state.sel);
    return cur && cur.state === st ? cur : state.matters.filter(function (m) { return m.state === st; })[0];
  }
  function tryCase(c) {
    var m = c[2]();
    if (!m) { toast("No matter on this reader's docket fits that case. Read as someone else.", true); return Promise.resolve(); }
    go(m.id);
    return c[3](m);
  }
  function drawRail() {
    var ms = state.matters, by = function (s) { return ms.filter(function (m) { return m.state === s; }).length; };
    var open = unbilled(state.entries), oldest = open.map(function (t) { return t.worked_on; }).sort()[0], s = state.setting;
    var drafts = (state.invoices || []).filter(function (i) { return i.state === "draft"; }), posted = (state.invoices || []).filter(function (i) { return i.state === "posted"; });
    var a = state.about || {}, adds = a.adds || {};
    var notes;
    if (!state.invoices && !state.invoicesProblem) {
      notes = [h("p", { class: "f-lede" }, "Fee notes are SORlean's customer invoices, in the accounting domain. GET /me lists no grant on it for this reader, so the page did not ask. ",
        h("button", { class: "linklike", type: "button", id: "ask-notes", text: "Ask all the same", onclick: function () {
          invoices().then(function (r) { state.invoices = r.ok ? rows(r) : null; state.invoicesProblem = r.ok ? null : r; drawRail(); });
        } }), ".")];
    } else if (state.invoicesProblem) {
      notes = [h("p", { class: "f-lede", text: "Fee notes are SORlean's customer invoices, in the accounting domain. This reader asked for them:" }), notice(state.invoicesProblem, null)];
    } else {
      notes = [h("p", { class: "f-lede", text: "SORlean's customer invoices. Posting one bills that client's unbilled time: the hook runs in the posting transaction. " +
        plural(posted.length, "fee note", "fee notes") + " posted so far." }),
        drafts.length ? h("ol", { class: "notes" }, drafts.map(function (i) {
          var box = h("div", { class: "answer" });
          return h("li", null,
            h("span", { class: "fn-client", text: state.names[i.party_id] || "Client" }),
            h("span", { class: "fn-amount", text: money(i.net_total) }),
            h("span", { class: "fn-meta" }, "Draft of " + nice(i.invoiced_on, true) + " · ",
              h("button", { class: "linklike post", type: "button", text: "post it", "aria-label": "Post the fee note of " + (state.names[i.party_id] || "the client"), onclick: function () { post(i, box); } })),
            box);
        })) : h("p", { class: "empty", text: "No fee note in draft." })];
    }
    fill($("rail"),
      h("h2", { class: "rule-head", text: "In Brief" }),
      h("p", { class: "brief" }, h("b", { class: "fig", text: String(ms.length) }), " " + (ms.length === 1 ? "matter" : "matters") + " on this docket: " + by("proposed") + " awaiting the conflict check, " + by("open") + " open, " + by("closed") + " closed."),
      h("p", { class: "brief" }, h("b", { class: "fig", text: dur(minutes(open)) }), " of time unbilled, in " + plural(open.length, "entry", "entries") + (oldest ? ", the oldest of " + nice(oldest) + "." : ".")),
      s ? h("p", { class: "brief" }, h("span", { class: "sc", text: "The firm's thresholds. " }), "A conflict looks back " + s.conflict_months + " months after a matter closes. One fee earner records at most " +
        Number(s.daily_max_hours) + " hours for a day. A narrative runs to " + s.narrative_min_chars + " characters at least. They are one row in lawfirm.setting.") : null,

      h("h2", { class: "rule-head", text: "Fee Notes" }), notes,

      h("h2", { class: "rule-head", text: "Table of Refusals" }),
      h("p", { class: "f-lede", text: "Every refusal the firm's SQL can give, with a case that draws it. Each link sends the request as the present reader and sets down the answer beside the matter." }),
      h("ol", { class: "cases" }, CASES.map(function (c) {
        return h("li", null, h("button", { class: "linklike case", type: "button", "data-case": c[0], onclick: function () { tryCase(c); } }, h("code", { text: c[0] })), h("span", { text: c[1] }));
      })),

      h("h2", { class: "rule-head", text: "Added to SORlean" }),
      h("ul", { class: "rules" }, (a.rules || []).map(function (t) { return h("li", { text: t }); })),
      adds.tables ? h("p", { class: "adds", text: adds.tables + " tables, " + adds.actions + " actions, " + adds.hooks + " hook, " + adds.roles + " roles, " + adds.assertions + " test assertions. Nothing of SORlean was altered." }) : null);
  }

  // ---- readers, routing
  function drawSeats() {
    $("seats").replaceChildren.apply($("seats"), state.seats.map(function (s) {
      var c = state.counts[s.login];
      return h("button", { class: "seat", type: "button", role: "radio", "aria-checked": String(s === state.seat), onclick: function () { if (s !== state.seat) signIn(s); } },
        h("b", { text: s.name }),
        h("span", { class: "s-role", text: roleOf(s) }),
        h("span", { class: "s-count", text: c == null ? "" : plural(c, "matter", "matters") }));
    }));
  }
  function drawNote() {
    var s = state.seat, ps = (state.me && state.me.permissions) || [];
    var g = ps.filter(function (p) { return p.domain === SLUG; })[0] || ps.filter(function (p) { return p.domain === "*"; })[0];
    $("seat-note").replaceChildren(
      "You are reading as ", h("b", { text: s.name }), ", " + roleOf(s) + ". " + s.description + " ",
      g ? h("span", null, "The database's grant to this reader on the domain ", h("code", { text: SLUG }), ": ", h("b", { text: g.level }), " on ", h("b", { text: g.scope === "own" ? "their own rows" : g.scope + " rows" }), ". ")
        : "The database gives this reader no grant on the domain. ",
      "The same requests, answered differently: " + plural(state.matters.length, "matter", "matters") + " and " + plural(state.entries.length, "time entry", "time entries") + " came back.");
  }
  function drawAll() { drawSeats(); drawNote(); drawDocket(); drawMatter(); drawRail(); }
  function go(id) {   // show a matter without a round trip through the address bar, so the answer set beside it stays
    state.sel = id; state.ledgerAll = false;
    if (location.hash !== "#/matter/" + id) history.pushState(null, "", "#/matter/" + id);
    document.body.setAttribute("data-view", "matter");
    drawDocket(); drawMatter();
  }
  function route() {
    var p = location.hash.replace(/^#\/?/, "").split("/");
    if (p[0] && p[0] !== "matter") return;   // an anchor on the page (the wire): nothing to redraw
    var m = p[0] === "matter" ? byId(p[1]) : null;
    document.body.setAttribute("data-view", m ? "matter" : "docket");
    // on a wide page the lead is never empty: the matter that has waited longest for its check, or the first
    var lead = m || state.matters.filter(function (x) { return x.state === "proposed"; }).sort(function (a, b) { return a.created_at < b.created_at ? -1 : 1; })[0] || state.matters[0];
    state.sel = lead ? lead.id : null; state.ledgerAll = false;
    drawDocket(); drawMatter();
    if (m && window.matchMedia("(max-width: 760px)").matches) $("matter").scrollIntoView();
  }
  function signIn(seat) {
    state.seat = seat;
    drawSeats();
    $("page").setAttribute("aria-busy", "true");
    return load().then(function () {
      $("page").removeAttribute("aria-busy");
      state.counts[seat.login] = state.matters.length;
      drawSeats(); drawNote(); drawRail(); route();
    });
  }
  function countSeats() {   // one figure per reader: the same request, answered differently by the database
    state.seats.forEach(function (s) {
      api("GET", "/" + SLUG + "/matters?limit=200&fields=id", undefined, { seat: s, quiet: true }).then(function (r) {
        state.counts[s.login] = rows(r).length;
        drawSeats();
      });
    });
  }
  function start() {
    $("today").textContent = new Date().toLocaleDateString("en-GB", { weekday: "long", day: "numeric", month: "long", year: "numeric", timeZone: "UTC" });
    window.addEventListener("hashchange", route);
    fetch("/heads/index.json").then(function (r) { return r.json(); }).then(function (all) {
      state.about = all.filter(function (e) { return e.slug === SLUG; })[0] || null;
      if (state.about && state.about.source) { $("source").href = state.about.source; $("source-2").href = state.about.source; }
      if (state.seat) drawRail();
    }).catch(function () { /* the rail keeps what it has */ });
    fetch("/demo/users?showcase=" + SLUG).then(function (r) { if (!r.ok) throw new Error("no seats"); return r.json(); }).then(function (seats) {
      if (!seats.length) throw new Error("no seats");
      state.seats = seats;
      countSeats();
      return signIn(seats[0]);
    }).catch(function () {
      $("docket").replaceChildren(h("h2", { class: "rule-head", text: "The Docket" }), h("p", { class: "empty", text: "No demo seats here. This front end signs in with the seats of a SORlean showcase; on your own installation it would take your key." }));
    });
  }
  start();
})();
