// Willowbank Veterinary: the front desk of a practice, on SORlean's API. This file draws screens and sends requests.
// It holds no rule: who sees which patient, what an action answers and why it is refused all come from the database.
(function () {
  "use strict";
  var SLUG = "vetclinic";
  var $ = function (id) { return document.getElementById(id); };
  var wide = window.matchMedia("(min-width: 900px)");
  var state = { seats: [], seat: null, patients: [], parties: {}, people: {}, entries: [], orders: [], setting: null,
                calls: 0, counts: {}, species: "all", q: "", drug: null, about: null };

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
  var NS = "http://www.w3.org/2000/svg";
  function draw(shapes, cls, box) {
    var s = document.createElementNS(NS, "svg");
    s.setAttribute("viewBox", box || "0 0 48 48");
    s.setAttribute("class", cls || "");
    s.setAttribute("aria-hidden", "true");
    shapes.forEach(function (sh) {
      var el = document.createElementNS(NS, sh[0]), k;
      for (k in sh[1]) el.setAttribute(k, sh[1][k]);
      s.appendChild(el);
    });
    return s;
  }
  function iso(d) { return d.getFullYear() + "-" + String(d.getMonth() + 1).padStart(2, "0") + "-" + String(d.getDate()).padStart(2, "0"); }
  function today() { return iso(new Date()); }
  function addDays(n) { var d = new Date(); d.setDate(d.getDate() + n); return iso(d); }
  function days(date) { return date ? Math.round((new Date(date + "T00:00:00") - new Date(today() + "T00:00:00")) / 86400000) : null; }
  function nice(date, short) {
    if (!date) return "none";
    return new Date(String(date).slice(0, 10) + "T00:00:00").toLocaleDateString("en-GB", short ? { day: "numeric", month: "short" } : { day: "numeric", month: "short", year: "numeric" });
  }
  function clock(ts) { return new Date(ts).toLocaleTimeString("en-GB", { hour: "2-digit", minute: "2-digit" }); }
  function money(n) { return "£" + Number(n).toLocaleString("en-GB", { minimumFractionDigits: 2, maximumFractionDigits: 2 }); }
  function mg(n) { return Number(n).toLocaleString("en-GB", { maximumFractionDigits: 3 }) + " mg"; }
  function first(name) { return String(name || "").split(/[ ,]/)[0]; }
  function cap(s) { s = String(s || "").replace(/_/g, " "); return s.charAt(0).toUpperCase() + s.slice(1); }
  function age(born) {
    if (!born) return "age unknown";
    var m = Math.floor(-days(born) / 30.44);
    return m < 12 ? m + (m === 1 ? " month" : " months") : Math.floor(m / 12) + (m < 24 ? " year" : " years");
  }
  function toast(text, refused) {
    var t = h("div", { class: "toast" + (refused ? " refused" : ""), text: text });
    $("toasts").appendChild(t);
    setTimeout(function () { t.classList.add("out"); }, 3400);
    setTimeout(function () { t.remove(); }, 3800);
  }

  // ---- the species, drawn
  var GLYPHS = {
    dog: [
      ["path", { class: "ear", d: "M13 15c-5 0-8.5 4-8.5 9.5 0 4.500 2 8.500 5.200 8.500 2.600 0 3.800-3 3.800-6.500z" }],
      ["path", { class: "ear", d: "M35 15c5 0 8.500 4 8.500 9.500 0 4.500-2 8.500-5.200 8.500-2.600 0-3.800-3-3.800-6.500z" }],
      ["path", { class: "fur", d: "M13 19c0-6.500 4.800-11 11-11s11 4.500 11 11v7c0 7-4.800 13-11 13s-11-6-11-13z" }],
      ["circle", { class: "dot", cx: 19.5, cy: 22, r: 1.7 }], ["circle", { class: "dot", cx: 28.5, cy: 22, r: 1.7 }],
      ["ellipse", { class: "dot", cx: 24, cy: 28.5, rx: 2.9, ry: 2.1 }],
      ["path", { class: "ln", d: "M24 30.500v2.200M24 32.700c-1.200 1.800-3.600 1.900-4.800.400M24 32.700c1.200 1.800 3.600 1.900 4.800.400" }]
    ],
    cat: [
      ["path", { class: "fur", d: "M11 9.500l3.500 11c-.600 1.700-1 3.500-1 5.500 0 7 4.700 12.500 10.500 12.500S34.500 33 34.500 26c0-2-.400-3.800-1-5.500l3.500-11-8.500 5.500c-2.900-.900-6.100-.900-9 0z" }],
      ["path", { class: "ear", d: "M14 13.500l1.700 5.300 3-2.200zM34 13.500l-1.700 5.300-3-2.200z" }],
      ["circle", { class: "dot", cx: 20, cy: 25.5, r: 1.7 }], ["circle", { class: "dot", cx: 28, cy: 25.5, r: 1.7 }],
      ["path", { class: "dot", d: "M22.500 29.400h3L24 31.300z" }],
      ["path", { class: "ln", d: "M24 31.300c-.800 1.600-2.600 1.800-3.600.800M24 31.300c.800 1.600 2.600 1.800 3.600.800M15.500 29.500l-5.500-1M15.500 32l-5.500 1.200M32.500 29.500l5.500-1M32.500 32l5.500 1.200" }]
    ],
    rabbit: [
      ["path", { class: "fur", d: "M20.500 22c-4.500-5-6-14.500-2.700-17.500 3.200-2.500 6.700 5 5.700 17z" }],
      ["path", { class: "fur", d: "M27.500 22c4.500-5 6-14.500 2.700-17.500-3.200-2.500-6.700 5-5.700 17z" }],
      ["path", { class: "ear", d: "M20.300 18c-2.200-3.500-2.800-8.500-1.500-10.500 1.500-.800 3 3.500 3 9zM27.700 18c2.200-3.500 2.800-8.500 1.500-10.500-1.500-.800-3 3.500-3 9z" }],
      ["circle", { class: "fur", cx: 24, cy: 30, r: 10.5 }],
      ["circle", { class: "dot", cx: 19.8, cy: 29, r: 1.7 }], ["circle", { class: "dot", cx: 28.2, cy: 29, r: 1.7 }],
      ["path", { class: "dot", d: "M22.600 33h2.800L24 34.800z" }],
      ["path", { class: "ln", d: "M24 34.800v1.700M24 36.500c-.700 1-2 1.100-2.800.400M24 36.500c.700 1 2 1.100 2.800.400" }]
    ],
    ferret: [
      ["circle", { class: "ear", cx: 14.5, cy: 17.5, r: 4.2 }], ["circle", { class: "ear", cx: 33.5, cy: 17.5, r: 4.2 }],
      ["ellipse", { class: "fur", cx: 24, cy: 27, rx: 12.5, ry: 11.5 }],
      ["path", { class: "ear", d: "M12.500 24.500c3-4 7.500-5 11.500-2.300 4-2.700 8.500-1.700 11.500 2.300-2.500 3.800-6.500 4.800-11.500 2.500-5 2.300-9 1.300-11.500-2.500z" }],
      ["circle", { class: "lit", cx: 19.3, cy: 24.6, r: 2 }], ["circle", { class: "lit", cx: 28.7, cy: 24.6, r: 2 }],
      ["circle", { class: "dot", cx: 19.5, cy: 24.8, r: 1.1 }], ["circle", { class: "dot", cx: 28.5, cy: 24.8, r: 1.1 }],
      ["ellipse", { class: "dot", cx: 24, cy: 31.5, rx: 2.2, ry: 1.6 }],
      ["path", { class: "ln", d: "M24 33v1.600M24 34.600c-.700 1-2 1.100-2.800.400M24 34.600c.700 1 2 1.100 2.800.400" }]
    ],
    guinea_pig: [
      ["path", { class: "ear", d: "M11.500 20c-3-2.500-2.500-6.500.800-7 2.500-.300 4.200 1.700 4.200 4.500z" }],
      ["path", { class: "ear", d: "M36.500 20c3-2.500 2.500-6.500-.800-7-2.500-.300-4.200 1.700-4.200 4.500z" }],
      ["ellipse", { class: "fur", cx: 24, cy: 27.5, rx: 15.5, ry: 11.5 }],
      ["path", { class: "ear", d: "M24 16c5.500 0 9 2.800 9.500 6.500-3.500 1.800-6.300 1.300-9.500-1.200-3.200 2.500-6 3-9.500 1.200.500-3.700 4-6.500 9.500-6.500z" }],
      ["circle", { class: "dot", cx: 17, cy: 27.5, r: 1.7 }], ["circle", { class: "dot", cx: 31, cy: 27.5, r: 1.7 }],
      ["path", { class: "dot", d: "M22.500 31h3L24 33z" }],
      ["path", { class: "ln", d: "M24 33v1.500M24 34.500c-.700 1-2 1.100-2.800.400M24 34.500c.700 1 2 1.100 2.800.400" }]
    ]
  };
  function glyph(species, size) {
    return h("span", { class: "blob sp-" + species + (size ? " " + size : ""), title: cap(species) }, draw(GLYPHS[species] || GLYPHS.dog, "glyph"));
  }
  var LOCK = [["rect", { x: 5, y: 10.5, width: 14, height: 10, rx: 3, class: "fill" }], ["path", { d: "M8 10.500V8a4 4 0 0 1 8 0v2.500", class: "ln" }]];
  function lock() { return draw(LOCK, "lock", "0 0 24 24"); }

  // ---- the API: every call is logged on the wire
  function api(method, path, body, opts) {
    opts = opts || {};
    var seat = state.seat, headers = { Authorization: "Bearer " + (opts.key || seat.key), Accept: "application/json" };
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
    $("n-wire").textContent = state.calls;
    $("wire-empty").hidden = true;
    var refused = !out.ok, d = out.data || {};
    var curl = "curl -X " + method + " \"" + location.origin + path + "\" \\\n  -H \"Authorization: Bearer $KEY\"" +
      (rehearse ? " \\\n  -H \"Prefer: dry-run\"" : "") +
      (body !== undefined ? " \\\n  -H \"Content-Type: application/json\" \\\n  -d '" + JSON.stringify(body).replace(/'/g, "'\\''") + "'" : "");
    var shown = out.data && out.data.data && out.data.data.length > 3
      ? { data: out.data.data.slice(0, 3), "…": (out.data.data.length - 3) + " more rows" } : out.data;
    var copy = h("button", { class: "copy", type: "button", text: "Copy as curl", onclick: function () {
      if (navigator.clipboard && navigator.clipboard.writeText) {
        navigator.clipboard.writeText(curl).then(function () { toast("Copied. Put your own key in $KEY."); }, function () { toast("Select the request and copy it by hand.", true); });
      } else toast("Select the request and copy it by hand.", true);
    } });
    var item = h("li", null, h("details", { class: "call" + (refused ? " refused" : ""), open: refused || method !== "GET" },
      h("summary", null,
        h("span", { class: "verb v-" + method.toLowerCase(), text: method }),
        h("span", { class: "path", text: path }),
        h("span", { class: "status", text: out.status + " · " + ms + " ms" }),
        refused ? h("span", { class: "why" }, h("code", { text: d.code || "error" }), " " + (d.detail || ""))
          : method !== "GET" ? h("span", { class: "why dry", text: out.rehearsed ? "Ran in the database, answered, then rolled back (Prefer: dry-run)." : "Committed." }) : null),
      h("div", { class: "label" }, h("span", { text: "Request, as " + seat.login }), copy),
      h("pre", { text: curl }),
      h("div", { class: "label" }, h("span", { text: refused ? "Refusal (application/problem+json)" : "Answer" })),
      h("pre", { text: JSON.stringify(shown, null, 2) })));
    $("calls").insertBefore(item, $("calls").firstChild);
    $("wire-open").classList.remove("ping");
    void $("wire-open").offsetWidth;
    $("wire-open").classList.add("ping");
  }

  // ---- data: the same requests for everyone; the database answers each seat differently
  function rows(r) { return r.ok && r.data && r.data.data ? r.data.data : []; }
  function load() {
    $("screen").replaceChildren(h("div", { class: "loading" }, h("div", { class: "skeleton" }), h("div", { class: "skeleton" }), h("div", { class: "skeleton" })));
    return Promise.all([
      api("GET", "/" + SLUG + "/patients?limit=200&order=name"),
      api("GET", "/" + SLUG + "/drug_entries?limit=200&order=id"),
      api("GET", "/" + SLUG + "/settings"),
      api("GET", "/sales/sales_orders?limit=50&order=id"),
      api("GET", "/core/parties?limit=200", undefined, { quiet: true })
    ]).then(function (r) {
      state.patients = rows(r[0]);
      state.entries = rows(r[1]);
      state.setting = rows(r[2])[0] || null;
      state.orders = rows(r[3]).filter(function (o) { return o.state === "draft" || o.state === "sent"; });
      state.parties = {};
      rows(r[4]).forEach(function (p) { state.parties[p.id] = p.name; });
      var drugs = drugList();
      if (drugs.indexOf(state.drug) < 0) state.drug = busiest(drugs);
      badges();
    });
  }
  function drugList() {
    var seen = {}, k;
    state.entries.forEach(function (e) { seen[e.drug] = true; });
    for (k in (state.setting && state.setting.dose_limit_mg_per_kg) || {}) seen[k] = true;
    return Object.keys(seen).sort();
  }
  function busiest(drugs) {   // the drug whose page of the book has most lines: the one to open first
    return drugs.slice().sort(function (a, b) {
      return state.entries.filter(function (e) { return e.drug === b; }).length - state.entries.filter(function (e) { return e.drug === a; }).length;
    })[0] || null;
  }
  function balance(drug) {
    var last = state.entries.filter(function (e) { return e.drug === drug; }).slice(-1)[0];
    return last ? last.balance_mg : null;
  }
  function limit(drug) { var l = state.setting && state.setting.dose_limit_mg_per_kg; return l && l[drug] != null ? l[drug] : null; }
  function ownerOf(p) { return state.parties[p.party_id] || "the owner"; }
  function vetOf(p) { return state.people[p.owner_id] || "a colleague"; }
  function patient(id) { return state.patients.filter(function (x) { return String(x.id) === String(id); })[0]; }

  // the recall of a patient, worded for the desk (the dates are the database's)
  function recall(p) {
    if (p.state === "deceased") return { k: "gone", label: "Deceased", sub: nice(p.deceased_on) };
    var d = days(p.next_vaccination_on);
    if (d == null) return { k: "none", label: p.last_vaccination_on ? "No recall" : "No vaccination yet", sub: "" };
    if (d < 0) return { k: "late", label: -d + (d === -1 ? " day late" : " days late"), sub: "due " + nice(p.next_vaccination_on, true) };
    if (d === 0) return { k: "today", label: "Due today", sub: nice(p.next_vaccination_on, true) };
    if (d <= 30) return { k: "soon", label: "In " + d + (d === 1 ? " day" : " days"), sub: nice(p.next_vaccination_on, true) };
    return { k: "later", label: "Due " + nice(p.next_vaccination_on, true), sub: new Date(p.next_vaccination_on + "T00:00:00").getFullYear() + "" };
  }
  function queue() {
    return state.patients.filter(function (p) { var k = recall(p).k; return k === "late" || k === "today" || k === "soon"; })
      .sort(function (a, b) { return a.next_vaccination_on < b.next_vaccination_on ? -1 : 1; });
  }
  function badges() {
    var late = state.patients.filter(function (p) { var k = recall(p).k; return k === "late" || k === "today"; }).length;
    $("n-today").textContent = late || "";
    $("n-counter").textContent = state.orders.length || "";
  }

  // ---- an action's answer: what the database returned, or its refusal with the code, the field and the way to recover
  function answer(r, okView) {
    if (r.ok) {
      return h("div", { class: "answer ok", role: "status" },
        h("div", { class: "answer-mark", "aria-hidden": "true" }, draw([["path", { d: "M6 12.500l4 4 8-9", class: "ln" }]], "tick", "0 0 24 24")),
        h("div", null, okView(r.data),
          h("p", { class: "fine", text: r.rehearsed ? "Rehearsed: the database ran it and answered, then rolled back. Nothing was kept." : "Saved." })));
    }
    var d = r.data || {};
    return h("div", { class: "answer refused", role: "alert" },
      h("div", { class: "answer-mark", "aria-hidden": "true" }, draw([["path", { d: "M7 7l10 10M17 7L7 17", class: "ln" }]], "tick", "0 0 24 24")),
      h("div", null,
        h("b", { text: r.status === 403 ? "Not allowed for " + first(state.seat.name) : r.status === 404 ? "Not found for " + first(state.seat.name) : "The database refused" }),
        h("span", { class: "code", text: r.status + " · " + (d.code || "error") + (d.field ? " · field " + d.field : "") }),
        h("p", { text: d.detail || "" }),
        d.hint ? h("p", { class: "hint" }, h("span", { text: "How to recover " }), d.hint) : null));
  }
  function field(id, label, input, note) {
    var err = h("div", { class: "err", id: id + "-err" });
    input.id = id;
    input.setAttribute("aria-describedby", id + "-err");
    var wrap = h("div", { class: "field" }, h("label", { for: id, text: label }), input, note || null, err);
    wrap.clear = function () { wrap.classList.remove("invalid"); err.textContent = ""; input.removeAttribute("aria-invalid"); };
    wrap.fail = function (text) { wrap.classList.add("invalid"); err.textContent = text; input.setAttribute("aria-invalid", "true"); };
    return wrap;
  }
  function flag(fields, r) {
    var k;
    for (k in fields) fields[k].clear();
    if (!r.ok && r.data && r.data.field && fields[r.data.field]) fields[r.data.field].fail(r.data.detail || "Refused");
  }
  function tries(label, list) {
    return h("div", { class: "try" }, h("span", { text: label }), list.map(function (t) { return h("button", { type: "button", text: t[0], onclick: t[1] }); }));
  }
  function reveal(box) { if (box.scrollIntoView) box.scrollIntoView({ block: "nearest", behavior: window.matchMedia("(prefers-reduced-motion: reduce)").matches ? "auto" : "smooth" }); }

  // ---- forms. Every button is offered to every seat: the database says who may.
  function vaccinateForm(p, lastVaccine) {
    var uid = "v" + p.id;
    var date = h("input", { type: "date", value: today() });
    var vaccine = h("input", { type: "text", value: lastVaccine || "", placeholder: "As written on the vial", autocomplete: "off" });
    var batch = h("input", { type: "text", placeholder: "Optional", autocomplete: "off" });
    var fDate = field(uid + "-date", "Given on", date), fVac = field(uid + "-vac", "Vaccine", vaccine), fBatch = field(uid + "-batch", "Batch", batch);
    var box = h("div", { class: "answer-box" }), send = h("button", { class: "btn primary", type: "submit", text: "Record the vaccination" });
    var form = h("form", { class: "card form", novalidate: true },
      h("h3", { text: "Record a vaccination" }),
      h("p", { class: "fine", text: "The database sets the next due date from the practice's interval for a " + cap(p.species).toLowerCase() + "." }),
      h("div", { class: "two" }, fDate, fBatch), fVac,
      tries("Trip a rule", [
        ["Date it tomorrow", function () { date.value = addDays(1); }],
        ["Date it two years back", function () { date.value = addDays(-730); }],
        ["Leave the vaccine empty", function () { vaccine.value = ""; }]]),
      send, box);
    form.addEventListener("submit", function (e) {
      e.preventDefault();
      send.disabled = true;
      api("POST", "/" + SLUG + "/actions/patient_vaccinate", { patient_id: p.id, given_on: date.value || null, vaccine: vaccine.value, batch_no: batch.value || null }).then(function (r) {
        send.disabled = false;
        flag({ given_on: fDate, vaccine: fVac, batch_no: fBatch }, r);
        box.replaceChildren(answer(r, function (d) {
          return h("div", null, h("b", { text: "Next vaccination due " + nice(d.result) }), h("p", { text: p.name + "'s recall would move on, and the note that the owner was told would be cleared." }));
        }));
        reveal(box);
      });
    });
    return form;
  }

  function dispenseForm(fixed) {
    var uid = "d" + (fixed ? fixed.id : "x");
    var drugs = drugList();
    var who = fixed ? null : h("select", null, state.patients.map(function (p) {
      return h("option", { value: p.id, text: p.name + " · " + cap(p.species).toLowerCase() + (p.weight_kg != null ? " · " + Number(p.weight_kg) + " kg" : " · no weight") + (p.state === "deceased" ? " · deceased" : "") });
    }));
    var drug = h("select", null, drugs.map(function (d) { return h("option", { value: d, text: cap(d) }); }));
    if (state.drug) drug.value = fixed ? busiest(drugs) : state.drug;
    var qty = h("input", { type: "number", inputmode: "decimal", step: "any", min: "0", value: "2" });
    var ref = h("input", { type: "text", placeholder: "Why it was given", autocomplete: "off" });
    var note = h("p", { class: "note" });
    function facts() {
      var l = limit(drug.value), b = balance(drug.value), p = fixed || patient(who.value);
      note.replaceChildren(
        h("span", { text: l == null ? "No dose limit set for " + drug.value : "Practice limit " + Number(l) + " mg per kg" }),
        h("span", { text: b == null ? "Not in the register" : "Cabinet holds " + mg(b) }),
        p ? h("span", { text: p.weight_kg != null ? p.name + " weighs " + Number(p.weight_kg) + " kg" : p.name + " has no weight on file" }) : null);
    }
    drug.addEventListener("change", facts);
    if (who) who.addEventListener("change", facts);
    var fWho = who ? field(uid + "-who", "Patient", who) : null;
    var fDrug = field(uid + "-drug", "Drug", drug), fQty = field(uid + "-qty", "Quantity, mg", qty), fRef = field(uid + "-ref", "Reason", ref);
    var box = h("div", { class: "answer-box" }), send = h("button", { class: "btn primary", type: "submit", text: "Dispense" });
    function set(d, q, pick) {
      if (drugs.indexOf(d) >= 0) drug.value = d;
      qty.value = q;
      if (who && pick) { var m = state.patients.filter(pick)[0]; if (m) who.value = m.id; else toast("No such patient on " + first(state.seat.name) + "'s list."); }
      facts();
    }
    function heaviest() {
      var best = state.patients.filter(function (p) { return p.state === "active" && p.weight_kg != null; }).sort(function (a, b) { return b.weight_kg - a.weight_kg; })[0];
      return function (p) { return best && p.id === best.id; };
    }
    var presets = [
      ["40 mg of methadone", function () { set("methadone", "40", who && heaviest()); }],
      ["Fentanyl, no limit set", function () { set("fentanyl", "0.01", who && heaviest()); }]];
    if (who) presets = presets.concat([
      ["More than the cabinet holds", function () { set("buprenorphine", "0.5", heaviest()); }],
      ["A patient with no weight", function () { set("methadone", "1", function (p) { return p.state === "active" && p.weight_kg == null; }); }],
      ["A deceased patient", function () { set("methadone", "1", function (p) { return p.state === "deceased"; }); }],
      ["One that passes", function () { set("methadone", "3", heaviest()); }]]);
    else presets.push(["Nothing at all", function () { set(drug.value, "0"); }]);
    var form = h("form", { class: "card form", novalidate: true },
      h("h3", { text: "Dispense a controlled drug" }),
      h("p", { class: "fine", text: "A line goes into the register with the balance after it. The dose is checked against the weight on file." }),
      fWho, h("div", { class: "two" }, fDrug, fQty), note, fRef,
      tries("Trip a rule", presets), send, box);
    form.addEventListener("submit", function (e) {
      e.preventDefault();
      var p = fixed || patient(who.value);
      send.disabled = true;
      api("POST", "/" + SLUG + "/actions/patient_dispense", { patient_id: p ? p.id : null, drug: drug.value, quantity_mg: qty.value === "" ? null : Number(qty.value), reference: ref.value || null }).then(function (r) {
        send.disabled = false;
        flag({ quantity_mg: fQty, drug: fDrug, reference: fRef }, r);
        box.replaceChildren(answer(r, function (d) {
          var a = d.result || {};
          return h("div", null, h("b", { text: mg(a.quantity_mg) + " of " + a.drug + " to " + (p ? p.name : "the patient") }),
            h("p", { text: "A new line in the register. Balance after it: " + mg(a.balance_mg) + ". Dose: " + a.mg_per_kg + " mg per kg, limit " + a.limit_mg_per_kg + "." }));
        }));
        reveal(box);
      });
    });
    facts();
    return form;
  }

  function receiveForm() {
    var drugs = drugList();
    var drug = h("select", null, drugs.map(function (d) { return h("option", { value: d, text: cap(d) }); }));
    if (state.drug) drug.value = state.drug;
    var qty = h("input", { type: "number", inputmode: "decimal", step: "any", min: "0", value: "250" });
    var ref = h("input", { type: "text", value: "Delivery note DN-4710", autocomplete: "off" });
    var fDrug = field("r-drug", "Drug", drug), fQty = field("r-qty", "Quantity, mg", qty), fRef = field("r-ref", "Delivery note", ref);
    var box = h("div", { class: "answer-box" }), send = h("button", { class: "btn primary", type: "submit", text: "Book the receipt" });
    var form = h("form", { class: "card form", novalidate: true },
      h("h3", { text: "Book a delivery in" }),
      h("p", { class: "fine", text: "For the practice manager. Anyone may press the button; the database answers." }),
      h("div", { class: "two" }, fDrug, fQty), fRef,
      tries("Trip a rule", [
        ["No delivery note", function () { ref.value = ""; }],
        ["Nothing at all", function () { qty.value = "0"; }]]),
      send, box);
    form.addEventListener("submit", function (e) {
      e.preventDefault();
      send.disabled = true;
      api("POST", "/" + SLUG + "/actions/drug_entry_receive", { drug: drug.value, quantity_mg: qty.value === "" ? null : Number(qty.value), reference: ref.value }).then(function (r) {
        send.disabled = false;
        flag({ quantity_mg: fQty, drug: fDrug, reference: fRef }, r);
        box.replaceChildren(answer(r, function (d) {
          var a = d.result || {};
          return h("div", null, h("b", { text: mg(a.quantity_mg) + " of " + a.drug + " received" }), h("p", { text: "A new line in the register. Balance after it: " + mg(a.balance_mg) + "." }));
        }));
        reveal(box);
      });
    });
    return form;
  }

  // ---- a decision: a modal with the focus kept inside; Escape closes
  function openModal(title, body, buttons, wideBox) {
    var back = $("modal"), opener = document.activeElement;
    var box = h("div", { class: "modal" + (wideBox ? " wide" : ""), role: "dialog", "aria-modal": "true", "aria-labelledby": "m-title" },
      h("h3", { id: "m-title", text: title }), body, h("div", { class: "modal-actions" }, buttons));
    function close() { back.hidden = true; back.replaceChildren(); document.removeEventListener("keydown", key); if (opener && opener.focus) opener.focus(); }
    function key(e) {
      if (e.key === "Escape") { e.preventDefault(); close(); }
      if (e.key === "Tab") {
        var f = Array.prototype.slice.call(box.querySelectorAll("button, input, select, a[href]")).filter(function (x) { return !x.disabled; });
        var i = f.indexOf(document.activeElement);
        e.preventDefault();
        f[(i + (e.shiftKey ? f.length - 1 : 1)) % f.length].focus();
      }
    }
    back.replaceChildren(box);
    back.hidden = false;
    back.onclick = function (e) { if (e.target === back) close(); };
    document.addEventListener("keydown", key);
    var f = box.querySelector("input, select, button");
    if (f) f.focus();
    return close;
  }
  function markDeceased(p) {
    var date = h("input", { type: "date", value: today() }), fDate = field("m-date", "Date of death", date), box = h("div", { class: "answer-box" });
    var ok = h("button", { class: "btn coral", type: "button", text: "Mark deceased" }), cancel = h("button", { class: "btn", type: "button", text: "Cancel" });
    var close = openModal("Mark " + p.name + " deceased",
      h("div", null,
        h("p", { text: "After that the file takes no vaccination, no dispensing and no recall. Only the practice manager may do this; the database decides." }),
        fDate, tries("Trip a rule", [["Date it tomorrow", function () { date.value = addDays(1); }]]), box),
      [cancel, ok]);
    cancel.addEventListener("click", close);
    ok.addEventListener("click", function () {
      api("POST", "/" + SLUG + "/actions/patient_mark_deceased", { patient_id: p.id, deceased_on: date.value || null }).then(function (r) {
        flag({ deceased_on: fDate }, r);
        box.replaceChildren(answer(r, function () { return h("div", null, h("b", { text: p.name + " would be marked deceased" }), h("p", { text: "No further recall would be due." })); }));
      });
    });
  }
  function seatSheet() {
    var close;
    var list = h("div", { class: "seats", role: "radiogroup", "aria-label": "Who is at the desk" }, state.seats.map(function (s) {
      var c = state.counts[s.login];
      return h("button", { class: "seat", type: "button", role: "radio", "aria-checked": String(s === state.seat), onclick: function () { close(); signIn(s); } },
        h("span", { class: "avatar k-" + s.kind, text: first(s.name).charAt(0) }),
        h("span", { class: "seat-text" }, h("b", { text: s.name }), h("small", { text: s.description })),
        h("span", { class: "count" }, c == null ? "·" : String(c), h("small", { text: "patients" })));
    }));
    var done = h("button", { class: "btn", type: "button", text: "Stay as " + first(state.seat.name) });
    close = openModal("Who is at the desk?", h("div", null,
      h("p", { text: "The same screen and the same requests for everyone. What each person sees and may do is decided by PostgreSQL, from their role." }), list), [done], true);
    done.addEventListener("click", close);
  }
  function aboutSheet() {
    var a = state.about || {}, adds = a.adds || {};
    var done = h("button", { class: "btn primary", type: "button", text: "Back to the desk" });
    var close = openModal("What Willowbank added to SORlean", h("div", null,
      h("p", { text: "SORlean brings the parties, the products, the sales orders and the accounts. The practice's own rules are a few tables, four actions and one hook, in SQL:" }),
      h("ul", { class: "rules" }, (a.rules || []).map(function (t) { return h("li", { text: t }); })),
      adds.tables ? h("p", { class: "adds", text: adds.tables + " tables · " + adds.actions + " actions · " + adds.hooks + " hook · " + adds.roles + " roles · " + adds.assertions + " test assertions" }) : null,
      h("p", { class: "fine" }, h("a", { href: a.source || $("source").href, rel: "noopener", text: "Read the SQL" }), " · ", h("a", { href: "/showcase", text: "All examples" }), " · ", h("a", { href: "/", text: "What is SORlean" }))),
      [done], true);
    done.addEventListener("click", close);
  }

  // ---- the patient's file
  function pill(p) { var r = recall(p); return h("span", { class: "pill " + r.k }, r.label); }
  function fileOf(p, backHref) {
    var r = recall(p), timeline = h("ol", { class: "timeline" }, h("li", { class: "wait", text: "Reading the vaccinations…" }));
    var formSlot = h("div"), told = h("div", { class: "answer-box" }), direct = h("div", { class: "answer-box" });
    var noSchedule = state.setting && state.setting.recall_months && state.setting.recall_months[p.species] == null;
    var node = h("article", { class: "file sp-" + p.species + (p.state === "deceased" ? " gone" : "") },
      h("a", { class: "back", href: backHref, text: "‹ Back to the list" }),
      h("header", { class: "file-head" },
        glyph(p.species, "big"),
        h("div", { class: "file-title" },
          h("h2", { text: p.name }),
          h("p", { text: cap(p.species) + " · " + age(p.born_on) + (p.weight_kg != null ? " · " + Number(p.weight_kg) + " kg" : " · no weight on file") })),
        h("div", { class: "file-state" }, pill(p), r.sub ? h("small", { text: r.sub }) : null)),
      h("dl", { class: "facts" },
        h("div", null, h("dt", { text: "Belongs to" }), h("dd", { text: ownerOf(p) })),
        h("div", null, h("dt", { text: "Vet responsible" }), h("dd", { text: vetOf(p) })),
        h("div", null, h("dt", { text: "Microchip" }), h("dd", { class: "num", text: p.chip_no || "none" })),
        h("div", null, h("dt", { text: "Owner told of the recall" }), h("dd", { text: p.recall_noted_on ? nice(p.recall_noted_on) : "not yet" }))),
      h("section", { class: "card" },
        h("h3", { text: "Vaccinations" }),
        timeline),
      h("div", { class: "file-forms" }, formSlot, dispenseForm(p)),
      h("section", { class: "card others" },
        h("h3", { text: "Other ways in" }),
        h("div", { class: "other" },
          h("div", null, h("b", { text: "The owner has been told" }), h("p", { class: "fine", text: "A plain write to the file: recall_noted_on = today. It releases a bill held for this recall." })),
          h("button", { class: "btn", type: "button", text: "Note it (PATCH)", onclick: function () {
            api("PATCH", "/" + SLUG + "/patients/" + p.id, { recall_noted_on: today() }).then(function (a) {
              told.replaceChildren(answer(a, function (d) { return h("div", null, h("b", { text: "Noted: the owner was told on " + nice(d.recall_noted_on) }), h("p", { text: "A bill for " + ownerOf(p) + " would no longer be held for this recall." })); }));
              reveal(told);
            });
          } })), told,
        h("div", { class: "other" },
          h("div", null, h("b", { text: "Write the due date by hand" }), h("p", { class: "fine", text: "Push the recall a year on without a vaccination: next_vaccination_on, straight to the table." })),
          h("button", { class: "btn", type: "button", text: "Try it (PATCH)", onclick: function () {
            api("PATCH", "/" + SLUG + "/patients/" + p.id, { next_vaccination_on: addDays(365) }).then(function (a) {
              direct.replaceChildren(answer(a, function () { return h("div", null, h("b", { text: "The database accepted it" })); }));
              reveal(direct);
            });
          } })), direct,
        h("div", { class: "other" },
          h("div", null, h("b", { text: "Mark " + p.name + " deceased" }), h("p", { class: "fine", text: "The practice manager's decision, with the date." })),
          h("button", { class: "btn", type: "button", text: "Mark deceased…", onclick: function () { markDeceased(p); } }))));
    formSlot.replaceChildren(vaccinateForm(p, ""));
    api("GET", "/" + SLUG + "/vaccinations?patient_id=" + p.id + "&order=given_on&limit=50").then(function (a) {
      var list = rows(a), last = list[list.length - 1];
      var items = list.slice(-4).map(function (v) {
        return h("li", { class: "done" }, h("span", { class: "knot" }), h("b", { text: nice(v.given_on) }), h("span", { text: v.vaccine }),
          h("small", { text: (v.batch_no ? "batch " + v.batch_no + " · " : "") + "by " + first(state.people[v.vet_id] || "a colleague") }));
      });
      if (!items.length) items.push(h("li", { class: "empty" }, h("span", { class: "knot" }), h("b", { text: "Nothing recorded" }), h("span", { text: "No vaccination on this file yet." })));
      items.push(p.state === "deceased"
        ? h("li", { class: "next gone" }, h("span", { class: "knot" }), h("b", { text: "Deceased " + nice(p.deceased_on) }), h("span", { text: "No recall after that." }))
        : p.next_vaccination_on
          ? h("li", { class: "next " + r.k }, h("span", { class: "knot" }), h("b", { text: "Next due " + nice(p.next_vaccination_on) }), h("span", { text: r.label }),
              h("small", { text: "set by the database when the last one was recorded" }))
          : h("li", { class: "next none" }, h("span", { class: "knot" }), h("b", { text: "No date due" }),
              h("span", { text: noSchedule ? "The practice has no interval for a " + cap(p.species).toLowerCase() + "." : "Set when the first vaccination is recorded." })));
      timeline.replaceChildren.apply(timeline, items);
      if (last) formSlot.replaceChildren(vaccinateForm(p, last.vaccine));
    });
    return node;
  }
  function noFile(text) {
    return h("div", { class: "file-empty" }, glyph("cat", "big"), h("b", { text: "Choose a patient" }), h("p", { text: text }));
  }
  function row(p, base) {
    var r = recall(p);
    return h("li", null, h("a", { class: "row sp-" + p.species + (p.state === "deceased" ? " gone" : ""), href: "#/" + base + "/" + p.id },
      glyph(p.species),
      h("span", { class: "row-text" }, h("b", { text: p.name }), h("small", { text: ownerOf(p) + " · " + first(vetOf(p)) })),
      h("span", { class: "row-due" }, h("span", { class: "pill " + r.k, text: r.label }),
        p.recall_noted_on && (r.k === "late" || r.k === "today") ? h("small", { class: "told", text: "owner told " + nice(p.recall_noted_on, true) }) : r.sub ? h("small", { text: r.sub }) : null)));
  }
  function split(base, listPane, id) {
    var p = id ? patient(id) : null, filePane;
    if (id && !p) {
      filePane = h("div", { class: "file-empty" }, glyph("ferret", "big"), h("b", { text: "No such file for " + first(state.seat.name) }),
        h("p", { text: "It belongs to a colleague's list. The database does not say more." }), h("a", { class: "btn", href: "#/" + base, text: "Back to the list" }));
    } else if (p) filePane = fileOf(p, "#/" + base);
    else filePane = noFile("Their file opens here: the vaccinations, the recall, and what may be recorded.");
    return h("div", { class: "split" + (id ? " has-sel" : "") }, h("section", { class: "pane-list", "aria-label": "List" }, listPane), h("section", { class: "pane-file", "aria-label": "Patient file" }, filePane));
  }
  function mark(base, id) {
    Array.prototype.forEach.call(document.querySelectorAll(".row"), function (a) {
      if (a.getAttribute("href") === "#/" + base + "/" + id) a.setAttribute("aria-current", "true");
    });
  }

  // ---- screens
  function screenToday(id) {
    var q = queue(), late = q.filter(function (p) { return recall(p).k === "late"; }), now = q.filter(function (p) { return recall(p).k === "today"; }),
      soon = q.filter(function (p) { return recall(p).k === "soon"; });
    var hour = new Date().getHours(), hello = hour < 12 ? "Good morning" : hour < 18 ? "Good afternoon" : "Good evening";
    function group(title, list, cls) {
      return list.length ? h("section", { class: "group " + cls }, h("h3", null, title, h("span", { text: String(list.length) })), h("ul", { class: "list" }, list.map(function (p) { return row(p, "today"); }))) : null;
    }
    if (!id && wide.matches && q.length) id = q[0].id;
    var list = h("div", null,
      h("header", { class: "hello" },
        h("p", { class: "date", text: new Date().toLocaleDateString("en-GB", { weekday: "long", day: "numeric", month: "long" }) }),
        h("h1", { text: hello + ", " + first(state.seat.name) }),
        h("p", { class: "sub", text: state.patients.length ? "Recalls on " + whose() + "." : "No patient on this list." })),
      h("div", { class: "pebbles" },
        h("div", { class: "pebble late" }, h("b", { text: String(late.length) }), h("span", { text: "late" })),
        h("div", { class: "pebble today" }, h("b", { text: String(now.length) }), h("span", { text: "due today" })),
        h("div", { class: "pebble soon" }, h("b", { text: String(soon.length) }), h("span", { text: "next 30 days" }))),
      q.length ? [group("Late: ring the owner", late, "late"), group("Due today", now, "today"), group("Coming up", soon, "soon")]
        : h("div", { class: "empty" }, h("b", { text: "Nobody is due" }), "No recall in the next 30 days on this list."));
    $("screen").replaceChildren(split("today", list, id));
    if (id) mark("today", id);
  }
  function whose() {
    var n = state.patients.length;
    if (state.seat.kind === "agent") return "all " + n + " files, read-only";
    return state.seat.roles.indexOf("vetclinic_manager") >= 0 ? "all " + n + " files of the practice" : first(state.seat.name) + "'s own " + n + " patients";
  }
  function screenPatients(id) {
    var kinds = {}, listBox = h("ul", { class: "list" });
    state.patients.forEach(function (p) { kinds[p.species] = (kinds[p.species] || 0) + 1; });
    function fill() {
      var q = state.q.trim().toLowerCase();
      var list = state.patients.filter(function (p) {
        return (state.species === "all" || p.species === state.species) && (!q || (p.name + " " + ownerOf(p)).toLowerCase().indexOf(q) >= 0);
      }).sort(function (a, b) { return (a.state === "deceased") - (b.state === "deceased") || (a.name < b.name ? -1 : 1); });
      listBox.replaceChildren.apply(listBox, list.length ? list.map(function (p) { return row(p, "patients"); })
        : [h("li", { class: "empty" }, h("b", { text: "No file" }), state.patients.length ? "Nothing matches." : "This person is responsible for no patient, so the database returns none.")]);
      if (id) mark("patients", id);
    }
    var search = h("input", { type: "search", id: "q", placeholder: "Animal or owner", value: state.q, autocomplete: "off", oninput: function () { state.q = search.value; fill(); } });
    var chips = h("div", { class: "chips", role: "group", "aria-label": "Species" },
      [["all", state.patients.length]].concat(Object.keys(kinds).sort().map(function (k) { return [k, kinds[k]]; })).map(function (k) {
        return h("button", { class: "chip", type: "button", "aria-pressed": String(state.species === k[0]), onclick: function () { state.species = k[0]; screenPatients(id); } },
          k[0] === "all" ? null : draw(GLYPHS[k[0]], "glyph sp-" + k[0]), k[0] === "all" ? "All" : cap(k[0]), h("span", { class: "n", text: String(k[1]) }));
      }));
    var list = h("div", null,
      h("header", { class: "hello" }, h("h1", { text: "Patients" }), h("p", { class: "sub", text: cap(whose()) + "." })),
      h("div", { class: "search" }, h("label", { for: "q", class: "sr", text: "Find a patient" }), search), chips, listBox);
    $("screen").replaceChildren(split("patients", list, id));
    fill();
  }

  function screenRegister() {
    var drugs = drugList(), lines = state.entries.filter(function (e) { return e.drug === state.drug; });
    var alter = h("div", { class: "answer-box" });
    function tamper(method) {
      var e = lines[lines.length - 1];
      if (!e) return;
      api(method, "/" + SLUG + "/drug_entries/" + e.id, method === "PATCH" ? { quantity_mg: 1 } : undefined).then(function (r) {
        alter.replaceChildren(answer(r, function () { return h("div", null, h("b", { text: "The database accepted it" })); }));
        reveal(alter);
      });
    }
    var book = h("section", { class: "book", "aria-label": "Controlled-drug register" },
      h("header", { class: "book-head" },
        h("div", null, h("h1", { text: "Controlled-drug register" }),
          h("p", { class: "sealed" }, lock(), "A bound book. Lines are written by the database's two actions; nobody changes or removes one, and it keeps the balance.")),
        h("div", { class: "drugs", role: "group", "aria-label": "Drug" }, drugs.map(function (d) {
          var b = balance(d);
          return h("button", { class: "drug", type: "button", "aria-pressed": String(d === state.drug), onclick: function () { state.drug = d; screenRegister(); } },
            h("b", { text: cap(d) }), h("span", { class: "num", text: b == null ? "none" : mg(b) }),
            h("small", { text: limit(d) == null ? "no limit set" : "limit " + Number(limit(d)) + " mg/kg" }));
        }))),
      h("div", { class: "ledger", role: "table", "aria-label": "Lines of " + (state.drug || "the register") },
        h("div", { class: "lr lh", role: "row" },
          ["When", "Entry", "In", "Out", "Balance", "By"].map(function (t, i) { return h("span", { role: "columnheader", class: "c" + i, text: t }); })),
        lines.length ? lines.map(function (e) {
          var p = e.patient_id ? patient(e.patient_id) : null, isIn = e.kind === "receipt";
          return h("div", { class: "lr " + e.kind, role: "row" },
            h("span", { class: "c0", role: "cell" }, h("b", { text: nice(e.created_at, true) }), h("small", { text: clock(e.created_at) })),
            h("span", { class: "c1", role: "cell" },
              h("b", null, isIn ? "Received" : p ? [draw(GLYPHS[p.species], "glyph mini sp-" + p.species), p.name] : "A colleague's patient"),
              h("small", { text: e.reference || (isIn ? "" : "no reason given") })),
            h("span", { class: "c2 num", role: "cell", text: isIn ? "+" + mg(e.quantity_mg) : "" }),
            h("span", { class: "c3 num", role: "cell", text: isIn ? "" : "−" + mg(e.quantity_mg) }),
            h("span", { class: "c4 num", role: "cell", text: mg(e.balance_mg) }),
            h("span", { class: "c5", role: "cell" }, first(state.people[e.recorded_by_id] || "colleague"), lock()));
        }) : h("div", { class: "empty" }, h("b", { text: "No line" }), "Nothing in the register for this seat."),
        lines.length ? h("div", { class: "lr total", role: "row" }, h("span", { class: "c0", role: "cell" }), h("span", { class: "c1", role: "cell" }, h("b", { text: "In the cabinet now" })),
          h("span", { class: "c2", role: "cell" }), h("span", { class: "c3", role: "cell" }), h("span", { class: "c4 num", role: "cell", text: mg(balance(state.drug)) }), h("span", { class: "c5", role: "cell" })) : null),
      h("div", { class: "tamper" },
        h("div", null, h("b", { text: "Try to alter the book" }), h("p", { class: "fine", text: "A plain write to the last line, as any API client could send it." })),
        h("div", { class: "tamper-btns" },
          h("button", { class: "btn", type: "button", text: "Change the last line (PATCH)", onclick: function () { tamper("PATCH"); } }),
          h("button", { class: "btn", type: "button", text: "Tear it out (DELETE)", onclick: function () { tamper("DELETE"); } }))),
      alter);
    $("screen").replaceChildren(h("div", { class: "register" }, book, h("aside", { class: "side" }, dispenseForm(null), receiveForm())));
  }

  function screenCounter() {
    var grace = state.setting ? state.setting.recall_grace_days : null;
    var tickets = state.orders.map(function (o) {
      var pets = state.patients.filter(function (p) { return p.party_id === o.party_id; }), box = h("div", { class: "answer-box" });
      return h("li", { class: "ticket" },
        h("div", { class: "ticket-top" },
          h("div", null, h("b", { text: state.parties[o.party_id] || "An owner" }), h("small", { class: "num", text: o.name + " · " + nice(o.ordered_at, true) })),
          h("div", { class: "ticket-sum num" }, money(o.gross_total), h("small", { text: money(o.net_total) + " before tax" }))),
        h("div", { class: "ticket-pets" }, pets.length ? pets.map(function (p) {
          return h("a", { class: "pet sp-" + p.species, href: "#/patients/" + p.id }, draw(GLYPHS[p.species], "glyph mini sp-" + p.species), p.name, pill(p));
        }) : h("span", { class: "fine", text: "Their animals are on a colleague's list." })),
        h("button", { class: "btn primary", type: "button", text: "Confirm the bill", onclick: function () {
          api("POST", "/sales/actions/order_confirm", { order_id: o.id }).then(function (r) {
            box.replaceChildren(answer(r, function (d) { return h("div", null, h("b", { text: d.result + " would be confirmed" }), h("p", { text: "Every rule passed: SORlean's own, and the practice's recall check." })); }));
            reveal(box);
          });
        } }), box);
    });
    $("screen").replaceChildren(h("div", { class: "counter" },
      h("header", { class: "hello" }, h("h1", { text: "At the counter" }),
        h("p", { class: "sub", text: "Bills waiting to be confirmed. One is held while a vaccination of the owner's animal is more than " + (grace == null ? "the practice's grace of" : grace) + " days late and nobody has told them." })),
      tickets.length ? h("ul", { class: "tickets" }, tickets)
        : h("div", { class: "empty" }, h("b", { text: "No bill waiting" }), "This seat has no quotation of its own. The database returned none.")));
  }

  // ---- routing, seats, chrome
  function route() {
    var p = location.hash.replace(/^#\/?/, "").split("/"), tab = p[0] || "today";
    if (!state.seat) return;
    Array.prototype.forEach.call(document.querySelectorAll("#tabs a"), function (a) {
      if (a.dataset.tab === tab) a.setAttribute("aria-current", "page"); else a.removeAttribute("aria-current");
    });
    if (tab === "patients") screenPatients(p[1]);
    else if (tab === "register") screenRegister();
    else if (tab === "counter") screenCounter();
    else screenToday(p[1]);
    if (!wide.matches) window.scrollTo(0, 0);
  }
  function roleName(seat) {
    return seat.kind === "agent" ? "AI agent, read-only" : seat.roles.indexOf("vetclinic_manager") >= 0 ? "Practice manager" : seat.roles.indexOf("vetclinic_vet") >= 0 ? "Vet" : "Reception";
  }
  function signIn(seat) {
    state.seat = seat; state.species = "all"; state.q = "";
    $("who-name").textContent = first(seat.name);
    $("who-role").textContent = roleName(seat);
    $("who-avatar").textContent = first(seat.name).charAt(0);
    $("who-avatar").className = "avatar k-" + seat.kind;
    $("may").replaceChildren(h("b", { text: seat.name + " is at the desk. " }), seat.description + " ", h("span", { text: "Signed in as " + seat.login + "." }));
    load().then(route);
  }
  function wireOpen(open) {
    $("wire").hidden = !open; $("veil").hidden = !open;
    document.body.classList.toggle("wire-on", open);
    if (open) $("wire-close").focus(); else $("wire-open").focus();
  }
  function start() {
    $("seat-open").addEventListener("click", function () { if (state.seat) seatSheet(); });
    $("about-open").addEventListener("click", aboutSheet);
    $("wire-open").addEventListener("click", function () { wireOpen(true); });
    $("wire-close").addEventListener("click", function () { wireOpen(false); });
    $("veil").addEventListener("click", function () { wireOpen(false); });
    document.addEventListener("keydown", function (e) { if (e.key === "Escape" && !$("wire").hidden && $("modal").hidden) wireOpen(false); });
    window.addEventListener("hashchange", route);
    wide.addEventListener("change", route);

    fetch("/heads/index.json").then(function (r) { return r.json(); }).then(function (all) {
      state.about = all.filter(function (e) { return e.slug === SLUG; })[0] || null;
      if (state.about && state.about.source) $("source").href = state.about.source;
    }).catch(function () { /* the footer keeps its static link */ });

    fetch("/demo/users?showcase=" + SLUG).then(function (r) { if (!r.ok) throw new Error("no seats"); return r.json(); }).then(function (seats) {
      if (!seats.length) throw new Error("no seats");
      state.seats = seats;
      // one number and one name per person: the same request, answered differently by the database
      return Promise.all(seats.map(function (s) {
        return Promise.all([
          fetch("/me", { headers: { Authorization: "Bearer " + s.key, Accept: "application/json" } }).then(function (r) { return r.json(); }),
          fetch("/" + SLUG + "/patients?limit=200&fields=id", { headers: { Authorization: "Bearer " + s.key, Accept: "application/json" } }).then(function (r) { return r.json(); })
        ]).then(function (r) {
          if (r[0] && r[0].user) state.people[r[0].user.id] = s.name;
          state.counts[s.login] = r[1] && r[1].data ? r[1].data.length : 0;
        }).catch(function () { /* the seat still works without its count */ });
      })).then(function () { signIn(seats[0]); });
    }).catch(function () {
      $("who-name").textContent = "No seat";
      $("screen").replaceChildren(h("div", { class: "empty" }, h("b", { text: "No demo seats here" }),
        "This front end signs in with the demo seats of a SORlean showcase. On your own installation it would take your key."));
    });
  }
  start();
})();
