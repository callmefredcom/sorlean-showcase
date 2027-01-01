// Harbour Field Services: a technician's app on SORlean's API. This file draws screens and sends requests. It holds
// no rule: what a person sees, what an action answers and why it is refused all come from the database.
(function () {
  "use strict";
  var SLUG = "fieldservice";
  var $ = function (id) { return document.getElementById(id); };
  var state = { seats: [], seat: null, live: false, units: [], sites: {}, parties: {}, orders: [], filter: "all", calls: 0, counts: {} };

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
  function nice(date) { return date ? new Date(date + "T00:00:00").toLocaleDateString("en-GB", { day: "numeric", month: "short", year: "numeric" }) : "none"; }
  function money(n) { return "£" + Number(n).toLocaleString("en-GB", { minimumFractionDigits: 0, maximumFractionDigits: 0 }); }
  function first(name) { return String(name || "").split(" ")[0]; }
  function toast(text, refused) {
    var t = h("div", { class: "toast" + (refused ? " refused" : ""), text: text });
    $("toasts").appendChild(t);
    setTimeout(function () { t.remove(); }, 3800);
  }

  // ---- the API: every call is logged on the wire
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
    var curl = "curl -X " + method + " https://sorlean.com" + path + " \\\n  -H \"Authorization: Bearer $KEY\"" +
      (rehearse ? " \\\n  -H \"Prefer: dry-run\"" : "") +
      (body !== undefined ? " \\\n  -H \"Content-Type: application/json\" \\\n  -d '" + JSON.stringify(body) + "'" : "");
    var shown = out.data && out.data.data && out.data.data.length > 3
      ? { data: out.data.data.slice(0, 3), "…": (out.data.data.length - 3) + " more rows" } : out.data;
    var item = h("li", null, h("details", { class: "call", open: refused || method !== "GET" },
      h("summary", null,
        h("span", { class: "verb", text: method }),
        h("span", { class: "path", text: path }),
        h("span", { class: "status" + (refused ? " refused" : ""), text: out.status + " · " + ms + " ms" }),
        refused ? h("span", { class: "why" }, h("code", { text: d.code || "error" }), " " + (d.detail || ""))
          : method !== "GET" ? h("span", { class: "why dry", text: out.rehearsed ? "Ran in the database, answered, then rolled back (Prefer: dry-run)." : "Committed." }) : null),
      h("div", { class: "label", text: "Request, as " + state.seat.login }),
      h("pre", { text: curl }),
      h("div", { class: "label", text: refused ? "Refusal (application/problem+json)" : "Answer" }),
      h("pre", { text: JSON.stringify(shown, null, 2) })));
    $("calls").insertBefore(item, $("calls").firstChild);
  }

  // ---- data
  function load() {
    $("screen").replaceChildren(h("div", { class: "h" }, h("h2", { text: "Loading" })), h("div", { class: "skeleton" }), h("div", { class: "skeleton", style: "margin-top:8px" }));
    return Promise.all([
      api("GET", "/" + SLUG + "/units?limit=200"),
      api("GET", "/" + SLUG + "/sites?limit=200"),
      api("GET", "/sales/sales_orders?limit=50"),
      api("GET", "/core/parties?limit=200", undefined, { quiet: true })
    ]).then(function (r) {
      state.units = r[0].ok ? r[0].data.data : [];
      state.sites = {};
      (r[1].ok ? r[1].data.data : []).forEach(function (s) { state.sites[s.id] = s; });
      state.orders = r[2].ok ? r[2].data.data.filter(function (o) { return o.state === "draft" || o.state === "sent"; }) : [];
      state.parties = {};
      (r[3].ok ? r[3].data.data : []).forEach(function (p) { state.parties[p.id] = p.name; });
      badges();
    });
  }
  function bucket(u) {
    if (u.state === "retired") return "off";
    var d = days(u.next_check_on);
    return d == null ? "ok" : d < 0 ? "over" : d <= 30 ? "soon" : "ok";
  }
  function badges() {
    var over = state.units.filter(function (u) { return bucket(u) === "over"; }).length;
    $("n-due").textContent = over || "";
    $("n-due").className = "tab-n" + (over ? " alert" : "");
    $("n-quotes").textContent = state.orders.length || "";
  }
  function siteOf(u) { return state.sites[u.site_id] || {}; }
  function customerOf(site) { return state.parties[site.party_id] || "Customer"; }

  // ---- screens
  function dueText(u) {
    if (u.state === "retired") return { big: "Retired", small: "no checks due", cls: "" };
    var d = days(u.next_check_on);
    if (d == null) return { big: "Not set", small: "no check yet", cls: "" };
    if (d < 0) return { big: -d + " d late", small: nice(u.next_check_on), cls: "over-t" };
    if (d === 0) return { big: "Today", small: nice(u.next_check_on), cls: "soon-t" };
    if (d <= 30) return { big: "In " + d + " d", small: nice(u.next_check_on), cls: "soon-t" };
    return { big: d > 90 ? Math.round(d / 30) + " mo" : d + " d", small: nice(u.next_check_on), cls: "" };
  }
  function unitRow(u) {
    var s = siteOf(u), t = dueText(u);
    return h("li", null, h("a", { class: "row", href: "#/unit/" + u.id },
      h("span", { class: "flag " + bucket(u) }),
      h("span", { class: "t", text: (u.model || "Unit") + (u.state === "leaking" ? " · leaking" : "") }),
      h("span", { class: "s" }, h("span", { class: "mono", text: u.serial_no }), " · " + (s.name || "site")),
      h("span", { class: "r " + t.cls }, t.big, h("small", { text: t.small }))));
  }
  function screenDue() {
    var by = { all: state.units.filter(function (u) { return u.state !== "retired"; }) };
    ["over", "soon", "ok", "off"].forEach(function (k) { by[k] = state.units.filter(function (u) { return bucket(u) === k; }); });
    var labels = [["all", "Active"], ["over", "Overdue"], ["soon", "Next 30 days"], ["ok", "Later"], ["off", "Retired"]];
    var rows = (by[state.filter] || by.all).slice().sort(function (a, b) { return (a.next_check_on || "9999") < (b.next_check_on || "9999") ? -1 : 1; });
    var who = state.seat.kind === "agent" ? "the whole register, read-only" : state.seat.roles.indexOf("fieldservice_manager") >= 0 ? "every technician's units" : first(state.seat.name) + "'s units only";
    $("screen").replaceChildren(
      h("div", { class: "h" }, h("h2", { text: "Leak checks" }), h("small", { text: state.units.length + " units · " + who })),
      h("div", { class: "chips", role: "group", "aria-label": "Filter" }, labels.map(function (l) {
        return h("button", { class: "chip", type: "button", "aria-pressed": String(state.filter === l[0]), onclick: function () { state.filter = l[0]; screenDue(); } },
          l[1], h("span", { class: "n", text: String(by[l[0]].length) }));
      })),
      rows.length ? h("ul", { class: "list" }, rows.map(unitRow))
        : h("div", { class: "empty" }, h("b", { text: "Nothing here" }), state.units.length ? "No unit in this group." : "This person is responsible for no unit, so the database returns none."));
  }

  function screenSites() {
    var list = Object.keys(state.sites).map(function (k) { return state.sites[k]; }).sort(function (a, b) { return customerOf(a) < customerOf(b) ? -1 : 1; });
    $("screen").replaceChildren(
      h("div", { class: "h" }, h("h2", { text: "Sites" }), h("small", { text: list.length + " sites" })),
      list.length ? h("ul", { class: "list" }, list.map(function (s) {
        var n = state.units.filter(function (u) { return u.site_id === s.id; }).length;
        return h("li", null, h("div", { class: "row" },
          h("span", { class: "flag " + (s.access_notes ? "ok" : "soon") }),
          h("span", { class: "t", text: s.name }),
          h("span", { class: "s", text: customerOf(s) + " · " + (s.address || "") }),
          h("span", { class: "r" }, String(n), h("small", { text: n === 1 ? "unit" : "units" })),
          h("span", { class: "s", style: "grid-column:2 / -1;white-space:normal" }, s.access_notes ? s.access_notes : h("span", { class: "tag warn", text: "no access notes" }))));
      })) : h("div", { class: "empty" }, h("b", { text: "No site" }), "Nothing to show for this person."));
  }

  function screenQuotes() {
    var box = h("div", { id: "quote-answer" });
    $("screen").replaceChildren(
      h("div", { class: "h" }, h("h2", { text: "Quotations" }), h("small", { text: "held over £5,000 without site access notes" })),
      state.orders.length ? h("ul", { class: "list" }, state.orders.map(function (o) {
        return h("li", null, h("button", { class: "row quote", type: "button", onclick: function () { confirmQuote(o, box); } },
          h("span", { class: "flag " + (Number(o.net_total) > 5000 ? "soon" : "ok") }),
          h("span", { class: "t", text: state.parties[o.party_id] || "Customer" }),
          h("span", { class: "s" }, h("span", { class: "mono", text: o.name }), " · tap to confirm"),
          h("span", { class: "r" }, money(o.net_total), h("small", { text: "before tax" }))));
      })) : h("div", { class: "empty" }, h("b", { text: "No quotation" }), "A technician only sees the quotations they own, and these belong to the service manager. The database returned none."),
      box);
  }
  function confirmQuote(o, box) {
    api("POST", "/sales/actions/order_confirm", { order_id: o.id }).then(function (r) {
      box.replaceChildren(answer(r, function () { return h("div", null, h("b", { text: o.name + " would be confirmed" }), h("p", { text: "Every rule passed, this company's own included." })); }));
      box.scrollIntoView({ block: "nearest", behavior: "smooth" });
    });
  }

  // an action's answer: what it returned, or the refusal with its code and the way to recover
  function answer(r, okView) {
    if (r.ok) {
      return h("div", { class: "answer ok" }, okView(r.data), h("p", { class: "hint", text: r.rehearsed ? "Rehearsed: the database ran it, then rolled back. Nothing was saved." : "Saved." }));
    }
    var d = r.data || {};
    return h("div", { class: "answer refused" },
      h("b", { text: r.status === 403 ? "Not allowed" : r.status === 404 ? "Not found for you" : "Refused" }),
      h("span", { class: "code", text: r.status + " " + (d.code || "") + (d.field ? " · field " + d.field : "") }),
      h("p", { text: d.detail || "" }),
      d.hint ? h("p", { class: "hint", text: d.hint }) : null);
  }

  function screenUnit(id) {
    var u = state.units.filter(function (x) { return String(x.id) === String(id); })[0];
    if (!u) {
      $("screen").replaceChildren(h("a", { class: "back", href: "#/due", text: "‹ Units" }),
        h("div", { class: "empty" }, h("b", { text: "No such unit for you" }), "It exists for someone else. The database does not say more."));
      return;
    }
    var s = siteOf(u), t = dueText(u), form = checkForm(u), history = h("ul", { class: "history" }, h("li", null, "Loading…"));
    var manager = state.seat.roles.indexOf("fieldservice_manager") >= 0;
    $("screen").replaceChildren(
      h("a", { class: "back", href: "#/due", text: "‹ Units" }),
      h("div", { class: "unit-head" },
        h("h2", { text: u.model || "Unit" }),
        h("p", null, h("span", { class: "mono", text: u.serial_no }), " · " + (s.name || "") + " · " + customerOf(s))),
      h("div", { class: "facts" },
        h("div", { class: "fact" }, h("span", { text: "Refrigerant" }), h("b", { text: u.refrigerant })),
        h("div", { class: "fact" }, h("span", { text: "Charge" }), h("b", { text: Number(u.charge_kg) + " kg" })),
        h("div", { class: "fact" }, h("span", { text: "Last check" }), h("b", { text: nice(u.last_check_on) })),
        h("div", { class: "fact" }, h("span", { text: "Next due" }), h("b", { class: t.cls, text: u.state === "retired" ? "Retired" : nice(u.next_check_on) }))),
      h("div", { class: "note" + (s.access_notes ? "" : " missing") }, s.access_notes ? [h("b", { text: "Access: " }), s.access_notes] : "No access notes for this site yet."),
      h("div", { class: "sec", text: "Record a leak check" }),
      form,
      h("div", { class: "sec", text: "Other ways in" }),
      h("button", { class: "btn quiet", type: "button", onclick: function () { directWrite(u); } }, "Write the state directly (PATCH)"),
      h("button", { class: "btn quiet", type: "button", onclick: function () { retire(u); } }, manager ? "Retire this unit" : "Retire this unit (manager only)"),
      h("div", { class: "sec", text: "History" }),
      history);
    api("GET", "/" + SLUG + "/leak_checks?unit_id=" + u.id + "&limit=20").then(function (r) {
      var rows = (r.ok ? r.data.data : []).sort(function (a, b) { return a.checked_on < b.checked_on ? 1 : -1; });
      history.replaceChildren.apply(history, rows.length ? rows.map(function (c) {
        return h("li", null,
          h("span", { class: "d", text: nice(c.checked_on) }),
          h("span", null, h("span", { class: "tag " + (c.result === "tight" ? "ok" : "bad"), text: c.result === "tight" ? "tight" : "leak found" }),
            Number(c.topped_up_kg) ? " +" + Number(c.topped_up_kg) + " kg" : ""),
          c.notes ? h("p", { text: c.notes }) : null);
      }) : [h("li", null, "No check recorded.")]);
    });
  }

  function checkForm(u) {
    var result = "tight";
    var date = h("input", { type: "date", id: "f-date", value: today() });
    var kg = h("input", { type: "number", id: "f-kg", inputmode: "decimal", min: "0", step: "0.1", value: "0" });
    var notes = h("textarea", { id: "f-notes", placeholder: "What you found and did" });
    var box = h("div"), errDate = h("div", { class: "err" }), errKg = h("div", { class: "err" });
    var fDate = h("div", { class: "field" }, h("label", { for: "f-date", text: "Date of the check" }), date, errDate);
    var fKg = h("div", { class: "field" }, h("label", { for: "f-kg", text: "Topped up, kg" }), kg, errKg);
    var bTight = h("button", { type: "button", "data-v": "tight", "aria-pressed": "true", text: "Tight" });
    var bLeak = h("button", { type: "button", "data-v": "leak_found", "aria-pressed": "false", text: "Leak found" });
    function pick(v) { result = v; bTight.setAttribute("aria-pressed", String(v === "tight")); bLeak.setAttribute("aria-pressed", String(v === "leak_found")); }
    bTight.addEventListener("click", function () { pick("tight"); });
    bLeak.addEventListener("click", function () { pick("leak_found"); });
    var send = h("button", { class: "btn primary", type: "submit", text: "Record check" });
    var form = h("form", { class: "check", novalidate: true },
      h("div", { class: "field" }, h("span", { class: "lab", text: "Result" }), h("div", { class: "toggle" }, bTight, bLeak)),
      h("div", { class: "two" }, fDate, fKg),
      h("div", { class: "field" }, h("label", { for: "f-notes", text: "Notes" }), notes),
      h("div", { class: "try" }, h("span", { text: "Trip a rule" }),
        h("button", { type: "button", text: "Date it tomorrow", onclick: function () { date.value = addDays(1); } }),
        h("button", { type: "button", text: "Top up 500 kg", onclick: function () { kg.value = "500"; } }),
        h("button", { type: "button", text: "Date it last year", onclick: function () { date.value = addDays(-400); } })),
      send, box);
    form.addEventListener("submit", function (e) {
      e.preventDefault();
      fDate.classList.remove("invalid"); fKg.classList.remove("invalid"); errDate.textContent = ""; errKg.textContent = "";
      send.disabled = true;
      api("POST", "/" + SLUG + "/actions/unit_check", { unit_id: u.id, checked_on: date.value, result: result, topped_up_kg: Number(kg.value || 0), notes: notes.value || null })
        .then(function (r) {
          send.disabled = false;
          box.replaceChildren(answer(r, function (d) {
            return h("div", null, h("b", { text: "Next check due " + nice(d.result) }),
              h("p", { text: result === "leak_found" ? "A leak: the unit is marked leaking and is due again in a month." : Number(u.charge_kg) >= 50 ? "Tight, and 50 kg or more: due again in 6 months." : "Tight: due again in 12 months." }));
          }));
          if (!r.ok && r.data && r.data.field === "checked_on") { fDate.classList.add("invalid"); errDate.textContent = r.data.detail; }
          if (!r.ok && r.data && r.data.field === "topped_up_kg") { fKg.classList.add("invalid"); errKg.textContent = r.data.detail; }
          box.scrollIntoView({ block: "nearest", behavior: "smooth" });
        });
    });
    return form;
  }

  function directWrite(u) {
    api("PATCH", "/" + SLUG + "/units/" + u.id, { state: "retired" }).then(function (r) {
      if (r.ok) toast("The database accepted it (rehearsed).");
      else toast((r.data.code || "refused") + ": " + (r.data.detail || ""), true);
    });
  }

  // the decision to retire takes a reason: a modal, focus kept inside, Escape closes
  function retire(u) {
    var back = $("modal"), opener = document.activeElement;
    var reason = h("input", { type: "text", id: "m-reason", placeholder: "Replaced, decommissioned, contract ended" });
    var box = h("div");
    var ok = h("button", { class: "btn primary", type: "button", text: "Retire" }), cancel = h("button", { class: "btn", type: "button", text: "Cancel" });
    function close() { back.hidden = true; back.replaceChildren(); document.removeEventListener("keydown", key); if (opener) opener.focus(); }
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
      api("POST", "/" + SLUG + "/actions/unit_retire", { unit_id: u.id, reason: reason.value }).then(function (r) {
        box.replaceChildren(answer(r, function () { return h("div", null, h("b", { text: u.serial_no + " would be retired" }), h("p", { text: "No further check would be due." })); }));
      });
    });
    back.replaceChildren(h("div", { class: "modal", role: "dialog", "aria-modal": "true", "aria-labelledby": "m-title" },
      h("h3", { id: "m-title", text: "Retire " + u.serial_no }),
      h("p", { text: "A retired unit takes no more checks. Only the service manager may do this; the database decides." }),
      h("div", { class: "field" }, h("label", { for: "m-reason", text: "Reason" }), reason),
      box,
      h("div", { class: "two" }, cancel, ok)));
    back.hidden = false;
    back.onclick = function (e) { if (e.target === back) close(); };
    document.addEventListener("keydown", key);
    reason.focus();
  }

  // ---- routing, seats, chrome
  function route() {
    var p = location.hash.replace(/^#\/?/, "").split("/"), tab = p[0] || "due";
    Array.prototype.forEach.call(document.querySelectorAll("#tabs a"), function (a) {
      if (a.dataset.tab === (tab === "unit" ? "due" : tab)) a.setAttribute("aria-current", "page"); else a.removeAttribute("aria-current");
    });
    if (tab === "unit") screenUnit(p[1]);
    else if (tab === "sites") screenSites();
    else if (tab === "quotes") screenQuotes();
    else screenDue();
    $("screen").scrollTop = 0;
  }
  function drawSeats() {
    $("seats").replaceChildren.apply($("seats"), state.seats.map(function (s) {
      var c = state.counts[s.login];
      return h("button", { class: "seat", type: "button", role: "radio", "aria-checked": String(s === state.seat), onclick: function () { signIn(s); } },
        h("b", { text: s.name }),
        h("small", { text: s.description }),
        h("span", { class: "count" }, c == null ? "·" : String(c), h("span", { text: "units" })));
    }));
  }
  function signIn(seat) {
    state.seat = seat; state.filter = "all";
    $("bar-user").textContent = first(seat.name) + (seat.kind === "agent" ? " · agent" : "");
    drawSeats();
    $("story").classList.remove("open");
    api("GET", "/me").then(function (r) {
      state.live = !(r.ok && r.data.showroom);
      return load();
    }).then(route);
  }
  function countSeats() {   // one number per person: the same request, answered differently by the database
    state.seats.forEach(function (s) {
      api("GET", "/" + SLUG + "/units?limit=200", undefined, { key: s.key, quiet: true }).then(function (r) {
        state.counts[s.login] = r.ok ? r.data.data.length : 0;
        drawSeats();
      });
    });
  }
  function start() {
    $("theme").addEventListener("click", function () {
      var t = document.documentElement.getAttribute("data-theme") === "day" ? "night" : "day";
      document.documentElement.setAttribute("data-theme", t);
      try { localStorage.setItem("harbour.theme", t); } catch (e) { /* not kept */ }
    });
    $("story-open").addEventListener("click", function () { $("story").classList.add("open"); });
    $("wire-open").addEventListener("click", function () { $("wire").classList.add("open"); });
    $("wire-close").addEventListener("click", function () { $("wire").classList.remove("open"); });
    $("story").appendChild(h("button", { class: "icon story-close", type: "button", "aria-label": "Close", text: "×", onclick: function () { $("story").classList.remove("open"); } }));
    window.addEventListener("hashchange", route);

    fetch("/heads/index.json").then(function (r) { return r.json(); }).then(function (all) {
      var me = all.filter(function (e) { return e.slug === SLUG; })[0];
      if (!me) return;
      $("rules").replaceChildren.apply($("rules"), (me.rules || []).map(function (t) { return h("li", { text: t }); }));
      var a = me.adds || {};
      $("adds").textContent = a.tables + " tables · " + a.actions + " actions · " + a.hooks + " hook · " + a.assertions + " test assertions";
      if (me.source) $("source").href = me.source;
    }).catch(function () { /* the story keeps its static text */ });

    fetch("/demo/users?showcase=" + SLUG).then(function (r) { if (!r.ok) throw new Error("no seats"); return r.json(); }).then(function (seats) {
      if (!seats.length) throw new Error("no seats");
      state.seats = seats;
      countSeats();
      signIn(seats.filter(function (s) { return /tom$/.test(s.login); })[0] || seats[0]);
    }).catch(function () {
      $("screen").replaceChildren(h("div", { class: "empty" }, h("b", { text: "No demo seats here" }),
        "This front end signs in with the demo seats of a SORlean showcase. On your own installation it would take your key."));
    });
  }
  start();
})();
