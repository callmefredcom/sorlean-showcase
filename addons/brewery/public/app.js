// Copperline Brewing: the brewhouse wallboard, a head on SORlean's API. This file draws the board and sends requests.
// It holds no rule: which tank is taken, which batch is ready, what an action answers and why it is refused all come
// from the database. The page formats, sorts and draws what it is given.
(function () {
  "use strict";
  var SLUG = "brewery", SVG = "http://www.w3.org/2000/svg";
  var $ = function (id) { return document.getElementById(id); };
  var state = { seats: [], seat: null, tanks: [], batches: [], duty: null, orders: [], parties: {}, people: {}, counts: {}, calls: 0, opener: null };

  // ---- small helpers
  function fill(el, attrs, kids, ns) {
    var k, i, c;
    for (k in attrs || {}) {
      if (attrs[k] == null || attrs[k] === false) continue;
      if (k === "class") el.setAttribute("class", attrs[k]);
      else if (k === "text") el.textContent = attrs[k];
      else if (k.slice(0, 2) === "on") el.addEventListener(k.slice(2), attrs[k]);
      else el.setAttribute(k, attrs[k] === true ? "" : attrs[k]);
    }
    for (i = 0; i < kids.length; i++) {
      c = kids[i];
      if (c == null || c === false) continue;
      if (Array.isArray(c)) fill(el, null, c, ns);
      else el.appendChild(typeof c === "string" || typeof c === "number" ? document.createTextNode(String(c)) : c);
    }
    return el;
  }
  function h(tag, attrs) { return fill(document.createElement(tag), attrs, Array.prototype.slice.call(arguments, 2)); }
  function s(tag, attrs) { return fill(document.createElementNS(SVG, tag), attrs, Array.prototype.slice.call(arguments, 2), true); }
  function iso(d) { return d.getFullYear() + "-" + String(d.getMonth() + 1).padStart(2, "0") + "-" + String(d.getDate()).padStart(2, "0"); }
  function today() { return iso(new Date()); }
  function addDays(n) { var d = new Date(); d.setDate(d.getDate() + n); return iso(d); }
  function daysTo(date) { return date ? Math.round((new Date(date + "T00:00:00") - new Date(today() + "T00:00:00")) / 86400000) : null; }
  function nice(date) { return date ? new Date(date + "T00:00:00").toLocaleDateString("en-GB", { day: "numeric", month: "short" }) : "not set"; }
  function money(n) { return "€ " + Number(n).toLocaleString("en-GB", { minimumFractionDigits: 2, maximumFractionDigits: 2 }); }
  function round0(n) { return "€ " + Number(n).toLocaleString("en-GB", { maximumFractionDigits: 0 }); }
  function litres(n) { return Number(n).toLocaleString("en-GB") + "\u00a0l"; }
  function first(name) { return String(name || "").split(/[ ,]/)[0]; }
  function rows(r) { return r.ok && r.data && Array.isArray(r.data.data) ? r.data.data : []; }
  function toast(text, refused) {
    var t = h("div", { class: "toast" + (refused ? " refused" : ""), text: text });
    $("toasts").appendChild(t);
    setTimeout(function () { t.remove(); }, 4200);
  }

  // ---- the API: every call is logged on the wire
  function api(method, path, body, opts) {
    opts = opts || {};
    var headers = { Authorization: "Bearer " + (opts.key || state.seat.key), Accept: "application/json" };
    if (body !== undefined) headers["Content-Type"] = "application/json";
    var rehearse = method !== "GET";
    if (rehearse) headers.Prefer = "dry-run";
    var t0 = performance.now(), as = opts.key ? null : state.seat.login;
    return fetch(path, { method: method, headers: headers, body: body === undefined ? undefined : JSON.stringify(body) }).then(function (res) {
      return res.text().then(function (text) {
        var data = null;
        try { data = text ? JSON.parse(text) : null; } catch (e) { data = { detail: text.slice(0, 300) }; }
        var out = { ok: res.ok, status: res.status, data: data, rehearsed: res.headers.get("Preference-Applied") === "dry-run" };
        if (!opts.quiet) logCall(method, path, body, out, Math.round(performance.now() - t0), rehearse, as);
        return out;
      });
    });
  }
  function logCall(method, path, body, out, ms, rehearse, as) {
    state.calls += 1;
    $("n-wire").textContent = state.calls;
    var refused = !out.ok, d = out.data || {};
    var curl = "curl -X " + method + " " + location.origin + path + " \\\n  -H \"Authorization: Bearer $KEY\"" +
      (rehearse ? " \\\n  -H \"Prefer: dry-run\"" : "") +
      (body !== undefined ? " \\\n  -H \"Content-Type: application/json\" \\\n  -d '" + JSON.stringify(body) + "'" : "");
    var shown = out.data && Array.isArray(out.data.data) && out.data.data.length > 3
      ? { data: out.data.data.slice(0, 3), "…": (out.data.data.length - 3) + " more rows" } : out.data;
    var copy = h("button", { class: "copy", type: "button", text: "Copy as curl", onclick: function () {
      var done = function () { toast("Copied. Put your key in $KEY."); };
      if (navigator.clipboard && navigator.clipboard.writeText) navigator.clipboard.writeText(curl).then(done, function () { toast("Select the request and copy it.", true); });
      else toast("Select the request and copy it.", true);
    } });
    var item = h("li", null, h("details", { class: "call" + (refused ? " refused" : ""), open: refused || method !== "GET" },
      h("summary", null,
        h("span", { class: "verb", text: method }),
        h("span", { class: "path", text: path }),
        h("span", { class: "status", text: out.status + " · " + ms + " ms" }),
        refused ? h("span", { class: "why" }, h("code", { text: d.code || "error" }), " " + (d.detail || ""))
          : method !== "GET" ? h("span", { class: "why dry", text: out.rehearsed ? "Ran in the database, answered, then rolled back (Prefer: dry-run)." : "Committed." }) : null),
      h("div", { class: "tag-line" }, h("span", { text: "Request, as " + as }), copy),
      h("pre", { text: curl }),
      h("div", { class: "tag-line" }, h("span", { text: refused ? "Refusal (application/problem+json)" : "Answer" })),
      h("pre", { text: JSON.stringify(shown, null, 2) })));
    $("calls").insertBefore(item, $("calls").firstChild);
    $("wire-last").replaceChildren(h("span", { class: "verb", text: method }), " " + path + " ",
      h("span", { class: "status" + (refused ? " refused" : ""), text: String(out.status) + (refused && d.code ? " " + d.code : "") }));
  }

  // ---- what the seat sees
  function load() {
    $("tanks").replaceChildren(h("div", { class: "wait", text: "Reading the brewhouse…" }));
    return Promise.all([
      api("GET", "/" + SLUG + "/tank_boards?limit=100"),
      api("GET", "/" + SLUG + "/batches?limit=200"),
      api("GET", "/" + SLUG + "/duty_positions?limit=1"),
      api("GET", "/sales/sales_orders?limit=50"),
      api("GET", "/core/parties?limit=200", undefined, { quiet: true })
    ]).then(function (r) {
      state.tanks = rows(r[0]).sort(function (a, b) { return a.code < b.code ? -1 : 1; });
      state.batches = rows(r[1]);
      state.duty = rows(r[2])[0] || null;
      state.orders = rows(r[3]).filter(function (o) { return o.state === "draft" || o.state === "sent"; })
        .sort(function (a, b) { return Number(b.net_total) - Number(a.net_total); });
      state.parties = {};
      rows(r[4]).forEach(function (p) { state.parties[p.id] = p.name; });
      draw();
    });
  }
  function isManager() { return state.seat.roles.indexOf("brewery_manager") >= 0; }
  function brewer(id) { return state.people[id] ? first(state.people[id]) : null; }

  // ---- a tank, drawn as a vessel. The colour of the beer is only paint: it follows the style's name.
  var PAINT = [[/stout|porter|black/i, "#3B2417", "#6B4630"], [/amber|red|strong|warmer/i, "#B4531F", "#E07B35"], [/sour|fruit/i, "#C9604A", "#EE8C6E"],
               [/ipa|india|pale/i, "#D98A1F", "#F4B545"], [/tripel|saison|blond|wit/i, "#D9A62A", "#F6D060"], [/./, "#E0A92B", "#F8D25C"]];
  function paint(style) {
    for (var i = 0; i < PAINT.length; i++) if (PAINT[i][0].test(style || "")) return PAINT[i];
    return PAINT[PAINT.length - 1];
  }
  function vessel(t) {
    var id = "v" + t.id, taken = t.batch_id != null, known = taken && t.batch_no != null;
    var level = known ? Math.max(0.08, Math.min(1, Number(t.brewed_l) / Number(t.capacity_l))) : 0;
    var top = 152 - level * 128, p = paint(t.style), shell = "M12 42 Q12 10 50 10 Q88 10 88 42 L88 118 L57 160 L43 160 L12 118 Z";
    var inside = [];
    if (known) {
      inside.push(s("rect", { x: 8, y: top, width: 84, height: 160 - top, fill: "url(#g" + id + ")", class: "beer" }));
      if (t.state === "fermenting") {
        inside.push(s("path", { d: "M8 " + top + " q7 -5 14 0 t14 0 t14 0 t14 0 t14 0 t14 0 v5 h-84 z", class: "krausen" }));
        [[30, 0], [52, 0.9], [68, 1.7], [41, 2.4]].forEach(function (b) {
          inside.push(s("circle", { cx: b[0], cy: 140, r: 2.2, class: "bubble", style: "animation-delay:" + b[1] + "s" }));
        });
      } else {
        inside.push(s("rect", { x: 8, y: top, width: 84, height: 2.5, class: "meniscus" }));
      }
    } else if (taken) {
      inside.push(s("rect", { x: 8, y: 8, width: 84, height: 154, fill: "url(#hatch)" }));
    }
    return s("svg", { class: "vessel", viewBox: "0 0 100 182", "aria-hidden": "true", focusable: "false" },
      s("defs", null,
        s("clipPath", { id: "c" + id }, s("path", { d: shell })),
        s("linearGradient", { id: "g" + id, x1: 0, y1: 0, x2: 1, y2: 0 },
          s("stop", { offset: "0", "stop-color": p[1] }), s("stop", { offset: "0.45", "stop-color": p[2] }), s("stop", { offset: "1", "stop-color": p[1] })),
        s("pattern", { id: "hatch", width: 8, height: 8, patternUnits: "userSpaceOnUse", patternTransform: "rotate(45)" },
          s("rect", { width: 8, height: 8, fill: "#2B2119" }), s("rect", { width: 3, height: 8, fill: "#4A3A2B" }))),
      s("path", { d: "M20 112 L13 178 M80 112 L87 178 M8 178 H20 M80 178 H92", class: "legs" }),
      s("rect", { x: 43, y: 3, width: 14, height: 8, rx: 2, class: "manway" }),
      s("path", { d: shell, class: "shell" }),
      s("g", { "clip-path": "url(#c" + id + ")" }, inside, s("path", { d: "M20 20 Q18 60 20 112", class: "shine" })),
      s("path", { d: shell, class: "rim" }),
      s("path", { d: "M12 42 H88 M12 118 H88", class: "seam" }),
      s("path", { d: "M50 160 V170 M44 170 H56", class: "valve" }));
  }
  function tankCard(t) {
    var taken = t.batch_id != null, known = taken && t.batch_no != null, to = daysTo(t.ready_on);
    var who = known ? brewer(t.owner_id) : null;
    var side, label;
    if (known) {
      side = [h("span", { class: "day" }, h("small", { text: "Day" }), String(t.tank_days)),
        h("span", { class: "phase " + t.state, text: t.state }),
        t.is_ready ? h("span", { class: "stamp", text: "Ready to package" })
          : t.state === "conditioning" && to != null ? h("span", { class: "chalk soon", text: to === 1 ? "ready tomorrow" : "ready in " + to + " days" })
          : h("span", { class: "chalk soon", text: "earliest " + nice(t.ready_on) })];
      label = h("span", { class: "label" },
        h("b", { text: t.recipe_name }),
        h("span", { text: [t.style, Number(t.abv) + " %", litres(t.brewed_l)].filter(Boolean).join(" · ") }),
        h("span", { class: "mono" }, t.batch_no, who ? " · " + who : ""));
    } else if (taken) {
      side = [h("span", { class: "day none" }, h("small", { text: "Tank" }), "In use")];
      label = h("span", { class: "label hidden-batch" }, h("b", { text: "A colleague's batch" }), h("span", { text: "In use. The batch is not yours, so the database does not show it to you." }));
    } else {
      side = [h("span", { class: "day none" }, h("small", { text: "Tank" }), "Free"), h("span", { class: "chalk soon", text: "start a batch here" })];
      label = h("span", { class: "label empty" }, h("b", { text: "Empty" }), h("span", { text: "Cleaned and waiting for the next brew." }));
    }
    return h("button", { class: "tank" + (t.is_ready ? " is-ready" : "") + (taken ? "" : " is-free"), type: "button", "data-tank": t.code,
      "aria-label": t.code + (known ? ", " + t.recipe_name + ", day " + t.tank_days + ", " + t.state + (t.is_ready ? ", ready to package" : "") : taken ? ", in use" : ", empty") + ". Open the tank sheet.",
      onclick: function (e) { sheet(t, null, e.currentTarget); } },
      h("span", { class: "plate" }, h("b", { text: t.code }), h("i", { class: "chalk", text: t.name || "" })),
      h("span", { class: "body" }, h("span", { class: "pot" }, vessel(t), h("small", { text: "holds " + litres(t.capacity_l) })), h("span", { class: "side" }, side)),
      label);
  }

  // ---- the board
  function draw() {
    var taken = state.tanks.filter(function (t) { return t.batch_id != null; }).length;
    $("hall-note").textContent = state.tanks.length ? taken + " of " + state.tanks.length + " in use · tap a tank for its sheet" : "";
    $("tanks").replaceChildren.apply($("tanks"), state.tanks.length ? state.tanks.map(tankCard)
      : [h("div", { class: "wait", text: "No tank for this seat: the database returned none." })]);
    drawDuty(); drawReady(); drawOrders(); drawPlan(); drawCellar();
  }
  function tally(n, over) {   // chalk strokes in fives; the ones past the guarantee in brick
    var g = s("svg", { class: "tally", viewBox: "0 0 " + (Math.ceil(n / 5) * 46 + 4) + " 34", role: "img", "aria-label": n + " strokes" }), i, x, cls;
    for (i = 0; i < n; i++) {
      x = Math.floor(i / 5) * 46 + 6 + (i % 5) * 8; cls = i >= over ? "over" : "";
      if (i % 5 === 4) g.appendChild(s("path", { d: "M" + (x - 36) + " 26 L" + (x + 2) + " 8", class: cls }));
      else g.appendChild(s("path", { d: "M" + x + " 5 L" + (x + (i % 2 ? 1 : -1)) + " 29", class: cls }));
    }
    return g;
  }
  function drawDuty() {
    var d = state.duty;
    if (!d) { $("duty").replaceChildren(h("p", { class: "slate-note", text: "No duty position for this seat." })); return; }
    var hundred = Math.floor(Number(d.duty_accrued) / 100), cap = Math.floor(Number(d.duty_guarantee) / 100);
    $("duty").replaceChildren(
      h("p", { class: "figure" + (d.is_holding_orders ? " over" : "") }, money(d.duty_accrued)),
      h("p", { class: "slate-note", text: "on beer packaged in the last " + d.duty_window_days + " days, since " + nice(d.since_on) }),
      tally(hundred, cap),
      h("p", { class: "chalk tally-note", text: "one stroke = € 100 · guarantee " + round0(d.duty_guarantee) }),
      h("p", { class: "verdict " + (d.is_holding_orders ? "over" : "under") },
        d.is_holding_orders ? "Over the guarantee: orders above " + round0(d.order_hold_above) + " wait." : "Under the guarantee: every order may be confirmed."));
  }
  function drawReady() {
    var cond = state.tanks.filter(function (t) { return t.state === "conditioning"; })
      .sort(function (a, b) { return (a.ready_on || "") < (b.ready_on || "") ? -1 : 1; });
    $("ready").replaceChildren.apply($("ready"), cond.length ? cond.map(function (t) {
      var to = daysTo(t.ready_on);
      return h("li", null, h("button", { type: "button", class: "ready-row" + (t.is_ready ? " go" : ""), onclick: function (e) { sheet(t, "package", e.currentTarget); } },
        h("b", { text: t.code }),
        h("span", { class: "r-name" }, t.recipe_name, h("small", { text: "day " + t.tank_days + " · " + litres(t.brewed_l) })),
        h("span", { class: "r-when", text: t.is_ready ? (to === 0 ? "today" : "since " + nice(t.ready_on)) : "in " + to + (to === 1 ? " day" : " days") })));
    }) : [h("li", { class: "slate-note", text: "Nothing conditioning on this seat's board." })]);
  }
  function drawOrders() {
    var d = state.duty;
    $("orders-note").textContent = d ? "Confirming is SORlean's own action. This brewery's hook holds an order above " + round0(d.order_hold_above) + " while the duty is over the guarantee."
      : "Confirming is SORlean's own action.";
    $("orders").replaceChildren.apply($("orders"), state.orders.length ? state.orders.map(function (o) {
      var box = h("div", { class: "answer-slot" });
      return h("li", null,
        h("div", { class: "order" },
          h("span", { class: "o-name" }, state.parties[o.party_id] || "Customer", h("small", { class: "mono", text: o.name || "quotation" })),
          h("span", { class: "o-total" }, money(o.net_total), h("small", { text: "before tax" })),
          h("button", { class: "btn small", type: "button", "data-order": o.name, text: "Confirm", onclick: function () {
            api("POST", "/sales/actions/order_confirm", { order_id: o.id }).then(function (r) {
              box.replaceChildren(answer(r, function () { return [h("b", { text: (o.name || "The order") + " would be confirmed" }), h("p", { text: "Every rule passed, this brewery's own included." })]; }));
            });
          } })),
        box);
    }) : [h("li", { class: "slate-note", text: "No quotation for this seat. A brewer sees the orders they own, and these are the head brewer's: the database returned none." })]);
  }
  function drawPlan() {
    var plan = state.batches.filter(function (b) { return b.state === "planned"; }).sort(function (a, b) { return a.batch_no < b.batch_no ? -1 : 1; });
    $("plan").replaceChildren.apply($("plan"), plan.length ? plan.map(function (b) {
      return h("li", { class: "ticket" },
        h("span", { class: "mono", text: b.batch_no }),
        h("b", { text: b.recipe_name }),
        h("span", { text: [b.style, Number(b.abv) + " %"].filter(Boolean).join(" · ") }),
        h("span", { class: "t-vol", text: litres(b.brewed_l) }),
        brewer(b.owner_id) ? h("span", { class: "chalk", text: brewer(b.owner_id) }) : null);
    }) : [h("li", { class: "slate-note", text: "Nothing planned on this seat's board." })]);
  }
  function drawCellar() {
    var done = state.batches.filter(function (b) { return b.state === "packaged" || b.state === "dumped"; })
      .sort(function (a, b) { return (a.packaged_on || a.dumped_on) < (b.packaged_on || b.dumped_on) ? 1 : -1; }).slice(0, 9);
    if (!done.length) { $("cellar").replaceChildren(h("p", { class: "slate-note", text: "Nothing packaged on this seat's board." })); return; }
    $("cellar").replaceChildren(h("table", null,
      h("thead", null, h("tr", null, h("th", { text: "Batch" }), h("th", { text: "Beer" }), h("th", { class: "num", text: "Packaged" }), h("th", { class: "num", text: "Duty due" }), h("th", { text: "Day" }))),
      h("tbody", null, done.map(function (b) {
        var dumped = b.state === "dumped";
        return h("tr", { class: dumped ? "dumped" : "" },
          h("td", { class: "mono", text: b.batch_no }),
          h("td", null, b.recipe_name, dumped ? h("small", { text: "Dumped: " + (b.dump_reason || "") }) : h("small", { text: Number(b.abv) + " % · " + (brewer(b.owner_id) || "") })),
          h("td", { class: "num", text: dumped ? "none" : litres(b.packaged_l) }),
          h("td", { class: "num", text: dumped ? "no duty" : money(b.duty_due) }),
          h("td", { text: nice(b.packaged_on || b.dumped_on) }));
      }))));
  }

  // ---- an action's answer: what it returned, or the refusal with its code, its field and the way to recover
  function answer(r, okView) {
    if (r.ok) {
      return h("div", { class: "answer ok", "data-answer": "ok" }, okView(r.data),
        h("p", { class: "hint", text: r.rehearsed ? "Rehearsed: the database ran it, then rolled back. Nothing was saved." : "Saved." }));
    }
    var d = r.data || {};
    return h("div", { class: "answer refused", "data-answer": d.code || String(r.status) },
      h("b", { text: r.status === 403 ? "Not allowed" : r.status === 404 ? "Not found for you" : "Refused" }),
      h("span", { class: "code", text: r.status + " " + (d.code || "") + (d.field ? " · field " + d.field : "") }),
      h("p", { text: d.detail || "" }),
      d.hint ? h("p", { class: "hint", text: d.hint }) : null);
  }
  // a field of a form: the refusal that names it is shown under it
  function field(name, label, input, note) {
    var err = h("span", { class: "err", role: "alert" });
    var el = h("label", { class: "field", "data-field": name }, h("span", { class: "lab", text: label }), input, note ? h("span", { class: "note", text: note }) : null, err);
    el.fail = function (text) { el.classList.toggle("invalid", !!text); err.textContent = text || ""; };
    return el;
  }
  function presets(list) {
    return h("div", { class: "try" }, h("span", { text: "Trip a rule" }), list.map(function (p) {
      return h("button", { type: "button", text: p[0], onclick: p[1] });
    }));
  }
  function form(fields, button, send, okView) {
    var box = h("div", { class: "answer-slot" }), go = h("button", { class: "btn", type: "submit", text: button });
    var f = h("form", { novalidate: true }, fields, go, box);
    f.addEventListener("submit", function (e) {
      e.preventDefault();
      Array.prototype.forEach.call(f.querySelectorAll(".field"), function (x) { x.fail(""); });
      go.disabled = true;
      send().then(function (r) {
        go.disabled = false;
        box.replaceChildren(answer(r, okView));
        var named = !r.ok && r.data && r.data.field ? f.querySelector('.field[data-field="' + r.data.field + '"]') : null;
        if (named) named.fail(r.data.detail);
      });
    });
    return f;
  }

  // ---- the tank sheet: what a brewer does from a tank. Every tab sends its request; the database says yes or no.
  function sheet(t, tab, opener) {
    var known = t.batch_id != null && t.batch_no != null, taken = t.batch_id != null;
    var tabs = [["start", "Start a batch"]].concat(taken ? [["condition", "Condition"], ["package", "Package"], ["dump", "Dump"]] : [], [["direct", "Write directly"]]);
    var pane = h("div", { class: "pane", role: "tabpanel" });
    var bar = h("div", { class: "tabs", role: "tablist" }, tabs.map(function (x) {
      return h("button", { type: "button", role: "tab", "data-tab": x[0], text: x[1], onclick: function () { show(x[0]); } });
    }));
    function show(name) {
      Array.prototype.forEach.call(bar.children, function (b) { b.setAttribute("aria-selected", String(b.dataset.tab === name)); });
      pane.replaceChildren(({ start: paneStart, condition: paneCondition, package: panePackage, dump: paneDump, direct: paneDirect })[name](t));
    }
    var facts = known ? [["Batch", t.batch_no], ["Beer", t.recipe_name], ["Brewed", litres(t.brewed_l) + " at " + Number(t.abv) + " %"], ["Brew day", nice(t.brewed_on)],
                         ["In tank", t.tank_days + " days, " + t.state], ["May be packaged", "from " + nice(t.ready_on)]]
      : taken ? [["Batch", "a colleague's, hidden from this seat"], ["Holds", litres(t.capacity_l)]]
      : [["Batch", "none: the tank is free"], ["Holds", litres(t.capacity_l)]];
    modal(h("div", { class: "sheet" },
      h("header", { class: "sheet-head" },
        h("span", { class: "plate big" }, h("b", { text: t.code }), h("i", { class: "chalk", text: t.name || "" })),
        h("div", null, h("h3", { id: "m-title", text: known ? t.recipe_name : taken ? "In use" : "Empty tank" }),
          h("p", { text: "Tank sheet. As " + state.seat.name + ": the database decides what this seat may do." })),
        h("button", { class: "link x", type: "button", "data-close": true, text: "Close" })),
      h("dl", { class: "facts" }, facts.map(function (f) { return h("div", null, h("dt", { text: f[0] }), h("dd", { text: f[1] })); })),
      bar, pane), opener);
    show(tab || (!taken ? "start" : t.state === "fermenting" ? "condition" : known ? "package" : "start"));
  }
  function paneStart(t) {
    var list = state.batches.filter(function (b) { return b.state === "planned" || b.state === "fermenting" || b.state === "conditioning"; })
      .sort(function (a, b) { return (a.state === "planned" ? 0 : 1) - (b.state === "planned" ? 0 : 1) || (a.batch_no < b.batch_no ? -1 : 1); });
    var batch = h("select", { id: "f-batch" }, list.map(function (b) {
      return h("option", { value: b.id, text: b.batch_no + " · " + b.recipe_name + " · " + litres(b.brewed_l) + " · " + b.state });
    }));
    var tank = h("select", { id: "f-tank" }, state.tanks.map(function (x) {
      return h("option", { value: x.id, selected: x.id === t.id, text: x.code + " · " + (x.name || "") + " · " + litres(x.capacity_l) + (x.batch_id != null ? " · in use" : " · free") });
    }));
    var day = h("input", { type: "date", id: "f-day", value: today() });
    function pick(sel, test) { var o = Array.prototype.filter.call(sel.options, test)[0]; if (o) sel.value = o.value; else toast("Nothing on this seat's board to try that with."); }
    function by(arr, id) { return arr.filter(function (x) { return String(x.id) === String(id); })[0] || {}; }
    if (!list.length) return h("p", { class: "slate-note", text: "This seat has no batch to start: the database returned none." });
    return form([
      h("p", { class: "lede", text: "A planned batch goes into a free tank that is large enough. It is fermenting from then on." }),
      field("batch_id", "Batch", batch), field("tank_id", "Into tank", tank), field("brewed_on", "Brew day", day),
      presets([
        ["An occupied tank", function () { pick(tank, function (o) { return by(state.tanks, o.value).batch_id != null; }); }],
        ["The smallest tank", function () { var m = state.tanks.slice().sort(function (a, b) { return a.capacity_l - b.capacity_l; })[0]; tank.value = m.id; }],
        ["Brewed tomorrow", function () { day.value = addDays(1); }],
        ["A batch already in a tank", function () { pick(batch, function (o) { return by(list, o.value).state !== "planned"; }); }]
      ])], "Start the batch", function () {
      return api("POST", "/" + SLUG + "/actions/batch_start", { batch_id: Number(batch.value), tank_id: Number(tank.value), brewed_on: day.value });
    }, function (d) {
      return [h("b", { text: "It would be fermenting in " + by(state.tanks, tank.value).code }), h("p", { text: "First day it may be packaged: " + nice(d.result) + "." })];
    });
  }
  function paneCondition(t) {
    var abv = h("input", { type: "number", id: "f-abv", inputmode: "decimal", step: "0.1", min: "0", placeholder: t.abv != null ? "recipe: " + Number(t.abv) : "" });
    return form([
      h("p", { class: "lede", text: "Fermentation is over: the batch conditions in the same tank, and the strength measured replaces the recipe's target." }),
      field("abv", "Measured strength, % ABV", abv, "Left empty, the recipe's strength stands."),
      presets([["Measure 25 %", function () { abv.value = "25"; }]])], "Move to conditioning", function () {
      return api("POST", "/" + SLUG + "/actions/batch_condition", { batch_id: t.batch_id, abv: abv.value === "" ? null : Number(abv.value) });
    }, function (d) { return [h("b", { text: "It would be conditioning" }), h("p", { text: "Strength on record: " + Number(d.result) + " %." })]; });
  }
  function panePackage(t) {
    var vol = h("input", { type: "number", id: "f-vol", inputmode: "decimal", step: "10", min: "0", value: t.brewed_l != null ? String(Math.round(Number(t.brewed_l) * 0.97)) : "" });
    return form([
      h("p", { class: "lede", text: "Kegs and cases are counted: the litres packaged are recorded, the tank is freed and the duty is worked out." }),
      field("packaged_l", "Packaged, litres", vol, t.brewed_l != null ? "Brewed: " + litres(t.brewed_l) + "." : null),
      presets([["More than was brewed", function () { vol.value = String(Number(t.brewed_l || 0) + 500); }], ["Nothing", function () { vol.value = "0"; }]])], "Package the batch", function () {
      return api("POST", "/" + SLUG + "/actions/batch_package", { batch_id: t.batch_id, packaged_l: vol.value === "" ? null : Number(vol.value) });
    }, function (d) {
      return [h("b", { text: "Duty due " + money(d.result) }), h("p", { text: litres(vol.value) + " packaged, " + t.code + " free again. The duty is the database's sum: hectolitres x ABV x the rate." })];
    });
  }
  function paneDump(t) {
    var reason = h("input", { type: "text", id: "f-reason", placeholder: "Infection, stuck fermentation, off flavour", value: "Off flavour at the sample tap" });
    return form([
      h("p", { class: "lede", text: "Pouring a batch away is the head brewer's decision, and it takes a reason. No duty is due on it." }),
      field("reason", "Reason", reason),
      presets([["No reason", function () { reason.value = ""; }]])], isManager() ? "Dump the batch" : "Dump the batch (head brewer only)", function () {
      return api("POST", "/" + SLUG + "/actions/batch_dump", { batch_id: t.batch_id, reason: reason.value });
    }, function () { return [h("b", { text: "It would be dumped" }), h("p", { text: t.code + " would be free, and the batch would owe no duty." })]; });
  }
  function paneDirect(t) {
    var box = h("div", { class: "answer-slot" });
    function patch(path, body, what) {
      return function () {
        api("PATCH", path, body).then(function (r) {
          box.replaceChildren(answer(r, function () { return [h("b", { text: "The database accepted it" }), h("p", { text: what }) ]; }));
        });
      };
    }
    return h("div", null,
      h("p", { class: "lede", text: "Skip the actions and write the row yourself, as any API client could try. The database answers the same way." }),
      h("div", { class: "direct" },
        t.batch_id != null ? h("button", { class: "btn quiet", type: "button", text: "Set the batch to packaged", onclick: patch("/" + SLUG + "/batches/" + t.batch_id, { state: "packaged" }, "The state would be packaged.") }) : null,
        t.batch_id != null ? h("button", { class: "btn quiet", type: "button", text: "Shave its strength to 0.5 %", onclick: patch("/" + SLUG + "/batches/" + t.batch_id, { abv: 0.5 }, "The strength would be 0.5 %.") }) : null,
        h("button", { class: "btn quiet", type: "button", text: "Repaint the tank as 9,000 litres", onclick: patch("/" + SLUG + "/tanks/" + t.id, { capacity_l: 9000 }, "Tanks are the head brewer's to change: the capacity would be 9,000 litres.") })),
      box);
  }

  // ---- a modal: focus kept inside, Escape closes, focus goes back to what opened it
  function modal(content, opener) {
    var veil = $("modal");
    var dialog = h("div", { class: "dialog", role: "dialog", "aria-modal": "true", "aria-labelledby": "m-title", tabindex: "-1" }, content);
    function close() { veil.hidden = true; veil.replaceChildren(); document.removeEventListener("keydown", key); document.body.classList.remove("lock"); if (opener && opener.isConnected) opener.focus(); }
    function key(e) {
      if (e.key === "Escape") { close(); return; }
      if (e.key !== "Tab") return;
      var f = Array.prototype.filter.call(dialog.querySelectorAll("button, input, select, a[href]"), function (x) { return !x.disabled && x.offsetParent !== null; });
      if (!f.length) return;
      var i = f.indexOf(document.activeElement);
      if (e.shiftKey && i <= 0) { e.preventDefault(); f[f.length - 1].focus(); }
      else if (!e.shiftKey && (i === f.length - 1 || i < 0)) { e.preventDefault(); f[0].focus(); }
    }
    veil.replaceChildren(dialog);
    veil.hidden = false;
    document.body.classList.add("lock");
    veil.onclick = function (e) { if (e.target === veil || e.target.closest("[data-close]")) close(); };
    document.addEventListener("keydown", key);
    dialog.focus();
    return close;
  }
  function about(opener) {
    var list = h("ul", { class: "rules" }), adds = h("p", { class: "mono adds" });
    modal(h("div", { class: "sheet" },
      h("header", { class: "sheet-head" },
        h("div", null, h("h3", { id: "m-title", text: "Added to SORlean for this brewery" }),
          h("p", { text: "SORlean brings the customers, the products, the quotations and the accounts. These rules are the brewery's own, written in SQL." })),
        h("button", { class: "link x", type: "button", "data-close": true, text: "Close" })),
      list, adds,
      h("p", { class: "lede" }, "The board is static HTML, CSS and JavaScript with no rule in it. ",
        h("a", { href: $("source").href, rel: "noopener", text: "Read the SQL" }), " that answers it.")), opener);
    fetch("/heads/index.json").then(function (r) { return r.json(); }).then(function (all) {
      var me = all.filter(function (e) { return e.slug === SLUG; })[0];
      if (!me) return;
      list.replaceChildren.apply(list, (me.rules || []).map(function (t) { return h("li", { text: t }); }));
      var a = me.adds || {};
      adds.textContent = a.tables + " tables · " + a.actions + " actions · " + a.hooks + " hook · " + a.roles + " roles · " + a.assertions + " test assertions";
    }).catch(function () { list.replaceChildren(h("li", { text: "The rules are listed in the SQL." })); });
  }

  // ---- seats
  function may(seat) {
    var role = seat.kind === "agent" ? "AI agent" : seat.roles.indexOf("brewery_manager") >= 0 ? "Head brewer" : seat.roles.indexOf("brewery_brewer") >= 0 ? "Brewer" : "Reader";
    $("may").replaceChildren(h("b", { text: "You are " + seat.name + (seat.kind === "agent" ? ". " : ", " + role.toLowerCase() + ". ") }), seat.description + " ",
      h("span", { class: "mono", text: seat.roles.filter(function (r) { return /brewery|agent/.test(r); }).join(" · ") }));
  }
  function drawSeats() {
    $("seats").replaceChildren.apply($("seats"), state.seats.map(function (x) {
      var c = state.counts[x.login];
      return h("button", { class: "seat", type: "button", role: "radio", "aria-checked": String(x === state.seat), "data-seat": x.login, onclick: function () { if (x !== state.seat) signIn(x); } },
        h("b", { text: first(x.name) }),
        h("small", { text: x.kind === "agent" ? "AI agent" : x.roles.indexOf("brewery_manager") >= 0 ? "Head brewer" : "Brewer" }),
        h("span", { class: "count" }, c == null ? "·" : String(c), h("i", { text: c === 1 ? "batch" : "batches" })));
    }));
  }
  function signIn(seat) {
    state.seat = seat;
    drawSeats(); may(seat);
    return load();
  }
  function meetSeats() {   // one quiet look per seat: who they are, and how many batches the database shows them
    return Promise.all(state.seats.map(function (x) {
      return Promise.all([api("GET", "/me", undefined, { key: x.key, quiet: true }), api("GET", "/" + SLUG + "/batches?limit=200", undefined, { key: x.key, quiet: true })]).then(function (r) {
        var me = r[0].ok ? r[0].data : {}, id = me.user_id || me.id || (me.user && me.user.id);
        if (id != null) state.people[id] = x.name;
        state.counts[x.login] = rows(r[1]).length;
      });
    }));
  }
  function start() {
    $("today").textContent = new Date().toLocaleDateString("en-GB", { weekday: "long", day: "numeric", month: "long" });
    $("about-open").addEventListener("click", function (e) { about(e.currentTarget); });
    function wire(open) { $("wire").hidden = !open; $("wire-open").setAttribute("aria-expanded", String(open)); if (open) $("wire-close").focus(); else $("wire-open").focus(); }
    $("wire-open").addEventListener("click", function () { wire($("wire").hidden); });
    $("wire-close").addEventListener("click", function () { wire(false); });
    document.addEventListener("keydown", function (e) { if (e.key === "Escape" && !$("wire").hidden && $("modal").hidden) wire(false); });

    fetch("/demo/users?showcase=" + SLUG).then(function (r) { if (!r.ok) throw new Error("no seats"); return r.json(); }).then(function (seats) {
      if (!seats.length) throw new Error("no seats");
      state.seats = seats;
      state.seat = seats[0];
      drawSeats();
      return meetSeats().then(function () { return signIn(seats[0]); });
    }).catch(function () {
      $("tanks").replaceChildren(h("div", { class: "wait" }, h("b", { text: "No demo seats here. " }),
        "This board signs in with the demo seats of a SORlean showcase. On your own installation it would take your key."));
    });
  }
  start();
})();
