// Atelier Nord Architects: a fee register on SORlean's API. This file sets the pages and sends requests. It holds no
// rule: what a reader sees, what a stage has cost, whether it is late or over its tolerance, what an action answers
// and why it is refused all come from the database.
(function () {
  "use strict";
  var SLUG = "studio";
  var $ = function (id) { return document.getElementById(id); };
  var state = { seats: [], seat: null, me: null, people: {}, counts: {}, commissions: [], stages: {}, setting: null, orders: [],
                filter: "all", selected: null, calls: 0, token: 0 };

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
  function iso(d) { return d.getFullYear() + "-" + String(d.getMonth() + 1).padStart(2, "0") + "-" + String(d.getDate()).padStart(2, "0"); }
  function today() { return iso(new Date()); }
  function addDays(n) { var d = new Date(); d.setDate(d.getDate() + n); return iso(d); }
  function days(date) { return Math.round((new Date(date + "T00:00:00") - new Date(today() + "T00:00:00")) / 86400000); }
  function nice(date, long) {
    return date ? new Date(date + "T00:00:00").toLocaleDateString("en-GB", { day: "numeric", month: long ? "long" : "short", year: "numeric" }) : "";
  }
  function money(n, cents) {
    return new Intl.NumberFormat("en-GB", { style: "currency", currency: "EUR", minimumFractionDigits: cents ? 2 : 0, maximumFractionDigits: cents ? 2 : 0 }).format(Number(n));
  }
  function num(n, d) { return Number(n).toLocaleString("en-GB", { minimumFractionDigits: d || 0, maximumFractionDigits: d == null ? 2 : d }); }
  function two(n) { return String(n).padStart(2, "0"); }
  function cap(s) { return s.charAt(0).toUpperCase() + s.slice(1); }
  function first(name) { return String(name || "").split(" ")[0]; }
  function toast(text, refused) {
    var t = h("div", { class: "toast" + (refused ? " refused" : ""), text: text });
    $("toasts").appendChild(t);
    setTimeout(function () { t.remove(); }, 3600);
  }
  function roleOf(seat) {
    return seat.kind === "agent" ? "AI agent, read-only" : seat.roles.indexOf("studio_manager") >= 0 ? "Studio director" : "Architect";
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
        if (!opts.quiet) logCall(method, path, body, out, Math.round(performance.now() - t0), rehearse, seat);
        return out;
      });
    });
  }
  function logCall(method, path, body, out, ms, rehearse, seat) {
    state.calls += 1;
    var refused = !out.ok, d = out.data || {};
    var curl = "curl -X " + method + " '" + location.origin + path + "' \\\n  -H \"Authorization: Bearer $KEY\"" +
      (rehearse ? " \\\n  -H \"Prefer: dry-run\"" : "") +
      (body !== undefined ? " \\\n  -H \"Content-Type: application/json\" \\\n  -d '" + JSON.stringify(body).replace(/'/g, "'\\''") + "'" : "");
    var shown = out.data && Array.isArray(out.data.data) && out.data.data.length > 3
      ? { data: out.data.data.slice(0, 3), "…": (out.data.data.length - 3) + " more rows" } : out.data;
    var why = refused ? (d.code || "error") + (d.detail ? ": " + d.detail : "")
      : rehearse ? (out.rehearsed ? "Ran in the database, answered, then rolled back." : "Committed.") : null;
    var item = h("li", null, h("details", { class: "call", open: rehearse },
      h("summary", null,
        h("span", { class: "no", text: two(state.calls) }),
        h("span", { class: "verb", text: method }),
        h("span", { class: "path", text: path }),
        h("span", { class: "status" + (refused ? " refused" : ""), text: out.status + " · " + ms + " ms" }),
        why ? h("span", { class: "why" + (refused ? " refused" : ""), text: why }) : null),
      h("div", { class: "call-body" },
        h("div", null,
          h("h4", null, "Request, as " + seat.login, h("button", { class: "copy", type: "button", text: "Copy as curl", onclick: function () { copy(curl); } })),
          h("pre", { text: curl })),
        h("div", null,
          h("h4", { text: refused ? "Refusal (application/problem+json)" : "Answer" }),
          h("pre", { text: JSON.stringify(shown, null, 2) })))));
    $("calls").insertBefore(item, $("calls").firstChild);
    $("wire-empty").hidden = true;
    $("foot-n").textContent = String(state.calls);
    $("foot-last").textContent = method + " " + path.split("?")[0] + " · " + out.status + (refused && d.code ? " " + d.code : "");
    $("foot-last").className = "foot-last" + (refused ? " refused" : "");
  }
  function copy(text) {
    var done = function () { toast("Copied as curl. Set $KEY to an API key of your own."); };
    if (navigator.clipboard && navigator.clipboard.writeText) navigator.clipboard.writeText(text).then(done, function () { toast("The browser kept the clipboard closed; select the text instead.", true); });
    else toast("The browser kept the clipboard closed; select the text instead.", true);
  }

  // ---- data: four reads, as the reader
  function load() {
    var token = ++state.token;
    $("schedule-body").replaceChildren(h("p", { class: "empty", text: "Reading the register…" }));
    return Promise.all([
      api("GET", "/" + SLUG + "/commissions?limit=200&order=code&expand=party_id&fields=id,code,title,location,agreed_fee,started_on,due_on,owner_id,party_id"),
      api("GET", "/" + SLUG + "/stage_statuses?limit=500"),
      api("GET", "/" + SLUG + "/settings?limit=1"),
      api("GET", "/sales/sales_orders?limit=100&order=id&fields=id,name,state,origin,party_id,owner_id,net_total&expand=party_id")
    ]).then(function (r) {
      if (token !== state.token) return false;
      state.commissions = r[0].ok ? r[0].data.data : [];
      state.stages = {};
      (r[1].ok ? r[1].data.data : []).forEach(function (s) { (state.stages[s.commission_id] = state.stages[s.commission_id] || []).push(s); });
      Object.keys(state.stages).forEach(function (k) { state.stages[k].sort(function (a, b) { return a.sequence - b.sequence; }); });
      state.setting = r[2].ok && r[2].data.data.length ? r[2].data.data[0] : null;
      state.orders = r[3].ok ? r[3].data.data.filter(function (o) { return (o.state === "draft" || o.state === "sent") && o.origin; }) : [];
      return true;
    });
  }
  function stagesOf(c) { return state.stages[c.id] || []; }
  function current(c) { return stagesOf(c).filter(function (s) { return s.state === "open"; })[0] || null; }   // the earliest open stage, for display
  function commissionOf(id) { return state.commissions.filter(function (c) { return c.id === id; })[0] || null; }
  function clientOf(c) { return c.party ? c.party.name : "Client"; }
  function leadOf(c) { return state.people[c.owner_id] || "A colleague"; }
  function stageByRef(ref) {
    var found = null;
    Object.keys(state.stages).forEach(function (k) { state.stages[k].forEach(function (s) { if (s.ref === ref) found = s; }); });
    return found;
  }

  // ---- 01 the reader
  function drawSeats() {
    $("seats").replaceChildren.apply($("seats"), state.seats.map(function (s) {
      var n = state.counts[s.login];
      return h("button", { class: "seat", type: "button", role: "radio", "aria-checked": String(s === state.seat), onclick: function () { signIn(s); } },
        h("span", { class: "role", text: roleOf(s) }),
        h("span", { class: "name", text: s.name }),
        h("span", { class: "does", text: s.description }),
        h("span", { class: "sees", text: n == null ? "…" : n + (n === 1 ? " commission" : " commissions") }));
    }));
    $("foot-seats").replaceChildren.apply($("foot-seats"), state.seats.map(function (s) {
      return h("button", { type: "button", "aria-pressed": String(s === state.seat), "aria-label": "Read as " + s.name, title: s.name + ", " + roleOf(s), text: s.name.charAt(0), onclick: function () { signIn(s); } });
    }));
  }
  function drawWho() {
    var s = state.seat, p = (state.me && state.me.permissions || []).filter(function (x) { return x.domain === SLUG || x.domain === "*"; })[0];
    $("seat-may").replaceChildren(
      "Reading as " + s.name + ". " + s.description,
      h("span", { class: "mono", text: "GET /me → " + s.login + " · " + (p ? "studio: " + p.level + ", scope " + p.scope : "no grant on studio") + " · roles " + s.roles.join(", ") }));
    $("foot-who").replaceChildren("Reading as ", h("b", { text: s.name }), " · " + roleOf(s).toLowerCase());
  }

  // ---- 02 the schedule
  function boxes(c) {
    return h("span", { class: "boxes", role: "img", "aria-label": stagesOf(c).map(function (s) { return s.kind + " " + s.state; }).join(", ") },
      stagesOf(c).map(function (s) {
        return h("span", { class: "box " + (s.state === "open" && s.is_over_tolerance ? "over" : s.state === "pending" ? "" : s.state), title: cap(s.kind) + ": " + s.state, text: String(s.sequence) });
      }));
  }
  function dueText(s) {
    var d = days(s.due_on);
    return s.is_late ? { text: -d + (d === -1 ? " day late" : " days late"), late: true }
      : d === 0 ? { text: "due today" } : d <= 45 ? { text: "due in " + d + (d === 1 ? " day" : " days") } : { text: "due " + nice(s.due_on) };
  }
  var FILTERS = [
    ["all", "All", function () { return true; }],
    ["late", "A stage late", function (c) { return stagesOf(c).some(function (s) { return s.is_late; }); }],
    ["over", "Over the tolerance", function (c) { return stagesOf(c).some(function (s) { return s.state === "open" && s.is_over_tolerance; }); }],
    ["soon", "Due within 30 days", function (c) { return stagesOf(c).some(function (s) { return s.state === "open" && !s.is_late && days(s.due_on) <= 30; }); }],
    ["done", "Handed over", function (c) { return stagesOf(c).length > 0 && stagesOf(c).every(function (s) { return s.state === "closed"; }); }]
  ];
  function drawSchedule() {
    var all = state.commissions, f = FILTERS.filter(function (x) { return x[0] === state.filter; })[0] || FILTERS[0];
    var rows = all.filter(f[2]);
    var fee = all.reduce(function (t, c) { return t + Number(c.agreed_fee); }, 0);
    $("schedule-note").textContent = all.length
      ? all.length + (all.length === 1 ? " commission" : " commissions") + " answered to " + first(state.seat.name) + ", for " + money(fee) + " of agreed fees. Choose a line to open its sheet."
      : "The database returned no commission to this reader.";
    $("filters").replaceChildren.apply($("filters"), FILTERS.map(function (x) {
      return h("button", { type: "button", "aria-pressed": String(state.filter === x[0]), onclick: function () { state.filter = x[0]; drawSchedule(); } },
        x[1], h("span", { class: "n", text: String(all.filter(x[2]).length) }));
    }));
    if (!rows.length) {
      $("schedule-body").replaceChildren(h("p", { class: "empty", text: all.length ? "No commission under this heading." : "Nothing to show: this reader holds no grant that reaches a commission." }));
      return;
    }
    $("schedule-body").replaceChildren(h("table", { class: "sched" },
      h("thead", null, h("tr", null,
        h("th", { scope: "col", text: "Job" }), h("th", { scope: "col", text: "Commission" }), h("th", { scope: "col", class: "col-lead", text: "Lead" }),
        h("th", { scope: "col", class: "num", text: "Agreed fee" }), h("th", { scope: "col", class: "c-boxes", text: "Stages" }), h("th", { scope: "col", text: "Now" }),
        h("th", { scope: "col", class: "num", text: "Budget used" }))),
      h("tbody", null, rows.map(function (c) {
        var s = current(c), due = s ? dueText(s) : null;
        return h("tr", { class: "row", "aria-current": String(c.id === state.selected), onclick: function () { select(c.id, true); } },
          h("td", { class: "code c-code", text: c.code }),
          h("td", { class: "c-title" },
            h("span", { class: "title" }, h("button", { type: "button", text: c.title, onclick: function (e) { e.stopPropagation(); select(c.id, true); } })),
            h("span", { class: "client", text: clientOf(c) + (c.location ? " · " + c.location : "") })),
          h("td", { class: "col-lead", text: first(leadOf(c)) }),
          h("td", { class: "num c-fee", text: money(c.agreed_fee) }),
          h("td", { class: "c-boxes" }, boxes(c)),
          h("td", { class: "now c-now" }, s ? [h("b", { text: s.kind }), h("span", { class: due.late ? "late" : "", text: due.text })] : [h("b", { text: "Handed over" }), "all six closed"]),
          h("td", { class: "num c-used" + (s && s.is_over_tolerance ? " late" : ""), text: s ? num(s.used_pct, 1) + "%" : "" }));
      }))));
  }

  // ---- 03 the sheet
  function select(id, scroll, forms) {
    state.selected = id;
    drawSchedule();
    drawSheet(forms || {});
    if (scroll) $("sheet").scrollIntoView({ block: "start", behavior: "smooth" });
  }
  function gauge(s) {
    var tol = state.setting ? Number(state.setting.tolerance_pct) : 0, scale = 140;
    return h("div", { class: "gauge" + (s.is_over_tolerance ? " over" : ""), role: "img", "aria-label": num(s.used_pct, 1) + "% of the budget used" },
      h("i", { style: "width:" + Math.min(Number(s.used_pct), scale) / scale * 100 + "%" }),
      h("u", { style: "left:" + 100 / scale * 100 + "%" }),
      h("u", { style: "left:" + (100 + tol) / scale * 100 + "%" }),
      h("span", { text: num(s.used_pct, 1) + "%" }));
  }
  function stageLabel(s) { return two(s.sequence) + "  " + cap(s.kind) + "  (" + s.state + ")"; }
  function answer(r, okView) {
    if (r.ok) {
      return h("div", { class: "answer ok" },
        h("div", { class: "stamp" }, "Accepted", h("span", { class: "mono", text: String(r.status) })),
        okView(r.data),
        h("p", { class: "fine", text: r.rehearsed ? "Rehearsed: the database ran it, answered, and rolled it back. Nothing was kept." : "Saved." }));
    }
    var d = r.data || {};
    return h("div", { class: "answer refused", role: "alert" },
      h("div", { class: "stamp" }, r.status === 403 ? "Not allowed" : r.status === 404 ? "Not found for this reader" : "Refused",
        h("span", { class: "mono", text: r.status + " " + (d.code || "") + (d.field ? " · field " + d.field : "") })),
      h("p", { class: "say", text: d.detail || "" }),
      d.hint ? h("p", { class: "hint", text: d.hint }) : null);
  }
  function facts(pairs) {
    return h("dl", null, pairs.map(function (p) { return h("div", null, h("dt", { text: p[0] }), h("dd", { text: p[1] })); }));
  }
  function field(id, label, control, wide) {
    var err = h("div", { class: "err", id: id + "-err" });
    control.id = id;
    control.setAttribute("aria-describedby", id + "-err");
    var box = h("div", { class: "field" + (wide ? " wide" : "") }, h("label", { for: id, text: label }), control, err);
    box.mark = function (text) { box.classList.toggle("invalid", !!text); err.textContent = text || ""; };
    return box;
  }
  function stageSelect(c, chosen) {
    return h("select", null, stagesOf(c).map(function (s) { return h("option", { value: String(s.id), selected: s.id === chosen, text: stageLabel(s) }); }));
  }
  function findStage(test) {   // a stage among those this reader was given, to set an example on the forms
    var hit = null;
    state.commissions.forEach(function (c) { stagesOf(c).forEach(function (s, i, all) { if (!hit && test(s, all[i - 1])) hit = s; }); });
    return hit;
  }

  function logForm(c, chosen) {
    var open = current(c), pending = stagesOf(c).filter(function (s) { return s.state === "pending"; })[0], closed = stagesOf(c).filter(function (s) { return s.state === "closed"; }).pop();
    var stage = stageSelect(c, chosen || (open && open.id)), date = h("input", { type: "date", value: today() });
    var hours = h("input", { type: "number", inputmode: "decimal", min: "0", step: "0.25", value: "3.5" }), note = h("input", { type: "text", placeholder: "What was done", value: "Drawings" });
    var fStage = field("log-stage", "Stage", stage), fDate = field("log-date", "Day worked", date), fHours = field("log-hours", "Hours", hours), fNote = field("log-note", "Note", note);
    var box = h("div", { "aria-live": "polite" }), send = h("button", { class: "btn", type: "submit", text: "Enter the hours" });
    function pick(s) { if (s) stage.value = String(s.id); else toast("This commission has no such stage.", true); }
    var form = h("form", { class: "form", novalidate: true },
      h("span", { class: "form-no", text: "Form A" }), h("h3", { text: "Time sheet" }),
      h("p", { class: "how" }, "Hours worked on an open stage, under the name of whoever sends them. ", h("span", { class: "mono", text: "POST /studio/actions/stage_log_hours" })),
      h("div", { class: "fields" }, fStage, fDate, fHours, fNote),
      h("div", { class: "tries" }, h("span", { text: "Ways to be refused" }),
        h("button", { type: "button", text: "Date it tomorrow", onclick: function () { date.value = addDays(1); } }),
        h("button", { type: "button", text: "Date it three weeks back", onclick: function () { date.value = addDays(-21); } }),
        h("button", { type: "button", text: "Enter 25 hours", onclick: function () { hours.value = "25"; } }),
        h("button", { type: "button", text: "A stage not yet open", onclick: function () { pick(pending); } }),
        h("button", { type: "button", text: "A closed stage", onclick: function () { pick(closed); } }),
        h("button", { type: "button", text: "Start again", onclick: function () { date.value = today(); hours.value = "3.5"; pick(open || stagesOf(c)[0]); } })),
      h("div", { class: "send" }, send, h("small", { text: "Rehearsed: answered for real, then rolled back." })),
      box);
    form.addEventListener("submit", function (e) {
      e.preventDefault();
      [fStage, fDate, fHours, fNote].forEach(function (f) { f.mark(""); });
      send.disabled = true;
      box.classList.add("stale");
      api("POST", "/" + SLUG + "/actions/stage_log_hours", { stage_id: Number(stage.value), worked_on: date.value, hours: Number(hours.value || 0), note: note.value || null }).then(function (r) {
        send.disabled = false; box.classList.remove("stale");
        box.replaceChildren(answer(r, function (d) {
          var a = d.result;
          return h("div", null, h("p", { class: "say", text: a.ref + " now stands at " + num(a.logged_hours) + " hours." }),
            facts([["Cost", money(a.cost, true)], ["Budget", money(a.budget, true)], ["Used", num(a.used_pct, 1) + "%"]]));
        }));
        if (!r.ok && r.data && r.data.field === "worked_on") fDate.mark(r.data.detail);
        if (!r.ok && r.data && r.data.field === "hours") fHours.mark(r.data.detail);
      });
    });
    return form;
  }

  function closeForm(c, chosen) {
    var open = current(c), pending = stagesOf(c).filter(function (s) { return s.state === "pending"; })[0], closed = stagesOf(c).filter(function (s) { return s.state === "closed"; }).pop();
    var stage = stageSelect(c, chosen || (open && open.id)), reason = h("textarea", { placeholder: "Left empty unless the stage ran over its budget" });
    var fStage = field("close-stage", "Stage", stage, true), fReason = field("close-reason", "Reason, when over budget", reason, true);
    var box = h("div", { "aria-live": "polite" }), send = h("button", { class: "btn", type: "submit", text: "Close the stage" });
    function pick(s) { if (s) stage.value = String(s.id); else toast("This commission has no such stage.", true); }
    function jump(test, none) {
      var s = findStage(test);
      if (!s) { toast(none, true); return; }
      select(s.commission_id, false, { close: s.id });
      $("close-stage").focus();
    }
    var form = h("form", { class: "form", novalidate: true },
      h("span", { class: "form-no", text: "Form B" }), h("h3", { text: "Stage closure" }),
      h("p", { class: "how" }, "Closes an open stage and opens the next. Over the tolerance, it is the director's to close, with a reason. ", h("span", { class: "mono", text: "POST /studio/actions/stage_close" })),
      h("div", { class: "fields" }, fStage, fReason),
      h("div", { class: "tries" }, h("span", { text: "Ways to be refused" }),
        h("button", { type: "button", text: "Find a stage over its tolerance", onclick: function () { jump(function (s) { return s.state === "open" && s.is_over_tolerance; }, "No open stage over the tolerance among this reader's commissions."); } }),
        h("button", { type: "button", text: "Find a stage opened before its turn", onclick: function () { jump(function (s, before) { return s.state === "open" && before && before.state === "open"; }, "No stage opened early among this reader's commissions."); } }),
        h("button", { type: "button", text: "A stage not yet open", onclick: function () { pick(pending); } }),
        h("button", { type: "button", text: "A closed stage", onclick: function () { pick(closed); } }),
        h("button", { type: "button", text: "Give a reason", onclick: function () { reason.value = "The client changed the brief after the options were drawn."; } })),
      h("div", { class: "send" }, send,
        h("button", { class: "btn line", type: "button", text: "Or write the state directly", onclick: function () {
          api("PATCH", "/" + SLUG + "/stages/" + stage.value, { state: "closed" }).then(function (r) {
            box.replaceChildren(answer(r, function () { return h("p", { class: "say", text: "The database accepted the write." }); }));
          });
        } })),
      box);
    form.addEventListener("submit", function (e) {
      e.preventDefault();
      fReason.mark("");
      send.disabled = true;
      box.classList.add("stale");
      api("POST", "/" + SLUG + "/actions/stage_close", { stage_id: Number(stage.value), reason: reason.value.trim() ? reason.value : null }).then(function (r) {
        send.disabled = false; box.classList.remove("stale");
        box.replaceChildren(answer(r, function (d) {
          var a = d.result;
          return h("div", null, h("p", { class: "say", text: a.ref + " would be closed" + (a.opened ? ", and " + a.opened + " opened." : ": the commission is handed over.") }),
            facts([["Cost", money(a.cost, true)], ["Budget", money(a.budget, true)], ["Against budget", (a.over_pct > 0 ? "+" : "") + num(a.over_pct, 1) + "%"]]));
        }));
        if (!r.ok && r.data && r.data.field === "reason") fReason.mark(r.data.detail);
      });
    });
    return form;
  }

  function drawSheet(forms) {
    var c = commissionOf(state.selected), body = $("sheet-body");
    if (!c) {
      body.replaceChildren(h("p", { class: "empty", text: state.commissions.length ? "Choose a commission in the schedule." : "No sheet: the database gave this reader no commission." }));
      return;
    }
    var all = stagesOf(c), set = state.setting, index = state.commissions.indexOf(c) + 1;
    var cost = all.reduce(function (t, s) { return t + Number(s.cost); }, 0), hours = all.reduce(function (t, s) { return t + Number(s.logged_hours); }, 0);
    var book = h("div", null, h("p", { class: "quiet", text: "Reading the time book…" })), open = current(c);
    function row(s) {
      var due = s.state === "open" ? dueText(s) : null;
      var tr = h("tr", { class: "stage " + s.state },
        h("td", { class: "code c-no", text: two(s.sequence) }),
        h("td", { class: "c-kind" }, h("span", { class: "kind", text: s.kind })),
        h("td", { class: "num", "data-l": "Share", text: num(s.share_pct) + "%" }),
        h("td", { class: "num", "data-l": "Budget", text: money(s.budget) }),
        h("td", { class: "num", "data-l": "Hours", text: num(s.logged_hours) }),
        h("td", { class: "num" + (s.is_over_tolerance ? " late" : ""), "data-l": "Cost", text: money(s.cost) }),
        h("td", { class: "c-gauge" }, gauge(s)),
        h("td", { class: "st" },
          s.state === "closed" ? ["Closed", h("small", { text: nice(s.closed_on) + (s.closed_by && state.people[s.closed_by] ? " · " + first(state.people[s.closed_by]) : "") })]
            : s.state === "open" ? [h("span", { class: s.is_over_tolerance ? "late" : "", text: s.is_over_tolerance ? "Open, over" : "Open" }), h("small", { class: due.late ? "late" : "", text: due.text })]
              : ["Pending", h("small", { text: "due " + nice(s.due_on) })]),
        h("td", { class: "acts c-acts" },
          h("button", { class: "link", type: "button", text: "Hours", "aria-label": "Log hours on " + s.kind, onclick: function () { $("log-stage").value = String(s.id); $("log-hours").focus(); } }),
          h("button", { class: "link", type: "button", text: "Close", "aria-label": "Close " + s.kind, onclick: function () { $("close-stage").value = String(s.id); $("close-stage").focus(); } })));
      return s.close_reason ? [tr, h("tr", { class: "reason" }, h("td", { class: "c-no" }), h("td", { colspan: "8", text: "Closed over budget by the director: “" + s.close_reason + "”" }))] : [tr];
    }
    body.replaceChildren(
      h("div", { class: "sheet-top" },
        h("div", null, h("h3", { class: "sheet-title", text: c.title }), h("p", { class: "sheet-sub", text: clientOf(c) + (c.location ? " · " + c.location : "") })),
        h("div", { class: "block", role: "group", "aria-label": "Title block" },
          h("div", { class: "big" }, h("span", { text: "Job no." }), h("b", { text: c.code })),
          h("div", { class: "big" }, h("span", { text: "Sheet" }), h("b", { text: two(index) + " / " + two(state.commissions.length) })),
          h("div", { class: "wide" }, h("span", { text: "Client" }), h("b", { text: clientOf(c) })),
          h("div", null, h("span", { text: "Lead architect" }), h("b", { text: leadOf(c) })),
          h("div", null, h("span", { text: "Agreed fee" }), h("b", { text: money(c.agreed_fee) })),
          h("div", null, h("span", { text: "Appointed" }), h("b", { text: nice(c.started_on) })),
          h("div", null, h("span", { text: "Handover" }), h("b", { text: nice(c.due_on) })),
          h("div", null, h("span", { text: "Hours to date" }), h("b", { text: num(hours) + " h" })),
          h("div", null, h("span", { text: "Cost to date" }), h("b", { text: money(cost) })),
          h("div", null, h("span", { text: "Hourly rate" }), h("b", { text: set ? money(set.hourly_rate) : "not set" })),
          h("div", null, h("span", { text: "Tolerance · backdating" }), h("b", { text: set ? num(set.tolerance_pct) + "% · " + set.backdate_days + " days" : "not set" })))),
      h("table", { class: "stages" },
        h("thead", null, h("tr", null,
          h("th", { scope: "col", text: "No." }), h("th", { scope: "col", text: "Stage" }), h("th", { scope: "col", class: "num", text: "Share" }),
          h("th", { scope: "col", class: "num", text: "Budget" }), h("th", { scope: "col", class: "num", text: "Hours" }), h("th", { scope: "col", class: "num", text: "Cost" }),
          h("th", { scope: "col", text: "Budget used" }), h("th", { scope: "col", text: "State" }), h("th", { scope: "col" }))),
        h("tbody", null, all.map(row).reduce(function (a, b) { return a.concat(b); }, []))),
      h("div", { class: "forms" }, logForm(c, forms.log), closeForm(c, forms.close)),
      h("h4", { class: "book-h" }, "Time book", h("span", { text: open ? "the latest entries on " + open.ref + ", " + open.kind : "no stage is open" })),
      book);
    if (!open) { book.replaceChildren(h("p", { class: "quiet", text: "Every stage of this commission is closed: the book takes no more hours." })); return; }
    api("GET", "/" + SLUG + "/time_entries?stage_id=" + open.id + "&order=-worked_on&limit=6&fields=id,worked_on,hours,note,architect_id").then(function (r) {
      if (state.selected !== c.id) return;
      var rows = r.ok ? r.data.data : [];
      book.replaceChildren(rows.length ? h("table", { class: "book" },
        h("thead", null, h("tr", null, h("th", { scope: "col", text: "Day" }), h("th", { scope: "col", text: "Architect" }), h("th", { scope: "col", text: "Work" }), h("th", { scope: "col", class: "num", text: "Hours" }))),
        h("tbody", null, rows.map(function (t) {
          return h("tr", null, h("td", { class: "code", text: nice(t.worked_on) }), h("td", { text: state.people[t.architect_id] || "A colleague" }), h("td", { text: t.note || "" }), h("td", { class: "num", text: num(t.hours) }));
        }))) : h("p", { class: "quiet", text: "No hours on this stage yet." }));
    });
  }

  // ---- 04 fee orders
  function drawOrders() {
    var body = $("orders-body");
    if (!state.orders.length) {
      body.replaceChildren(h("p", { class: "empty", text: "No fee order for this reader: the database returns the quotations a person owns, or all of them to the director." }));
      return;
    }
    body.replaceChildren(h("table", { class: "orders" },
      h("thead", null, h("tr", null, h("th", { scope: "col", text: "Order" }), h("th", { scope: "col", text: "Client and stage billed" }), h("th", { scope: "col", text: "Stage is" }),
        h("th", { scope: "col", class: "num", text: "Before tax" }), h("th", { scope: "col" }))),
      h("tbody", null, state.orders.map(function (o) {
        var s = stageByRef(o.origin), reply = h("td", { colspan: "5" }), replyRow = h("tr", { class: "reply", hidden: true }, reply);
        var go = h("button", { class: "btn line", type: "button", text: "Confirm", "aria-label": "Confirm " + o.name });
        var tr = h("tr", { class: "order" },
          h("td", { class: "code", text: o.name }),
          h("td", { class: "c-what" }, h("span", { class: "title", text: o.party ? o.party.name : "Client" }), h("span", { class: "client" }, "origin ", h("span", { class: "mono", text: o.origin }), s ? " · " + s.kind + " stage, fee " + money(s.budget) : "")),
          h("td", { class: "st", "data-l": "Stage is", text: s ? s.state : "not in view" }),
          h("td", { class: "num", "data-l": "Before tax", text: money(o.net_total, true) }),
          h("td", { class: "acts c-act" }, go));
        go.addEventListener("click", function () {
          go.disabled = true;
          api("POST", "/sales/actions/order_confirm", { order_id: o.id }).then(function (r) {
            go.disabled = false;
            replyRow.hidden = false;
            tr.classList.add("has-reply");
            reply.replaceChildren(answer(r, function () { return h("p", { class: "say", text: o.name + " would be confirmed: every rule passed, the studio's included." }); }));
          });
        });
        return [tr, replyRow];
      }).reduce(function (a, b) { return a.concat(b); }, []))));
  }

  // ---- readers, first page
  function signIn(seat) {
    state.seat = seat; state.filter = "all";
    drawSeats();
    api("GET", "/me").then(function (r) {
      state.me = r.ok ? r.data : null;
      drawWho();
      return load();
    }).then(function (fresh) {
      if (!fresh) return;
      if (!commissionOf(state.selected)) {
        var pick = state.commissions.filter(function (c) { var s = current(c); return s && s.is_over_tolerance; })[0] || state.commissions.filter(current)[0] || state.commissions[0];
        state.selected = pick ? pick.id : null;
      }
      drawSchedule(); drawSheet({}); drawOrders();
    });
  }
  function meetSeats() {   // one number and one name per reader: the same request, answered differently by the database
    state.seats.forEach(function (s) {
      api("GET", "/me", undefined, { seat: s, quiet: true }).then(function (r) { if (r.ok) state.people[r.data.user.id] = s.name; });
      api("GET", "/" + SLUG + "/commissions?limit=200&fields=id", undefined, { seat: s, quiet: true }).then(function (r) {
        state.counts[s.login] = r.ok ? r.data.data.length : 0;
        drawSeats();
      });
    });
  }
  function start() {
    $("issued").textContent = "Atelier Nord Architects · issued " + nice(today(), true);
    fetch("/heads/index.json").then(function (r) { return r.json(); }).then(function (all) {
      var me = all.filter(function (e) { return e.slug === SLUG; })[0];
      if (!me) return;
      $("rules").replaceChildren.apply($("rules"), (me.rules || []).map(function (t) { return h("li", { text: t }); }));
      var a = me.adds || {};
      $("adds").textContent = a.tables + " tables · " + a.actions + " actions · " + a.hooks + " hook · " + a.roles + " roles · " + a.assertions + " test assertions";
      if (me.source) { $("source").href = me.source; $("source-top").href = me.source; }
    }).catch(function () { /* the colophon keeps its static text */ });

    fetch("/demo/users?showcase=" + SLUG).then(function (r) { if (!r.ok) throw new Error("no seats"); return r.json(); }).then(function (seats) {
      if (!seats.length) throw new Error("no seats");
      state.seats = seats;
      meetSeats();
      signIn(seats[0]);
    }).catch(function () {
      $("schedule-body").replaceChildren(h("p", { class: "empty", text: "No demo seats here. This front end signs in with the seats of a SORlean showcase; on your own installation it would take your key." }));
    });
  }
  start();
})();
