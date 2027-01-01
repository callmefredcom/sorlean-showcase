// Maison Lune: a hotel's reception tablet on SORlean's API. This file draws the rack and sends requests. It holds no
// rule: which rooms and stays a person sees, what an action answers and why it is refused all come from the database.
(function () {
  "use strict";
  var SLUG = "hotel", NIGHTS = 14;
  var STEPS = ["dirty", "cleaning", "clean", "inspected"];
  var $ = function (id) { return document.getElementById(id); };
  var state = { seats: [], seat: null, me: null, rooms: [], stays: [], parties: {}, invoices: [], maxNights: null, counts: {}, staff: {}, calls: 0, loads: 0 };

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
  // the desk's day is the database's: current_date on the server, which keeps UTC
  function today() { return new Date().toISOString().slice(0, 10); }
  function addDays(date, n) { var d = new Date(date + "T00:00:00Z"); d.setUTCDate(d.getUTCDate() + n); return d.toISOString().slice(0, 10); }
  function dayOf(date) { return Math.round((new Date(date + "T00:00:00Z") - new Date(today() + "T00:00:00Z")) / 86400000); }
  function nice(date, long) {
    return date ? new Date(date + "T00:00:00Z").toLocaleDateString("en-GB", long ? { weekday: "long", day: "numeric", month: "long", timeZone: "UTC" } : { day: "numeric", month: "short", timeZone: "UTC" }) : "none";
  }
  function money(n) { return "€" + Number(n).toLocaleString("en-GB", { minimumFractionDigits: 0, maximumFractionDigits: 2 }); }
  function first(name) { return String(name || "").split(/[ ,]/)[0]; }
  function surname(name) { var p = String(name || "").split(" "); return p[p.length - 1]; }
  function words(s) { return String(s || "").replace(/_/g, " "); }
  function nights(n) { return n + (n === 1 ? " night" : " nights"); }
  function toast(text, refused) {
    var t = h("div", { class: "toast" + (refused ? " refused" : ""), text: text });
    $("toasts").appendChild(t);
    setTimeout(function () { t.remove(); }, 4200);
  }
  function guest(s) { return state.parties[s.party_id] || "Guest " + s.party_id; }
  function roomOf(s) { return state.rooms.filter(function (r) { return r.id === s.room_id; })[0] || {}; }
  function staysIn(room) { return state.stays.filter(function (s) { return s.room_id === room.id; }).sort(function (a, b) { return a.arrives_on < b.arrives_on ? -1 : 1; }); }
  function jewel(st) { return h("span", { class: "jewel j-" + st, title: words(st) }); }
  function isManager() { return state.seat.roles.indexOf("hotel_manager") >= 0; }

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
    var curl = "curl -X " + method + " '" + location.origin + path + "' \\\n  -H \"Authorization: Bearer $KEY\"" +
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
          : method !== "GET" ? h("span", { class: "why", text: out.rehearsed ? "Ran in the database, answered, then rolled back (Prefer: dry-run)." : "Committed." }) : null),
      h("div", { class: "label" }, h("span", { class: "caps", text: "Request, as " + state.seat.login }),
        h("button", { class: "copy", type: "button", text: "Copy as curl", onclick: function () { copy(curl); } })),
      h("pre", { text: curl }),
      h("div", { class: "label" }, h("span", { class: "caps", text: refused ? "Refusal · application/problem+json" : "Answer" })),
      h("pre", { text: JSON.stringify(shown, null, 2) })));
    $("calls").insertBefore(item, $("calls").firstChild);
  }
  function copy(text) {
    var done = function () { toast("Copied. Set $KEY to an API key of your own."); };
    if (navigator.clipboard && navigator.clipboard.writeText) navigator.clipboard.writeText(text).then(done, function () { toast("The browser kept the clipboard closed; select the text instead.", true); });
    else toast("The browser kept the clipboard closed; select the text instead.", true);
  }

  // an action's answer: what it returned, or the refusal with its code, its field and the way to recover
  function answer(r, okView) {
    var d = r.data || {};
    if (r.ok) {
      return h("div", { class: "answer ok", "data-status": String(r.status) },
        h("span", { class: "verdict", text: "Answered · " + r.status }),
        okView ? okView(d) : null,
        h("pre", { class: "raw", text: JSON.stringify(d.result !== undefined ? d.result : brief(d)) }),
        h("span", { class: "kept", text: r.rehearsed ? "Rehearsed: the database ran it, then rolled it back. Nothing was kept." : "Kept." }));
    }
    return h("div", { class: "answer refused", "data-code": d.code || "", "data-status": String(r.status) },
      h("span", { class: "verdict", text: (r.status === 403 ? "Not allowed" : r.status === 404 ? "Not found for you" : "Refused") + " · " + r.status }),
      h("span", { class: "code", text: (d.code || "error") + (d.field ? " · field " + d.field : "") }),
      h("span", { class: "detail", text: d.detail || "" }),
      d.hint ? h("span", { class: "hint", text: d.hint }) : null);
  }
  function brief(row) {   // a created or changed row, without its bookkeeping columns
    var out = {}, k;
    for (k in row) if (!/^(extra|created_|updated_|company_id)/.test(k)) out[k] = row[k];
    return out;
  }

  // ---- data: the same requests for every seat; the database decides what comes back
  function canRead(domain) {
    return ((state.me && state.me.permissions) || []).some(function (p) { return p.domain === domain || p.domain === "*"; });
  }
  function load() {
    var mine = ++state.loads;
    return api("GET", "/me").then(function (me) {
      state.me = me.ok ? me.data : null;
      return Promise.all([
        api("GET", "/" + SLUG + "/rooms?limit=200"),
        api("GET", "/" + SLUG + "/stays?limit=500"),
        api("GET", "/" + SLUG + "/settings"),
        canRead("accounting") ? api("GET", "/accounting/journal_entries?type=customer_invoice&state=draft&limit=50") : Promise.resolve(null),
        api("GET", "/core/parties?limit=500", undefined, { quiet: true })
      ]);
    }).then(function (r) {
      if (mine !== state.loads) return;
      state.rooms = (r[0].ok ? r[0].data.data : []).sort(function (a, b) { return a.number < b.number ? -1 : 1; });
      state.stays = r[1].ok ? r[1].data.data : [];
      state.maxNights = r[2].ok && r[2].data.data[0] ? r[2].data.data[0].max_nights : null;
      state.invoices = r[3] && r[3].ok ? r[3].data.data : null;
      state.parties = {};
      (r[4].ok ? r[4].data.data : []).forEach(function (p) { state.parties[p.id] = p.name; });
      draw();
    });
  }

  // ---- the rack
  function drawRack() {
    var t = today(), days = [], i, d, floors = {}, n = 0;
    for (i = 0; i < NIGHTS; i++) {
      d = new Date(addDays(t, i) + "T00:00:00Z");
      days.push(h("div", { class: "day" + (i === 0 ? " is-today" : "") + (d.getUTCDay() === 0 || d.getUTCDay() === 6 ? " is-rest" : "") },
        h("span", { text: d.toLocaleDateString("en-GB", { weekday: "short", timeZone: "UTC" }).slice(0, 2) }), h("b", { text: String(d.getUTCDate()) })));
    }
    var out = [h("div", { class: "rack-head" }, h("div", { class: "rk-corner caps", text: "Room" }), h("div", { class: "rk-days" }, days))];
    state.rooms.forEach(function (room) { (floors[room.floor] = floors[room.floor] || []).push(room); });
    Object.keys(floors).sort().forEach(function (f) {
      out.push(h("div", { class: "rack-floor caps", text: ["Ground floor", "First floor", "Second floor", "Third floor", "Fourth floor"][f] || "Floor " + f }));
      floors[f].forEach(function (room) {
        var track = h("div", { class: "rk-track" + (room.housekeeping_state === "out_of_order" ? " is-out" : "") });
        staysIn(room).forEach(function (s) {
          var a = dayOf(s.arrives_on) + 0.5, z = dayOf(s.departs_on) + 0.5;
          var overdue = s.state === "checked_in" && s.departs_on < t;   // still in the room tonight: the bar runs on to today
          if (overdue) z = 1;
          a = Math.max(a, 0); z = Math.min(z, NIGHTS);
          if (z - a <= 0) return;
          var late = s.state === "booked" && s.arrives_on < t;
          var bar = h("button", { class: "bar b-" + s.state + (overdue ? " is-overdue" : "") + (late ? " is-late" : ""), type: "button", "data-stay": s.id,
            "aria-label": guest(s) + ", room " + room.number + ", " + nice(s.arrives_on) + " to " + nice(s.departs_on) + ", " + words(s.state) + (overdue ? ", overdue" : "") + (late ? ", late" : ""),
            title: guest(s) + " · " + nice(s.arrives_on) + " to " + nice(s.departs_on) + " · " + words(s.state),
            onclick: function () { openStay(s); } }, s.state === "cancelled" ? null : z - a < 0.8 ? surname(guest(s)).slice(0, 1) : surname(guest(s)));
          if (z - a < 0.8) bar.classList.add("is-short");
          bar.style.left = "calc(" + (a / NIGHTS * 100) + "% + 2px)";
          bar.style.width = "calc(" + ((z - a) / NIGHTS * 100) + "% - 4px)";
          bar.style.setProperty("--i", String(n++));
          track.appendChild(bar);
        });
        if (room.housekeeping_state === "out_of_order") track.appendChild(h("span", { class: "rk-reason", text: "Out of order · " + (room.out_of_order_reason || "") }));
        out.push(h("div", { class: "rack-row" },
          h("button", { class: "rk-room", type: "button", "data-room": room.number, "aria-label": "Room " + room.number + ", " + room.category + ", " + words(room.housekeeping_state), onclick: function () { openRoom(room); } },
            h("b", { text: room.number }), jewel(room.housekeeping_state),
            h("small", null, h("i", { text: words(room.housekeeping_state) }), room.category)),
          track));
      });
    });
    if (!state.rooms.length) out.push(h("p", { class: "none", text: "The database returns no room to this seat." }));
    $("rack").replaceChildren.apply($("rack"), out);

    // the same rooms as a list, for a phone
    $("roomlist").replaceChildren.apply($("roomlist"), state.rooms.map(function (room) {
      var all = staysIn(room), inHouse = all.filter(function (s) { return s.state === "checked_in"; })[0];
      var next = all.filter(function (s) { return s.state === "booked"; })[0];
      var line = inHouse ? guest(inHouse) : next ? guest(next) : room.housekeeping_state === "out_of_order" ? "Out of order" : "No stay ahead";
      var meta = inHouse ? "in house until " + nice(inHouse.departs_on) : next ? "arrives " + nice(next.arrives_on) + ", " + nights(dayOf(next.departs_on) - dayOf(next.arrives_on))
        : room.housekeeping_state === "out_of_order" ? (room.out_of_order_reason || "") : room.category + " · " + money(room.nightly_rate);
      return h("li", null, h("button", { class: "roomrow", type: "button", "data-room": room.number, onclick: function () { openRoom(room); } },
        h("b", { text: room.number }),
        h("span", null, h("span", { class: "who", text: line }), h("span", { class: "meta", text: meta })),
        h("span", { class: "state" }, jewel(room.housekeeping_state), words(room.housekeeping_state))));
    }));
    if (!state.rooms.length) $("roomlist").appendChild(h("li", { class: "none", text: "The database returns no room to this seat." }));
    $("rack-sub").textContent = state.rooms.length + (state.rooms.length === 1 ? " room" : " rooms") + " · the next fourteen nights" + (state.maxNights ? " · no stay over " + state.maxNights + " nights" : "");
  }

  // ---- today at the desk
  function caller(s, flag) {
    var room = roomOf(s), n = dayOf(s.departs_on) - dayOf(s.arrives_on);
    return h("li", null, h("button", { class: "caller", type: "button", "data-stay": s.id, onclick: function () { openStay(s); } },
      h("span", { class: "who", text: guest(s) }),
      h("span", { class: "meta" }, flag ? h("span", { class: "flag", text: flag + " · " }) : null,
        s.state === "booked" ? nights(n) + ", until " + nice(s.departs_on) : "since " + nice(s.arrives_on) + (s.billed_party_id ? " · " + (state.parties[s.billed_party_id] || "a company") + " pays" : "")),
      h("span", { class: "room" }, jewel(room.housekeeping_state), room.number || "")));
  }
  function drawTonight() {
    var t = today(), by = function (k) { return function (a, b) { return a[k] < b[k] ? -1 : a[k] > b[k] ? 1 : a.id - b.id; }; };
    var arr = state.stays.filter(function (s) { return s.state === "booked" && s.arrives_on <= t; }).sort(by("arrives_on"));
    var dep = state.stays.filter(function (s) { return s.state === "checked_in" && s.departs_on <= t; }).sort(by("departs_on"));
    var inHouse = state.stays.filter(function (s) { return s.state === "checked_in"; }).length;
    var none = "No stay is returned to this seat: the guests are the desk's.";
    $("arrivals").replaceChildren.apply($("arrivals"), arr.length ? arr.map(function (s) { return caller(s, s.arrives_on < t ? "Expected " + nice(s.arrives_on) : null); })
      : [h("li", { class: "none", text: state.stays.length ? "Nobody is expected today." : none })]);
    $("departures").replaceChildren.apply($("departures"), dep.length ? dep.map(function (s) { return caller(s, s.departs_on < t ? "Due out " + nice(s.departs_on) : null); })
      : [h("li", { class: "none", text: state.stays.length ? "Nobody leaves today." : none })]);
    $("arr-sub").textContent = arr.length ? arr.length + " to welcome" : "";
    $("dep-sub").textContent = dep.length ? dep.length + " to see off" : "";
    $("date").textContent = nice(t, true);
    $("house-line").textContent = state.stays.length ? inHouse + " in house · " + state.rooms.length + " rooms" : state.rooms.length + " rooms in your care";

    var box = $("invoices");
    if (state.invoices === null) {
      box.replaceChildren(h("li", { class: "none", text: "This seat's roles give no access to the accounts, so the tablet does not ask for them." }));
    } else if (!state.invoices.length) {
      box.replaceChildren(h("li", { class: "none", text: "No draft invoice." }));
    } else {
      box.replaceChildren.apply(box, state.invoices.map(function (inv) {
        var out = h("div");
        return h("li", null, h("button", { class: "caller", type: "button", "data-invoice": inv.id, onclick: function () { postInvoice(inv, out); } },
          h("span", { class: "who", text: state.parties[inv.party_id] || "Customer" }),
          h("span", { class: "meta", text: "Draft from " + (inv.origin || "an order") + " · tap to post" }),
          h("span", { class: "room is-amount", text: money(inv.net_total) })), out);
      }));
    }
  }
  function postInvoice(inv, out) {
    return api("POST", "/accounting/actions/journal_entry_post", { journal_entry_id: inv.id }).then(function (r) {
      out.replaceChildren(answer(r, function (d) { return h("span", { class: "detail", text: "Posted as " + d.result + ": every guest of " + (state.parties[inv.party_id] || "the company") + " has left." }); }));
      return r;
    });
  }

  // ---- the house rules: each card sends one request and shows the answer
  function pick(list, test) { return list.filter(test)[0]; }
  function occupied(room) { return state.stays.some(function (s) { return s.room_id === room.id && s.state === "checked_in"; }); }
  function stayCard(title, action, find) {
    return { title: title, find: function () { var s = find(); return s && { label: guest(s) + ", room " + roomOf(s).number, path: "/" + SLUG + "/actions/" + action, body: { stay_id: s.id } }; },
      ok: action === "stay_check_out" ? function (d) { return h("span", { class: "detail", text: nights(d.result.night_qty) + " at " + money(d.result.nightly_rate) + ": " + money(d.result.amount) + " before tax. Room " + d.result.room + " is now " + d.result.housekeeping_state + "." }); }
        : function (d) { return h("span", { class: "detail", text: "Room " + d.result.room + " is theirs until " + nice(d.result.departs_on) + "." }); } };
  }
  function roomCard(title, find, to) {
    return { title: title, find: function () { var r = find(); return r && { label: "room " + r.number + ", now " + words(r.housekeeping_state), path: "/" + SLUG + "/actions/room_housekeep", body: { room_id: r.id, state: to } }; },
      ok: function (d) { return h("span", { class: "detail", text: "The room is now " + d.result + "." }); } };
  }
  function bookCard(title, make) {
    return { title: title, find: function () { var b = make(); return b && { label: "room " + (pick(state.rooms, function (r) { return r.id === b.room_id; }) || {}).number + ", " + nice(b.arrives_on) + " to " + nice(b.departs_on), path: "/" + SLUG + "/stays", body: b }; },
      ok: function (d) { return h("span", { class: "detail", text: "Booked: stay " + d.id + ", " + d.state + "." }); } };
  }
  function rules() {
    var t = today(), S = state.stays, R = state.rooms;
    var due = function (s) { return s.state === "booked" && s.arrives_on <= t; };
    var anyGuest = function () { return S[0] ? S[0].party_id : null; };
    return [
      { name: "At the desk", cards: [
        stayCard("Give a guest a room that is ready", "stay_check_in", function () { return pick(S, function (s) { var r = roomOf(s); return due(s) && r.housekeeping_state === "inspected" && !occupied(r); }); }),
        stayCard("Check a guest out", "stay_check_out", function () { return pick(S, function (s) { return s.state === "checked_in" && s.departs_on === t; }) || pick(S, function (s) { return s.state === "checked_in"; }); }),
        stayCard("Check in before the arrival date", "stay_check_in", function () { return pick(S, function (s) { return s.state === "booked" && s.arrives_on > t; }); }),
        stayCard("Check in to a room that is not inspected", "stay_check_in", function () { return pick(S, function (s) { return due(s) && STEPS.indexOf(roomOf(s).housekeeping_state) < 3 && roomOf(s).housekeeping_state !== "out_of_order"; }); }),
        stayCard("Check in while the last guest is still there", "stay_check_in", function () { return pick(S, function (s) { return due(s) && occupied(roomOf(s)); }); }),
        stayCard("Check in to a room out of order", "stay_check_in", function () { return pick(S, function (s) { return due(s) && roomOf(s).housekeeping_state === "out_of_order"; }); }),
        stayCard("Check in a cancelled stay", "stay_check_in", function () { return pick(S, function (s) { return s.state === "cancelled"; }); }),
        stayCard("Check the same guest in twice", "stay_check_in", function () { return pick(S, function (s) { return s.state === "checked_in"; }); }),
        stayCard("Check out a guest who has not arrived", "stay_check_out", function () { return pick(S, function (s) { return s.state === "booked"; }); }),
        stayCard("Cancel a stay whose guest is in house", "stay_cancel", function () { return pick(S, function (s) { return s.state === "checked_in"; }); })
      ] },
      { name: "Bookings", cards: [
        bookCard("Book nights that are free", function () { var r = R[0]; return r && anyGuest() && { party_id: anyGuest(), room_id: r.id, arrives_on: addDays(t, 40), departs_on: addDays(t, 43) }; }),
        bookCard("Book nights that are taken", function () { var s = pick(S, function (x) { return x.state === "checked_in"; }); return s && { party_id: s.party_id, room_id: s.room_id, arrives_on: s.arrives_on, departs_on: s.departs_on }; }),
        bookCard("Book a month in one stay", function () { var r = R[0]; return r && anyGuest() && { party_id: anyGuest(), room_id: r.id, arrives_on: addDays(t, 60), departs_on: addDays(t, 90) }; }),
        bookCard("Leave on the day of arrival", function () { var r = R[0]; return r && anyGuest() && { party_id: anyGuest(), room_id: r.id, arrives_on: addDays(t, 50), departs_on: addDays(t, 50) }; }),
        { title: "Change the dates of a closed stay", method: "PATCH", find: function () { var s = pick(S, function (x) { return x.state === "checked_out"; }); return s && { label: guest(s) + ", checked out", path: "/" + SLUG + "/stays/" + s.id, body: { departs_on: addDays(s.departs_on, 1) } }; } },
        { title: "Write a state without its action", method: "PATCH", find: function () { var s = pick(S, function (x) { return x.state === "booked"; }); return s && { label: guest(s) + ", booked", path: "/" + SLUG + "/stays/" + s.id, body: { state: "checked_in" } }; } }
      ] },
      { name: "Housekeeping", cards: [
        roomCard("Start cleaning a dirty room", function () { return pick(R, function (r) { return r.housekeeping_state === "dirty"; }); }, "cleaning"),
        roomCard("Send a room back a step", function () { return pick(R, function (r) { return r.housekeeping_state === "cleaning" || r.housekeeping_state === "clean"; }) || pick(R, function (r) { return r.housekeeping_state === "inspected"; }); }, "dirty"),
        roomCard("Skip the inspection", function () { return pick(R, function (r) { return r.housekeeping_state === "dirty"; }); }, "inspected"),
        roomCard("Clean a room that is out of order", function () { return pick(R, function (r) { return r.housekeeping_state === "out_of_order"; }); }, "cleaning"),
        { title: "Put a room out of order without a reason", find: function () { var r = pick(R, function (x) { return x.housekeeping_state !== "out_of_order" && !occupied(x); }); return r && { label: "room " + r.number, path: "/" + SLUG + "/actions/room_withdraw", body: { room_id: r.id, reason: "" } }; } },
        { title: "Put an occupied room out of order", find: function () { var r = pick(R, occupied); return r && { label: "room " + r.number + ", a guest in it", path: "/" + SLUG + "/actions/room_withdraw", body: { room_id: r.id, reason: "Repainting" } }; } },
        { title: "Change a room's nightly rate", method: "PATCH", find: function () { var r = R[0]; return r && { label: "room " + r.number + ", now " + money(r.nightly_rate), path: "/" + SLUG + "/rooms/" + r.id, body: { nightly_rate: Number(r.nightly_rate) + 10 } }; },
          ok: function (d) { return h("span", { class: "detail", text: "The rate would be " + money(d.nightly_rate) + ": rooms and rates are the manager's." }); } }
      ] },
      { name: "Company accounts", cards: [
        invoiceCard("Invoice a company whose guest is in house", true),
        invoiceCard("Invoice a company whose guests have left", false)
      ] }
    ];
  }
  function invoiceCard(title, inHouse) {
    return { title: title, find: function () {
      var inv = pick(state.invoices || [], function (i) { return state.stays.some(function (s) { return s.state === "checked_in" && s.billed_party_id === i.party_id; }) === inHouse; });
      return inv && { label: (state.parties[inv.party_id] || "a company") + ", " + money(inv.net_total), path: "/accounting/actions/journal_entry_post", body: { journal_entry_id: inv.id } };
    }, ok: function (d) { return h("span", { class: "detail", text: "Posted as " + d.result + "." }); } };
  }
  function drawRules() {
    $("rules").replaceChildren.apply($("rules"), rules().map(function (group) {
      return h("section", { class: "rules-group" }, h("h3", { class: "caps", text: group.name }),
        h("div", { class: "rules-grid" }, group.cards.map(function (card, i) {
          var req = card.find(), out = h("div", { "aria-live": "polite" }), method = card.method || "POST";
          var btn = h("button", { class: "try", type: "button", text: "Try it", disabled: !req, onclick: function () {
            btn.disabled = true;
            api(method, req.path, req.body).then(function (r) { btn.disabled = false; out.replaceChildren(answer(r, card.ok)); });
          } });
          return h("article", { class: "rule", "data-rule": group.name.toLowerCase().replace(/ /g, "-") + "-" + (i + 1) },
            h("h4", { text: card.title }),
            req ? h("p", { class: "sent", text: method + " " + req.path + " · " + req.label }) : h("p", { class: "absent", text: "Nothing of the kind is returned to this seat." }),
            btn, out);
        })));
    }));
  }

  // ---- the sheet at the side: a stay's folio, a room, a booking
  var sheetOpener = null;
  function openSheet(nodes) {
    var sheet = $("sheet");
    if (sheet.hidden) sheetOpener = document.activeElement;
    var close = h("button", { class: "close", type: "button", "aria-label": "Close", text: "×", onclick: closeSheet });
    sheet.replaceChildren.apply(sheet, [h("div", { class: "sheet-top" }, nodes[0], close)].concat(nodes.slice(1).filter(Boolean)));
    sheet.hidden = false; sheet.scrollTop = 0;
    close.focus();
  }
  function closeSheet() {
    if ($("sheet").hidden) return;
    $("sheet").hidden = true; $("sheet").replaceChildren();
    if (sheetOpener && document.contains(sheetOpener)) sheetOpener.focus();
  }
  function fact(label, value, cls) { return h("div", { class: "fact" + (cls ? " " + cls : "") }, h("span", { text: label }), h("b", { class: cls === "wide" ? "plain" : null, text: value })); }

  function openStay(s) {
    var room = roomOf(s), n = dayOf(s.departs_on) - dayOf(s.arrives_on), out = h("div", { "aria-live": "polite" });
    function act(label, path, body, gold, okView, method) {
      return h("button", { class: "btn" + (gold ? " gold" : ""), type: "button", text: label, onclick: function () {
        api(method || "POST", path, body).then(function (r) { out.replaceChildren(answer(r, okView)); out.scrollIntoView({ block: "nearest" }); });
      } });
    }
    openSheet([
      h("div", null, h("p", { class: "caps", text: "Folio · stay " + s.id }), h("h2", { id: "sheet-title", text: guest(s) }),
        h("p", { class: "lede", text: "Room " + room.number + " · " + (room.category || "") + " · " + words(s.state) })),
      h("div", { class: "facts" },
        fact("Arrival", nice(s.arrives_on, true)), fact("Departure", nice(s.departs_on, true)),
        fact("Nights", s.night_qty != null ? s.night_qty + " billed" : String(n)), fact("Rate", room.nightly_rate ? money(room.nightly_rate) + " a night" : "–"),
        fact("Room is", words(room.housekeeping_state)), fact("Amount", s.amount != null ? money(s.amount) : "at check-out"),
        fact("Invoiced to", s.billed_party_id ? (state.parties[s.billed_party_id] || "a company") : "the guest"),
        fact("State", words(s.state)),
        s.note ? fact("Note", s.note, "wide") : null),
      h("p", { class: "caps sec", text: "At the desk" }),
      h("div", { class: "acts" },
        act("Check in", "/" + SLUG + "/actions/stay_check_in", { stay_id: s.id }, s.state === "booked", function (d) { return h("span", { class: "detail", text: "Room " + d.result.room + " is theirs until " + nice(d.result.departs_on) + "." }); }),
        act("Check out", "/" + SLUG + "/actions/stay_check_out", { stay_id: s.id }, s.state === "checked_in", function (d) {
          return h("span", { class: "detail", text: nights(d.result.night_qty) + " at " + money(d.result.nightly_rate) + ": " + money(d.result.amount) + " before tax. Room " + d.result.room + " is now " + d.result.housekeeping_state + "." }); }),
        act("Cancel the stay", "/" + SLUG + "/actions/stay_cancel", { stay_id: s.id }, false, function () { return h("span", { class: "detail", text: "Cancelled: its nights are free again." }); }),
        h("button", { class: "btn", type: "button", text: "Room " + room.number, onclick: function () { openRoom(room); } })),
      out,
      h("p", { class: "caps sec", text: "Around the actions" }),
      h("div", { class: "acts" },
        h("div", { class: "wide", style: "display:grid;gap:10px" },
          act("Write the state directly (PATCH)", "/" + SLUG + "/stays/" + s.id, { state: "checked_in" }, false, null, "PATCH"),
          act("Move the departure a day later (PATCH)", "/" + SLUG + "/stays/" + s.id, { departs_on: addDays(s.departs_on, 1) }, false, function (d) { return h("span", { class: "detail", text: "The stay would end on " + nice(d.departs_on) + "." }); }, "PATCH")))
    ]);
    Array.prototype.forEach.call($("sheet").querySelectorAll(".acts .wide .btn"), function (b) { b.classList.add("quiet"); });
  }

  function openRoom(room) {
    var out = h("div", { "aria-live": "polite" }), all = staysIn(room).filter(function (s) { return s.state === "booked" || s.state === "checked_in"; });
    function send(path, body, okView, method) {
      return api(method || "POST", path, body).then(function (r) { out.replaceChildren(answer(r, okView)); out.scrollIntoView({ block: "nearest" }); return r; });
    }
    openSheet([
      h("div", null, h("p", { class: "caps", text: "Room" }), h("h2", { id: "sheet-title", class: "numeral", text: room.number }),
        h("p", { class: "lede", text: room.category + " · " + money(room.nightly_rate) + " a night · kept by " + (state.staff[room.owner_id] || "nobody yet") })),
      room.housekeeping_state === "out_of_order" ? h("div", { class: "facts" }, fact("Out of order", room.out_of_order_reason || "", "wide")) : null,
      h("p", { class: "caps sec", text: "Housekeeping · tap the state to send it" }),
      h("div", { class: "steps" }, STEPS.map(function (st) {
        return h("button", { class: "step", type: "button", "data-step": st, "aria-current": room.housekeeping_state === st ? "true" : null, onclick: function () {
          send("/" + SLUG + "/actions/room_housekeep", { room_id: room.id, state: st }, function (d) { return h("span", { class: "detail", text: "Room " + room.number + " is now " + d.result + "." }); });
        } }, jewel(st), st);
      })),
      h("div", { class: "acts", style: "margin-top:10px" },
        h("button", { class: "btn wide", type: "button", "data-act": "withdraw", text: "Put out of order…", onclick: function () { withdraw(room); } }),
        h("button", { class: "btn quiet wide", type: "button", text: "Write the state directly (PATCH)", onclick: function () { send("/" + SLUG + "/rooms/" + room.id, { housekeeping_state: "inspected" }, null, "PATCH"); } })),
      out,
      h("p", { class: "caps sec", text: "Stays in this room" }),
      all.length ? h("div", { class: "mini" }, all.map(function (s) {
        return h("button", { type: "button", onclick: function () { openStay(s); } }, guest(s), h("span", { text: nice(s.arrives_on) + " to " + nice(s.departs_on) + " · " + words(s.state) }));
      })) : h("p", { class: "none", text: state.stays.length ? "No stay ahead." : "The database returns no stay to this seat." })
    ]);
  }

  function openBooking() {
    var t = today(), out = h("div", { "aria-live": "polite" });
    var guests = Object.keys(state.parties).map(Number).filter(function (id) { return state.stays.some(function (s) { return s.party_id === id; }); });
    if (!guests.length && state.me && state.me.user) guests = [state.me.user.party_id];
    var payers = state.stays.map(function (s) { return s.billed_party_id; }).filter(function (id, i, a) { return id && a.indexOf(id) === i; });
    function select(id, ids, label, blank) {
      return h("select", { id: id }, blank ? h("option", { value: "", text: blank }) : null, ids.map(function (x) { return h("option", { value: String(x), text: label(x) }); }));
    }
    var fGuest = select("b-guest", guests.sort(function (a, b) { return state.parties[a] < state.parties[b] ? -1 : 1; }), function (id) { return state.parties[id] || "Party " + id; });
    var fRoom = select("b-room", state.rooms.map(function (r) { return r.id; }), function (id) { var r = pick(state.rooms, function (x) { return x.id === id; }); return r.number + " · " + r.category + " · " + money(r.nightly_rate); });
    var fPayer = select("b-payer", payers, function (id) { return state.parties[id] || "Party " + id; }, "The guest pays");
    var fFrom = h("input", { type: "date", id: "b-from", value: addDays(t, 20) }), fTo = h("input", { type: "date", id: "b-to", value: addDays(t, 22) });
    var errRoom = h("div", { class: "err" }), errTo = h("div", { class: "err" }), errFrom = h("div", { class: "err" });
    var wRoom = h("div", { class: "field" }, h("label", { for: "b-room", text: "Room" }), fRoom, errRoom);
    var wFrom = h("div", { class: "field" }, h("label", { for: "b-from", text: "Arrival" }), fFrom, errFrom);
    var wTo = h("div", { class: "field" }, h("label", { for: "b-to", text: "Departure" }), fTo, errTo);
    var taken = pick(state.stays, function (s) { return s.state === "checked_in"; });
    var send = h("button", { class: "btn gold", type: "submit", text: "Book the stay" });
    var form = h("form", { class: "book", novalidate: true },
      h("div", { class: "field" }, h("label", { for: "b-guest", text: "Guest" }), fGuest),
      wRoom, h("div", { class: "two" }, wFrom, wTo),
      h("div", { class: "field" }, h("label", { for: "b-payer", text: "Invoiced to" }), fPayer),
      h("div", { class: "presets" }, h("span", { class: "caps", text: "Trip a rule" }),
        taken ? h("button", { type: "button", "data-preset": "taken", text: "The nights of room " + roomOf(taken).number + "'s guest", onclick: function () { fRoom.value = String(taken.room_id); fFrom.value = taken.arrives_on; fTo.value = taken.departs_on; } }) : null,
        h("button", { type: "button", "data-preset": "long", text: "Thirty nights", onclick: function () { fTo.value = addDays(fFrom.value || t, 30); } }),
        h("button", { type: "button", "data-preset": "same", text: "Leave the day of arrival", onclick: function () { fTo.value = fFrom.value; } })),
      send, out);
    form.addEventListener("submit", function (e) {
      e.preventDefault();
      [wRoom, wFrom, wTo].forEach(function (w) { w.classList.remove("invalid"); }); errRoom.textContent = ""; errTo.textContent = ""; errFrom.textContent = "";
      send.disabled = true;
      api("POST", "/" + SLUG + "/stays", { party_id: Number(fGuest.value) || null, room_id: Number(fRoom.value) || null, arrives_on: fFrom.value || null, departs_on: fTo.value || null,
        billed_party_id: fPayer.value ? Number(fPayer.value) : null }).then(function (r) {
        send.disabled = false;
        out.replaceChildren(answer(r, function (d) { return h("span", { class: "detail", text: "Booked: stay " + d.id + ", " + nice(d.arrives_on) + " to " + nice(d.departs_on) + "." }); }));
        var f = !r.ok && r.data && r.data.field, w = f === "room_id" ? [wRoom, errRoom] : f === "departs_on" ? [wTo, errTo] : f === "arrives_on" ? [wFrom, errFrom] : null;
        if (w) { w[0].classList.add("invalid"); w[1].textContent = r.data.detail; }
        out.scrollIntoView({ block: "nearest" });
      });
    });
    openSheet([
      h("div", null, h("p", { class: "caps", text: "Reservation" }), h("h2", { id: "sheet-title", text: "Book a stay" }),
        h("p", { class: "lede", text: "A plain POST /hotel/stays. Whether the room is free, and how long a stay may be, is the database's to say." })),
      form
    ]);
  }

  // the decision to put a room out of order takes a reason: a modal, focus kept inside, Escape closes
  function withdraw(room) {
    var back = $("modal"), opener = document.activeElement;
    var reason = h("input", { type: "text", id: "m-reason", placeholder: "A leak, a broken lock, works" });
    var err = h("div", { class: "err" }), wrap = h("div", { class: "field" }, h("label", { for: "m-reason", text: "Reason" }), reason, err);
    var box = h("div", { "aria-live": "polite" });
    var ok = h("button", { class: "btn gold", type: "button", text: "Put out of order" }), cancel = h("button", { class: "btn", type: "button", text: "Keep in service" });
    function close() { back.hidden = true; back.replaceChildren(); document.removeEventListener("keydown", key, true); if (opener && document.contains(opener)) opener.focus(); }
    function key(e) {
      if (e.key === "Escape") { e.stopPropagation(); close(); }
      if (e.key === "Tab") {
        var f = [reason, cancel, ok], i = f.indexOf(document.activeElement);
        e.preventDefault();
        f[(i + (e.shiftKey ? f.length - 1 : 1)) % f.length].focus();
      }
    }
    cancel.addEventListener("click", close);
    ok.addEventListener("click", function () {
      wrap.classList.remove("invalid"); err.textContent = "";
      api("POST", "/" + SLUG + "/actions/room_withdraw", { room_id: room.id, reason: reason.value }).then(function (r) {
        box.replaceChildren(answer(r, function () { return h("span", { class: "detail", text: "Room " + room.number + " would be out of order: no guest is checked in to it until it returns to service." }); }));
        if (!r.ok && r.data && r.data.field === "reason") { wrap.classList.add("invalid"); err.textContent = r.data.detail; }
      });
    });
    back.replaceChildren(h("div", { class: "modal", role: "dialog", "aria-modal": "true", "aria-labelledby": "m-title" },
      h("h3", { id: "m-title", text: "Room " + room.number + " out of order" }),
      h("p", { text: "No guest is checked in to a room out of order. Only the manager may do this; the database decides who that is." }),
      wrap, box,
      h("div", { class: "two" }, cancel, ok)));
    back.hidden = false;
    back.onclick = function (e) { if (e.target === back) close(); };
    document.addEventListener("keydown", key, true);
    reason.focus();
  }

  // ---- seats and chrome
  function draw() { drawRack(); drawTonight(); drawRules(); }
  function may(seat) {
    if (seat.kind === "agent") return "reads the whole house and changes nothing";
    if (seat.roles.indexOf("hotel_manager") >= 0) return "sees every room, stay and invoice, checks guests in and out, and alone puts a room out of order";
    return "sees the rooms assigned to them, moves them one housekeeping step forward, and is returned no guest";
  }
  function drawSeats() {
    $("seats").replaceChildren.apply($("seats"), state.seats.map(function (s) {
      var c = state.counts[s.login];
      return h("button", { class: "seat", type: "button", role: "radio", "aria-checked": String(s === state.seat), "data-seat": s.login, title: s.description, onclick: function () { signIn(s); } },
        h("b", { text: first(s.name) }),
        h("small", { text: c ? c.rooms + " rooms · " + c.stays + " stays" : "…" }));
    }));
    if (state.seat) {
      $("seat-note").replaceChildren(h("b", { text: state.seat.name }), " (" + state.seat.login + ") " + may(state.seat) + ".");
    }
  }
  function signIn(seat) {
    state.seat = seat;
    closeSheet();
    drawSeats();
    return load();
  }
  function countSeats() {   // the same two requests for each person, answered differently by the database
    state.seats.forEach(function (s) {
      Promise.all([
        api("GET", "/" + SLUG + "/rooms?limit=200", undefined, { key: s.key, quiet: true }),
        api("GET", "/" + SLUG + "/stays?limit=500", undefined, { key: s.key, quiet: true }),
        api("GET", "/me", undefined, { key: s.key, quiet: true })
      ]).then(function (r) {
        state.counts[s.login] = { rooms: r[0].ok ? r[0].data.data.length : 0, stays: r[1].ok ? r[1].data.data.length : 0 };
        if (r[2].ok && r[2].data.user) state.staff[r[2].data.user.id] = s.name;
        drawSeats();
      });
    });
  }
  function start() {
    var wire = $("wire"), wireOpener = null;
    $("book-open").addEventListener("click", openBooking);
    $("wire-open").addEventListener("click", function () { wireOpener = document.activeElement; wire.hidden = false; $("wire-close").focus(); });
    $("wire-close").addEventListener("click", function () { wire.hidden = true; if (wireOpener) wireOpener.focus(); });
    document.addEventListener("keydown", function (e) {
      if (e.key !== "Escape") return;
      if (!wire.hidden) $("wire-close").click(); else closeSheet();
    });
    // on a phone the crown has no room for the booking button: it sits above the rooms instead
    $("roomlist").parentNode.insertBefore(h("button", { class: "btn phone-book", type: "button", style: "width:100%;margin-bottom:10px", text: "Book a stay", onclick: openBooking }), $("roomlist"));

    fetch("/heads/index.json").then(function (r) { return r.json(); }).then(function (all) {
      var me = all.filter(function (e) { return e.slug === SLUG; })[0];
      if (!me) return;
      var a = me.adds || {};
      $("adds").textContent = "Added to SORlean for this house: " + a.tables + " tables, " + a.actions + " actions, " + a.hooks + " hook, " + a.assertions + " test assertions. No rule lives in this page.";
      if (me.source) $("source").href = me.source;
    }).catch(function () { /* the footer keeps its static links */ });

    fetch("/demo/users?showcase=" + SLUG).then(function (r) { if (!r.ok) throw new Error("no seats"); return r.json(); }).then(function (seats) {
      if (!seats.length) throw new Error("no seats");
      state.seats = seats;
      countSeats();
      signIn(seats[0]);
    }).catch(function () {
      $("rack").replaceChildren(h("p", { class: "none", text: "No demo seats here. This tablet signs in with the seats of a SORlean showcase; on your own installation it would take your key." }));
    });
  }
  start();
})();
