// Kiln & Cherry Coffee Roasters: the roastery order desk on SORlean's API. This file draws the desk and sends
// requests. It holds no rule: what a person sees, what an action answers and why it is refused all come from the
// database. Dates are compared with today only to word a label.
(function () {
  "use strict";
  var SLUG = "roastery";
  var $ = function (id) { return document.getElementById(id); };
  var state = { seats: [], seat: null, lots: [], batches: [], setting: null, orders: [], lines: [], products: {}, variants: {}, parties: {},
    people: {}, counts: {}, calls: 0, filter: "all", lotId: null, batchId: null, traceId: null };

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
  function days(date) { return date ? Math.round((new Date(date + "T00:00:00") - new Date(today() + "T00:00:00")) / 86400000) : null; }
  function nice(date) { return date ? new Date(date + "T00:00:00").toLocaleDateString("en-GB", { day: "numeric", month: "short" }) : "none"; }
  function num(n) { return String(Math.round(Number(n) * 10) / 10); }
  function kg(n) { return num(n) + " kg"; }
  function money(n) { return "€" + Number(n).toLocaleString("en-GB", { minimumFractionDigits: 0, maximumFractionDigits: 0 }); }
  function first(name) { return String(name || "").split(" ")[0]; }
  function byId(list, id) { return list.filter(function (x) { return String(x.id) === String(id); })[0]; }
  function toast(text, refused) {
    var t = h("div", { class: "toast" + (refused ? " refused" : ""), role: "status", text: text });
    $("toasts").appendChild(t);
    setTimeout(function () { t.remove(); }, 4200);
  }
  function copy(text) {
    var done = function () { toast("Copied to the clipboard."); };
    if (navigator.clipboard && navigator.clipboard.writeText) {
      navigator.clipboard.writeText(text).then(done, function () { toast("The browser kept the clipboard closed.", true); });
    } else {
      var ta = h("textarea", { class: "offscreen" }); ta.value = text; document.body.appendChild(ta); ta.select();
      try { document.execCommand("copy"); done(); } catch (e) { toast("The browser kept the clipboard closed.", true); }
      ta.remove();
    }
  }

  // ---- the API: every call is printed on the wire
  function api(method, path, body, opts) {
    opts = opts || {};
    var headers = { Authorization: "Bearer " + (opts.key || state.seat.key), Accept: "application/json" };
    if (body !== undefined) headers["Content-Type"] = "application/json";
    var rehearse = method !== "GET";
    if (rehearse) headers.Prefer = "dry-run";
    var t0 = performance.now();
    return fetch(path, { method: method, headers: headers, body: body === undefined ? undefined : JSON.stringify(body) }).then(function (res) {
      return res.text().then(function (text) {
        var data = null;
        try { data = text ? JSON.parse(text) : null; } catch (e) { data = { detail: text.slice(0, 300) }; }
        var out = { ok: res.ok, status: res.status, data: data, rehearsed: res.headers.get("Preference-Applied") === "dry-run" };
        if (!opts.quiet) logCall(method, path, body, out, Math.round(performance.now() - t0), rehearse);
        return out;
      });
    });
  }
  function logCall(method, path, body, out, ms, rehearse) {
    state.calls += 1;
    $("n-wire").textContent = state.calls;
    $("wire-empty").hidden = true;
    var refused = !out.ok, d = out.data || {};
    var curl = "curl -X " + method + " " + location.origin + path + " \\\n  -H \"Authorization: Bearer $KEY\"" +
      (rehearse ? " \\\n  -H \"Prefer: dry-run\"" : "") +
      (body !== undefined ? " \\\n  -H \"Content-Type: application/json\" \\\n  -d '" + JSON.stringify(body) + "'" : "");
    var shown = out.data && out.data.data && out.data.data.length > 2
      ? { data: out.data.data.slice(0, 2), "…": (out.data.data.length - 2) + " more rows" } : out.data;
    var item = h("li", { class: "call" + (refused ? " refused" : "") + (method !== "GET" ? " write" : "") }, h("details", { open: refused || method !== "GET" },
      h("summary", null,
        h("span", { class: "verb", text: method }),
        h("span", { class: "path", text: path }),
        h("span", { class: "status", text: out.status + " · " + ms + " ms" })),
      refused ? h("p", { class: "why" }, h("code", { text: d.code || "error" }), " " + (d.detail || ""))
        : method !== "GET" ? h("p", { class: "why dry", text: out.rehearsed ? "Ran in the database, answered, then rolled back." : "Committed." }) : null,
      h("div", { class: "call-label" }, "Request, as " + state.seat.login,
        h("button", { class: "copy", type: "button", text: "Copy curl", onclick: function () { copy(curl); } })),
      h("pre", { text: curl }),
      h("div", { class: "call-label", text: refused ? "Refusal (application/problem+json)" : "Answer" }),
      h("pre", { text: JSON.stringify(shown, null, 2) })));
    $("calls").insertBefore(item, $("calls").firstChild);
  }

  // ---- data
  function rows(r) { return r.ok && r.data && r.data.data ? r.data.data : []; }
  function load() {
    $("screen").replaceChildren(h("div", { class: "loading" }, h("span", { class: "label", text: "Weighing in" }), h("div", { class: "skeleton" }), h("div", { class: "skeleton" })));
    return Promise.all([
      api("GET", "/" + SLUG + "/green_lots?limit=200"),
      api("GET", "/" + SLUG + "/roast_batches?limit=200"),
      api("GET", "/" + SLUG + "/settings"),
      api("GET", "/sales/sales_orders?limit=200"),
      api("GET", "/sales/sales_order_lines?limit=200"),
      api("GET", "/catalog/products?limit=200", undefined, { quiet: true }),
      api("GET", "/catalog/variants?limit=200", undefined, { quiet: true }),
      api("GET", "/core/parties?limit=200", undefined, { quiet: true })
    ]).then(function (r) {
      state.lots = rows(r[0]).sort(function (a, b) { return a.arrived_on < b.arrived_on ? -1 : 1; });
      state.batches = rows(r[1]).sort(function (a, b) { return a.roasted_on < b.roasted_on ? 1 : a.roasted_on > b.roasted_on ? -1 : b.id - a.id; });
      state.setting = rows(r[2])[0] || null;
      state.orders = rows(r[3]).filter(function (o) { return o.state === "draft" || o.state === "sent"; }).sort(function (a, b) { return a.id - b.id; });
      state.lines = rows(r[4]);
      state.products = {}; rows(r[5]).forEach(function (p) { state.products[p.id] = p; });
      state.variants = {}; rows(r[6]).forEach(function (v) { state.variants[v.id] = v; });
      state.parties = {}; rows(r[7]).forEach(function (p) { state.parties[p.id] = p.name; });
      $("n-sacks").textContent = state.lots.length || "";
      $("n-batches").textContent = state.batches.length || "";
      $("n-orders").textContent = state.orders.length || "";
    });
  }
  function productOf(variantId) { var v = state.variants[variantId]; return (v && state.products[v.product_id]) || {}; }
  function coffeeName(variantId) { return productOf(variantId).name || "Coffee"; }
  function lotOf(b) { return byId(state.lots, b.lot_id) || {}; }
  function roasterOf(b) { return state.people[b.owner_id] || "a roaster"; }
  // a word for where a batch stands, from its state and its dates
  function stage(b) {
    if (b.state === "roasted") return days(b.rested_on) > 0 ? "resting" : "tocup";
    return b.state;
  }
  var STAGES = { resting: "Resting", tocup: "To cup", rested: "Rested", released: "Released", rejected: "Rejected" };

  // an action's answer: what it returned, or the refusal with its code, its field and the way to recover
  function answer(r, okView) {
    if (r.ok) {
      return h("div", { class: "answer ok" }, h("span", { class: "stamp ok", text: "Passed" }), okView(r.data ? r.data.result : null),
        h("p", { class: "hint", text: r.rehearsed ? "Rehearsed: the database ran it and answered, then rolled back. Nothing was saved." : "Saved." }));
    }
    var d = r.data || {};
    return h("div", { class: "answer refused" },
      h("span", { class: "stamp bad", text: r.status === 403 ? "Not allowed" : r.status === 404 ? "Not yours" : "Refused" }),
      h("div", null,
        h("p", { class: "code", text: r.status + " " + (d.code || "") + (d.field ? " · field " + d.field : "") }),
        h("p", { class: "detail", text: d.detail || "The database refused." }),
        d.hint ? h("p", { class: "hint", text: d.hint }) : null));
  }
  function field(label, input, name) {
    var err = h("p", { class: "err", id: input.id + "-err" });
    input.setAttribute("aria-describedby", err.id);
    return h("div", { class: "field", "data-field": name }, h("label", { for: input.id, text: label }), input, err);
  }
  function markFields(form, r) {
    Array.prototype.forEach.call(form.querySelectorAll(".field"), function (f) { f.classList.remove("invalid"); f.querySelector(".err").textContent = ""; });
    if (r.ok || !r.data || !r.data.field) return;
    var f = form.querySelector('.field[data-field="' + r.data.field + '"]');
    if (f) { f.classList.add("invalid"); f.querySelector(".err").textContent = r.data.detail || "Refused."; }
  }
  // the bench sits beside the list on a laptop and under it on a phone: bring it into view when it is not
  function toBench() {
    var q = $("bench").getBoundingClientRect();
    if (q.top > window.innerHeight * 0.55 || q.bottom < 80) $("bench").scrollIntoView({ block: "start", behavior: "smooth" });
  }
  function head(title, small) { return h("div", { class: "head" }, h("h2", { text: title }), h("p", { text: small })); }
  function empty(title, text) { return h("div", { class: "empty" }, h("b", { text: title }), h("p", { text: text })); }
  function whoSees() {
    return state.seat.kind === "agent" ? "the whole roastery, read-only" : state.seat.roles.indexOf("roastery_manager") >= 0 ? "every roaster's work" : "what " + first(state.seat.name) + " may see";
  }

  // ---- green sacks and the roast ticket
  function sack(lot) {
    var pct = Math.max(0, Math.min(100, Math.round(Number(lot.remaining_kg) * 100 / Number(lot.received_kg))));
    var fill = h("span", { class: "gauge-fill" });
    fill.style.height = pct + "%";
    return h("li", null, h("button", { class: "sack" + (pct === 0 ? " spent" : ""), type: "button", "aria-pressed": String(String(state.lotId) === String(lot.id)),
      onclick: function () { state.lotId = lot.id; screenSacks(); toBench(); } },
      h("span", { class: "sack-body" },
        h("span", { class: "sack-code", text: lot.code }),
        h("span", { class: "sack-origin", text: lot.origin }),
        h("span", { class: "sack-producer", text: lot.producer }),
        h("span", { class: "sack-meta", text: lot.process + " · in " + nice(lot.arrived_on) })),
      h("span", { class: "gauge", role: "img", "aria-label": pct + "% of the lot is left" }, fill),
      h("span", { class: "sack-left" }, h("b", { text: num(lot.remaining_kg) }), " kg left of " + num(lot.received_kg))));
  }
  function roastForm(lot) {
    var coffees = Object.keys(state.variants).map(function (k) { return state.variants[k]; })
      .filter(function (v) { return productOf(v.id).name; })
      .sort(function (a, b) {
        var ca = state.setting && productOf(a.id).category_id === state.setting.coffee_category_id ? 0 : 1;
        var cb = state.setting && productOf(b.id).category_id === state.setting.coffee_category_id ? 0 : 1;
        return ca - cb || (productOf(a.id).name < productOf(b.id).name ? -1 : 1);
      });
    var product = h("select", { id: "f-variant" }, coffees.map(function (v) { return h("option", { value: v.id, text: productOf(v.id).name }); }));
    var green = h("input", { id: "f-green", type: "number", inputmode: "decimal", min: "0", step: "0.1", value: "20" });
    var roasted = h("input", { id: "f-roasted", type: "number", inputmode: "decimal", min: "0", step: "0.1", value: "17" });
    var profile = h("input", { id: "f-profile", type: "text", value: "Filter 206" });
    var date = h("input", { id: "f-date", type: "date", value: today() });
    var box = h("div", { class: "answer-slot" });
    var send = h("button", { class: "btn primary", type: "submit", text: "Record the roast" });
    function preset(text, fn) { return h("button", { type: "button", class: "try", text: text, onclick: function () { reset(); fn(); } }); }
    function reset() { green.value = "20"; roasted.value = "17"; date.value = today(); profile.value = "Filter 206"; product.selectedIndex = 0; }
    var form = h("form", { class: "ticket-form", novalidate: true },
      h("div", { class: "form-grid" },
        field("Roasted coffee", product, "variant_id"),
        field("Green in, kg", green, "green_kg"),
        field("Roasted out, kg", roasted, "roasted_kg"),
        field("Roast profile", profile, "profile"),
        field("Roasted on", date, "roasted_on")),
      h("div", { class: "tries" }, h("span", { class: "label", text: "Try a rule" }),
        preset("A good roast", function () {}),
        preset("Draw more than the sack holds", function () { green.value = num(Number(lot.remaining_kg) + 15); roasted.value = num((Number(lot.remaining_kg) + 15) * 0.85); }),
        preset("No weight lost", function () { roasted.value = green.value; }),
        preset("Half the weight lost", function () { roasted.value = num(Number(green.value) / 2); }),
        preset("Date it tomorrow", function () { date.value = addDays(1); }),
        preset("Roast the paper bags", function () { product.selectedIndex = product.options.length - 1; }),
        preset("Leave the profile blank", function () { profile.value = ""; })),
      send, box);
    form.addEventListener("submit", function (e) {
      e.preventDefault();
      send.disabled = true; box.replaceChildren();
      api("POST", "/" + SLUG + "/actions/lot_roast", { lot_id: lot.id, variant_id: Number(product.value), green_kg: Number(green.value || 0),
        roasted_kg: Number(roasted.value || 0), profile: profile.value, roasted_on: date.value }).then(function (r) {
        send.disabled = false;
        markFields(form, r);
        box.replaceChildren(answer(r, function (d) {
          return h("div", null, h("p", { class: "detail" }, "Batch ", h("b", { class: "mono", text: d.code }), " would be stamped: a loss of " + num(d.loss_pct) + "%."),
            h("p", { class: "hint", text: "It rests until " + nice(d.rested_on) + ", may be sold until " + nice(d.best_before_on) + ", and the sack keeps " + kg(d.lot_remaining_kg) + "." }));
        }));
        box.scrollIntoView({ block: "nearest", behavior: "smooth" });
      });
    });
    return form;
  }
  function screenSacks() {
    var lot = byId(state.lots, state.lotId) || state.lots.filter(function (l) { return Number(l.remaining_kg) > 0; })[0] || state.lots[0];
    if (lot) state.lotId = lot.id;
    var band = state.setting ? "A roast loses " + num(state.setting.min_loss_pct) + "% to " + num(state.setting.max_loss_pct) + "% of its weight here; outside that, the database calls it a weighing error." : "";
    $("screen").replaceChildren(
      head("Green sacks", state.lots.length + " lots · " + whoSees()),
      state.lots.length ? h("div", { class: "split" },
        h("ul", { class: "sacks" }, state.lots.map(sack)),
        h("section", { class: "bench", id: "bench" },
          h("div", { class: "bench-head" }, h("span", { class: "label", text: "Roast ticket" }),
            h("h3", null, "Drawing from ", h("span", { class: "mono", text: lot.code }), " · " + lot.origin + ", " + kg(lot.remaining_kg) + " left"),
            h("p", { text: band })),
          roastForm(lot)))
        : empty("No sack for you", "The database returned no lot to this person."));
  }

  // ---- the roast log: batch tickets, and the batch on the bench
  function ticket(b) {
    var st = stage(b), lot = lotOf(b), line;
    if (st === "resting") line = "Rests until " + nice(b.rested_on);
    else if (st === "tocup") line = "Cupping due since " + nice(b.rested_on);
    else if (st === "rested") line = "Cupped " + nice(b.cupped_on) + ", waits for release";
    else if (st === "released") line = kg(b.free_kg) + " free · " + (days(b.best_before_on) < 0 ? "past its freshness" : "sell by " + nice(b.best_before_on));
    else line = b.rejected_reason || "Rejected";
    return h("li", null, h("button", { class: "ticket s-" + st + (st === "released" && days(b.best_before_on) < 0 ? " stale" : ""), type: "button",
      "aria-pressed": String(String(state.batchId) === String(b.id)),
      onclick: function () { state.batchId = b.id; screenBatches(); toBench(); } },
      h("span", { class: "ticket-top" }, h("span", { class: "ticket-code", text: b.code }), h("span", { class: "stamp st-" + st, text: STAGES[st] })),
      h("span", { class: "ticket-name", text: coffeeName(b.variant_id) }),
      h("span", { class: "ticket-from", text: (lot.origin || "Lot") + " · " + b.profile }),
      h("span", { class: "ticket-rows" },
        h("span", null, h("i", { text: "Roasted" }), nice(b.roasted_on)),
        h("span", null, h("i", { text: "In → out, kg" }), num(b.green_kg) + " → " + num(b.roasted_kg)),
        h("span", null, h("i", { text: "Loss" }), num(b.loss_pct) + "%"),
        h("span", null, h("i", { text: "Cup" }), b.cupping_score == null ? "not yet" : num(b.cupping_score))),
      h("span", { class: "ticket-foot" }, h("span", { text: line }), h("span", { class: "ticket-by", text: first(roasterOf(b)) }))));
  }
  function batchBench(b) {
    var box = h("div", { class: "answer-slot" });
    var score = h("input", { id: "f-score", type: "number", inputmode: "decimal", min: "0", max: "100", step: "0.5", value: "86" });
    var notes = h("input", { id: "f-notes", type: "text", placeholder: "What was in the cup" });
    var cupBtn = h("button", { class: "btn primary", type: "submit", text: "Record the cupping" });
    var form = h("form", { class: "cup-form", novalidate: true }, field("Cupping score, out of 100", score, "score"), field("Notes", notes, "notes"), cupBtn);
    function show(r, okView) { markFields(form, r); box.replaceChildren(answer(r, okView)); box.scrollIntoView({ block: "nearest", behavior: "smooth" }); }
    form.addEventListener("submit", function (e) {
      e.preventDefault(); box.replaceChildren();
      api("POST", "/" + SLUG + "/actions/batch_cup", { batch_id: b.id, score: score.value === "" ? null : Number(score.value), notes: notes.value || null }).then(function (r) {
        show(r, function (d) {
          return h("div", null, h("p", { class: "detail" }, "Batch ", h("b", { class: "mono", text: d.code }), " would be rested, cupped at " + num(d.cupping_score) + "."),
            h("p", { class: "hint", text: "The company releases from " + num(d.min_cupping_score) + " up." }));
        });
      });
    });
    var st = stage(b), lot = lotOf(b);
    return h("section", { class: "bench", id: "bench" },
      h("div", { class: "bench-head" }, h("span", { class: "label", text: "On the bench" }),
        h("h3", null, h("span", { class: "mono", text: b.code }), " · " + coffeeName(b.variant_id)),
        h("p", { text: "Roasted " + nice(b.roasted_on) + " by " + roasterOf(b) + " from " + (lot.code || "a lot") + ". " + STAGES[st] + (b.cupping_score != null ? ", cupped at " + num(b.cupping_score) : "") +
          (b.cupping_notes ? ": " + b.cupping_notes : ".") })),
      h("div", { class: "bench-cols" },
        form,
        h("div", { class: "bench-actions" },
          h("button", { class: "btn", type: "button", text: "Release for sale", onclick: function () {
            box.replaceChildren();
            api("POST", "/" + SLUG + "/actions/batch_release", { batch_id: b.id }).then(function (r) {
              show(r, function (d) {
                return h("div", null, h("p", { class: "detail" }, "Batch ", h("b", { class: "mono", text: d.code }), " would go on the shelf: " + kg(d.free_kg) + " to sell."),
                  h("p", { class: "hint", text: "Orders may be allocated from it until " + nice(d.best_before_on) + "." }));
              });
            });
          } }),
          h("button", { class: "btn danger", type: "button", text: "Reject the batch…", onclick: function () { reject(b); } }),
          h("button", { class: "btn quiet", type: "button", text: "Stamp it released by hand (PATCH)", onclick: function () {
            api("PATCH", "/" + SLUG + "/roast_batches/" + b.id, { state: "released" }).then(function (r) {
              if (r.ok) toast("The database accepted it (rehearsed).");
              else toast((r.data.code || "refused") + ": " + (r.data.detail || "the database refused"), true);
            });
          } }),
          h("div", { class: "tries" }, h("span", { class: "label", text: "Try a rule" },
            ), h("button", { type: "button", class: "try", text: "Score it 104", onclick: function () { score.value = "104"; } })))),
      box);
  }
  // rejecting is a decision with a reason: a modal, focus kept inside, Escape closes
  function reject(b) {
    var back = $("modal"), opener = document.activeElement;
    var reason = h("input", { type: "text", id: "m-reason", placeholder: "Scorched, baked, a defect in the cup" });
    var box = h("div", { class: "answer-slot" });
    var fReason = field("Reason", reason, "reason");
    var ok = h("button", { class: "btn danger", type: "button", text: "Reject" }), cancel = h("button", { class: "btn", type: "button", text: "Cancel" });
    var dialog = h("div", { class: "modal", role: "dialog", "aria-modal": "true", "aria-labelledby": "m-title" },
      h("span", { class: "label", text: "Head roaster's call · " + b.code }),
      h("h3", { id: "m-title", text: "Reject this batch" }),
      h("p", { text: "A rejected batch is never sold. Only the head roaster may do this, with a reason; the database decides both." }),
      fReason, box, h("div", { class: "modal-buttons" }, cancel, ok));
    function close() { back.hidden = true; back.replaceChildren(); document.removeEventListener("keydown", key); if (opener && opener.focus) opener.focus(); }
    function key(e) {
      if (e.key === "Escape") close();
      if (e.key === "Tab") {
        var f = [reason, cancel, ok], i = f.indexOf(document.activeElement);
        e.preventDefault();
        f[(i + (e.shiftKey ? f.length - 1 : 1)) % f.length].focus();
      }
    }
    cancel.addEventListener("click", close);
    ok.addEventListener("click", function () {
      box.replaceChildren();
      api("POST", "/" + SLUG + "/actions/batch_reject", { batch_id: b.id, reason: reason.value }).then(function (r) {
        markFields(dialog, r);
        box.replaceChildren(answer(r, function () { return h("p", { class: "detail" }, "Batch ", h("b", { class: "mono", text: b.code }), " would be rejected and kept off every order."); }));
      });
    });
    back.replaceChildren(dialog);
    back.hidden = false;
    back.onclick = function (e) { if (e.target === back) close(); };
    document.addEventListener("keydown", key);
    reason.focus();
  }
  function screenBatches() {
    var by = { all: state.batches };
    Object.keys(STAGES).forEach(function (k) { by[k] = state.batches.filter(function (b) { return stage(b) === k; }); });
    var list = by[state.filter] || by.all, b = byId(state.batches, state.batchId);
    function pick(text, find) {
      var found = find();
      return found ? h("button", { type: "button", class: "try", text: text, onclick: function () { state.batchId = found.id; state.filter = "all"; screenBatches(); } }) : null;
    }
    var rested = by.rested.slice().sort(function (x, y) { return Number(x.cupping_score) - Number(y.cupping_score); });
    var chips = h("div", { class: "chips", role: "group", "aria-label": "Filter the tickets" }, [["all", "All"]].concat(Object.keys(STAGES).map(function (k) { return [k, STAGES[k]]; })).map(function (l) {
      return h("button", { class: "chip", type: "button", "aria-pressed": String(state.filter === l[0]), onclick: function () { state.filter = l[0]; screenBatches(); } },
        l[1], h("span", { class: "n", text: String(by[l[0]].length) }));
    }));
    var rest = state.setting ? "A batch rests " + state.setting.min_rest_days + " days, then is cupped; it is released from a score of " + num(state.setting.min_cupping_score) + "." : "";
    $("screen").replaceChildren(
      head("Roast log", state.batches.length + " batches · " + whoSees()),
      h("div", { class: "split" }, h("div", null, chips, list.length ? h("ul", { class: "tickets" }, list.map(ticket))
        : empty(state.batches.length ? "No ticket in this pile" : "No batch for you", state.batches.length ? "Pick another pile." : "A roaster reads the batches they roasted. The database returned none to this person.")),
      b ? batchBench(b) : h("section", { class: "bench idle", id: "bench" },
        h("div", { class: "bench-head" }, h("span", { class: "label", text: "On the bench" }), h("h3", { text: "Pick a ticket to cup, release or reject it" }), h("p", { text: rest })),
        h("div", { class: "tries" }, h("span", { class: "label", text: "Try a rule" }),
          pick("A batch still resting", function () { return by.resting[0]; }),
          pick("One nobody cupped yet", function () { return by.tocup[0]; }),
          pick("One that cupped too low", function () { return rested[0]; }),
          pick("One ready for the shelf", function () { return rested[rested.length - 1]; }),
          pick("One already released", function () { return by.released[0]; })))));
  }

  // ---- the order desk: quotations, and the shelf they are served from
  function slip(o) {
    var box = h("div", { class: "answer-slot" });
    var lines = state.lines.filter(function (l) { return l.order_id === o.id && l.kind === "product"; });
    var btn = h("button", { class: "btn primary", type: "button", text: "Confirm the order" });
    btn.addEventListener("click", function () {
      btn.disabled = true; box.replaceChildren();
      api("POST", "/sales/actions/order_confirm", { order_id: o.id }).then(function (r) {
        btn.disabled = false;
        box.replaceChildren(answer(r, function (name) {
          return h("div", null, h("p", { class: "detail" }, h("b", { class: "mono", text: name || o.name }), " would be confirmed."),
            h("p", { class: "hint", text: "Its coffee would be allocated from the released batches, oldest first: that is the row the trace reads." }));
        }));
        box.scrollIntoView({ block: "nearest", behavior: "smooth" });
      });
    });
    return h("li", { class: "slip" },
      h("div", { class: "slip-top" }, h("span", { class: "mono", text: o.name }), h("span", { class: "label", text: "Quotation" })),
      h("h3", { text: state.parties[o.party_id] || "A café" }),
      h("ul", { class: "slip-lines" }, lines.map(function (l) {
        return h("li", null, h("b", { text: num(l.quantity) + (productOf(l.variant_id).category_id === (state.setting || {}).coffee_category_id ? " kg" : " ×") }), " " + (l.name || coffeeName(l.variant_id)));
      })),
      h("div", { class: "slip-foot" }, h("span", { class: "slip-total" }, money(o.net_total), h("small", { text: " before tax" })), btn),
      box);
  }
  function screenOrders() {
    var shelf = state.batches.filter(function (b) { return b.state === "released" && Number(b.free_kg) > 0; })
      .sort(function (a, b) { return coffeeName(a.variant_id) < coffeeName(b.variant_id) ? -1 : coffeeName(a.variant_id) > coffeeName(b.variant_id) ? 1 : a.roasted_on < b.roasted_on ? -1 : 1; });
    var fresh = state.setting ? "Only released coffee roasted within " + state.setting.freshness_days + " days counts, and each kilogram is allocated once." : "";
    $("screen").replaceChildren(
      head("Order desk", state.orders.length + " quotations to confirm · " + whoSees()),
      h("div", { class: "desk-cols" },
        h("section", { "aria-label": "Quotations" },
          state.orders.length ? h("ul", { class: "slips" }, state.orders.map(slip))
            : empty("No quotation for you", "The quotations belong to the head roaster, and a roaster reads their own. The database returned none to this person.")),
        h("section", { class: "shelf", "aria-label": "The shelf" },
          h("span", { class: "label", text: "The shelf" }),
          h("h3", { text: "Released, not yet allocated" }),
          h("p", { class: "fine", text: fresh }),
          shelf.length ? h("ul", { class: "shelf-rows" }, shelf.map(function (b) {
            var stale = days(b.best_before_on) < 0;
            return h("li", { class: stale ? "stale" : "" },
              h("span", { class: "shelf-name" }, coffeeName(b.variant_id), h("small", { class: "mono", text: b.code })),
              h("span", { class: "shelf-kg" }, h("b", { text: num(b.free_kg) }), " kg"),
              h("span", { class: "shelf-date" + (stale ? " bad" : ""), text: stale ? "past freshness since " + nice(b.best_before_on) : "sell by " + nice(b.best_before_on) }));
          })) : h("p", { class: "fine", text: "Nothing released is visible to this person." }))));
  }

  // ---- trace a lot: sack -> batches -> cafés, drawn from the allocations
  function screenTrace() {
    var lot = byId(state.lots, state.traceId) || state.lots[0];
    if (!lot) { $("screen").replaceChildren(head("Trace a lot", whoSees()), empty("No lot for you", "The database returned no lot to this person.")); return; }
    state.traceId = lot.id;
    var holder = h("div", { class: "trace-holder" }, h("div", { class: "skeleton" }));
    $("screen").replaceChildren(
      head("Trace a lot", "Which cafés received coffee from this sack? Answered from the allocations · " + whoSees()),
      h("div", { class: "chips", role: "group", "aria-label": "Choose a lot" }, state.lots.map(function (l) {
        return h("button", { class: "chip", type: "button", "aria-pressed": String(l.id === lot.id), onclick: function () { state.traceId = l.id; screenTrace(); } },
          h("span", { class: "mono", text: l.code }), h("span", { class: "n", text: l.origin }));
      })),
      holder);
    api("GET", "/" + SLUG + "/traces?lot_id=" + lot.id + "&limit=200").then(function (r) {
      if (state.traceId !== lot.id || !holder.isConnected) return;
      var rws = rows(r), batches = state.batches.filter(function (b) { return b.lot_id === lot.id; }).sort(function (a, b) { return a.roasted_on < b.roasted_on ? -1 : 1; });
      var cafes = [], seen = {}, total = 0;
      rws.forEach(function (x) {
        total += Number(x.allocated_kg);
        if (!seen[x.party_id]) { seen[x.party_id] = { id: x.party_id, name: x.party_name || state.parties[x.party_id] || "A café", from: {} }; cafes.push(seen[x.party_id]); }
        seen[x.party_id].from[x.batch_code] = (seen[x.party_id].from[x.batch_code] || 0) + Number(x.allocated_kg);
      });
      cafes.sort(function (a, b) { return a.name < b.name ? -1 : 1; });
      var svg = document.createElementNS("http://www.w3.org/2000/svg", "svg");
      svg.setAttribute("class", "trace-lines"); svg.setAttribute("aria-hidden", "true");
      var lotNode = h("div", { class: "node node-lot", "data-node": "lot" }, h("span", { class: "mono", text: lot.code }), h("b", { text: lot.origin }), h("small", { text: lot.producer }),
        h("small", { text: kg(lot.received_kg) + " received" }));
      var diagram = h("div", { class: "trace" }, svg,
        h("div", { class: "trace-col" }, h("span", { class: "label", text: "Sack" }), lotNode),
        h("div", { class: "trace-col" }, h("span", { class: "label", text: "Batches" }), batches.length ? batches.map(function (b) {
          var st = stage(b);
          return h("div", { class: "node node-batch s-" + st, "data-node": "b" + b.code }, h("span", { class: "mono", text: b.code }), h("b", { text: coffeeName(b.variant_id) }),
            h("small", { text: nice(b.roasted_on) + " · " + num(b.green_kg) + " → " + num(b.roasted_kg) + " kg" }), h("small", { class: "node-state", text: STAGES[st] + (st === "released" ? ", " + kg(b.allocated_kg) + " allocated" : "") }));
        }) : h("p", { class: "fine", text: "No batch of this lot is visible to this person." })),
        h("div", { class: "trace-col" }, h("span", { class: "label", text: "Cafés" }), cafes.length ? cafes.map(function (c) {
          return h("div", { class: "node node-cafe", "data-node": "c" + c.id, "data-from": Object.keys(c.from).join(" ") }, h("b", { text: c.name }),
            Object.keys(c.from).map(function (code) { return h("small", null, h("span", { class: "mono", text: code }), " · " + kg(c.from[code])); }));
        }) : h("p", { class: "fine", text: "No coffee of this lot has been allocated to an order yet." })));
      holder.replaceChildren(
        h("p", { class: "trace-sum" }, h("b", { class: "mono", text: lot.code }), cafes.length
          ? " reached " + cafes.length + (cafes.length === 1 ? " café" : " cafés") + " through " + batches.length + (batches.length === 1 ? " batch: " : " batches: ") + kg(total) + " allocated."
          : " has reached no café yet."),
        diagram);
      drawTrace = function () {
        if (!diagram.isConnected) return;
        var box = diagram.getBoundingClientRect(), paths = "";
        function at(sel, side) {
          var el = diagram.querySelector('[data-node="' + sel + '"]'); if (!el) return null;
          var q = el.getBoundingClientRect();
          return { x: (side === "r" ? q.right : q.left) - box.left, y: q.top + q.height / 2 - box.top };
        }
        function link(a, b, cls) {
          if (!a || !b) return;
          var mx = (a.x + b.x) / 2;
          paths += '<path class="' + cls + '" d="M' + a.x.toFixed(1) + " " + a.y.toFixed(1) + " C" + mx.toFixed(1) + " " + a.y.toFixed(1) + " " + mx.toFixed(1) + " " + b.y.toFixed(1) + " " + b.x.toFixed(1) + " " + b.y.toFixed(1) + '"/>';
        }
        var lotBox = diagram.querySelector('[data-node="lot"]').getBoundingClientRect(), firstBatch = diagram.querySelector(".node-batch");
        var stacked = firstBatch && lotBox.bottom <= firstBatch.getBoundingClientRect().top;   // on a phone the sack sits above its batches
        batches.forEach(function (b) {
          var to = at("b" + b.code, "l");
          if (!stacked) link(at("lot", "r"), to, "green");
          else if (to) paths += '<path class="green" d="M' + (to.x - 14).toFixed(1) + " " + (lotBox.bottom - box.top).toFixed(1) + " V" + (to.y - 10).toFixed(1) + " Q" + (to.x - 14).toFixed(1) + " " + to.y.toFixed(1) + " " + to.x.toFixed(1) + " " + to.y.toFixed(1) + '"/>';
        });
        cafes.forEach(function (c) { Object.keys(c.from).forEach(function (code) { link(at("b" + code, "r"), at("c" + c.id, "l"), "roasted"); }); });
        svg.setAttribute("width", box.width); svg.setAttribute("height", box.height);
        svg.innerHTML = paths;
      };
      drawTrace();
      if (document.fonts && document.fonts.ready) document.fonts.ready.then(drawTrace);
    });
  }
  var drawTrace = function () {};

  // ---- routing, seats, chrome
  function route() {
    var p = location.hash.replace(/^#\/?/, "").split("/"), tab = p[0] || "sacks";
    Array.prototype.forEach.call(document.querySelectorAll("#tabs a"), function (a) {
      if (a.dataset.tab === tab) a.setAttribute("aria-current", "page"); else a.removeAttribute("aria-current");
    });
    if (tab === "batches") screenBatches();
    else if (tab === "orders") screenOrders();
    else if (tab === "trace") screenTrace();
    else screenSacks();
  }
  function drawSeats() {
    $("seats").replaceChildren.apply($("seats"), state.seats.map(function (s) {
      var c = state.counts[s.login];
      return h("button", { class: "tag", type: "button", role: "radio", "aria-checked": String(s === state.seat), onclick: function () { if (s !== state.seat) signIn(s); } },
        h("b", { text: first(s.name) }),
        h("small", { text: s.kind === "agent" ? "AI agent" : s.roles.indexOf("roastery_manager") >= 0 ? "Head roaster" : "Roaster" }),
        h("span", { class: "tag-n" }, c == null ? "·" : String(c), h("i", { text: c === 1 ? "batch" : "batches" })));
    }));
    if (state.seat) {
      $("whoami").replaceChildren(h("b", { text: state.seat.name }), " · " + state.seat.description + " ",
        h("span", { class: "roles" }, state.seat.roles.filter(function (r) { return /roastery|agent/.test(r); }).map(function (r) { return h("code", { text: r }); })));
    }
  }
  function signIn(seat) {
    state.seat = seat; state.filter = "all"; state.batchId = null;
    drawSeats();
    load().then(route);
  }
  function meetSeats() {   // one number per person: the same request, answered differently by the database
    state.seats.forEach(function (s) {
      api("GET", "/" + SLUG + "/roast_batches?limit=200", undefined, { key: s.key, quiet: true }).then(function (r) { state.counts[s.login] = rows(r).length; drawSeats(); });
      api("GET", "/me", undefined, { key: s.key, quiet: true }).then(function (r) {
        var id = r.ok && r.data ? (r.data.id || r.data.user_id || (r.data.user || {}).id) : null;
        if (id != null) { state.people[id] = s.name; if (state.seat && location.hash.indexOf("batches") >= 0) route(); }
      });
    });
  }
  function start() {
    function wire(open) { $("wire").classList.toggle("open", open); $("wire-open").setAttribute("aria-expanded", String(open)); }
    $("wire-open").addEventListener("click", function () { wire(!$("wire").classList.contains("open")); });
    $("wire-close").addEventListener("click", function () { wire(false); $("wire-open").focus(); });
    document.addEventListener("keydown", function (e) { if (e.key === "Escape" && $("modal").hidden) wire(false); });
    window.addEventListener("hashchange", route);
    var t;
    window.addEventListener("resize", function () { clearTimeout(t); t = setTimeout(function () { drawTrace(); }, 80); });

    fetch("/heads/index.json").then(function (r) { return r.json(); }).then(function (all) {
      var me = all.filter(function (e) { return e.slug === SLUG; })[0];
      if (!me) return;
      $("rules").replaceChildren.apply($("rules"), (me.rules || []).map(function (t) { return h("li", { text: t }); }));
      var a = me.adds || {};
      $("adds").textContent = "Added to SORlean for this business, in SQL: " + a.tables + " tables · " + a.actions + " actions · " + a.hooks + " hook · " + a.roles + " roles · " + a.assertions + " test assertions.";
      if (me.source) $("source").href = me.source;
    }).catch(function () { /* the notice keeps its static text */ });

    fetch("/demo/users?showcase=" + SLUG).then(function (r) { if (!r.ok) throw new Error("no seats"); return r.json(); }).then(function (seats) {
      if (!seats.length) throw new Error("no seats");
      state.seats = seats;
      meetSeats();
      signIn(seats[0]);
    }).catch(function () {
      $("screen").replaceChildren(empty("No demo seats here", "This desk signs in with the demo seats of a SORlean showcase. On your own installation it would take your key."));
    });
  }
  start();
})();
