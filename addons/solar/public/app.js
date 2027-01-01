// Brightfield Solar: a project engineer's drawing board on SORlean's API. This file draws sheets and sends requests.
// It holds no rule: what a person sees, what a move answers and why it is refused all come from the database.
(function () {
  "use strict";
  var SLUG = "solar", D = window.Draw;
  var $ = function (id) { return document.getElementById(id); };
  // the stations of the single-line diagram, in the order they are drawn, and the note under the switch before each
  var STATES = ["survey", "design", "permit", "install", "commissioned"];
  var LABEL = { survey: "Survey", design: "Design", permit: "Permit", install: "Install", commissioned: "Commissioned", cancelled: "Cancelled" };
  var NEEDS = { design: "roof survey · fits the roof", permit: "panel count", install: "permit ref · approved", commissioned: "every check passed" };
  var state = { seats: [], seat: null, me: null, rows: [], byRef: {}, known: {}, counts: {}, users: {}, setting: null, current: null, calls: 0 };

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
  function days(date) { return date ? Math.round((new Date(date + "T00:00:00") - new Date(iso(new Date()) + "T00:00:00")) / 86400000) : null; }
  function nice(date) { return date ? new Date(String(date).slice(0, 10) + "T00:00:00").toLocaleDateString("en-GB", { day: "numeric", month: "short", year: "numeric" }) : ""; }
  function money(n) { return "£" + Number(n).toLocaleString("en-GB", { minimumFractionDigits: 0, maximumFractionDigits: 2 }); }
  function first(name) { return String(name || "").split(" ")[0]; }
  function unit(u) { return u === "MOhm" ? "MΩ" : u === "Ohm" ? "Ω" : (u || ""); }
  function toast(text, refused) {
    var t = h("div", { class: "toast" + (refused ? " refused" : ""), text: text });
    $("toasts").appendChild(t);
    setTimeout(function () { t.remove(); }, 3600);
  }

  // ---- the API: every call is logged on the wire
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
        logCall(method, path, body, out, Math.round(performance.now() - t0), rehearse, seat, opts.why);
        return out;
      });
    });
  }
  function logCall(method, path, body, out, ms, rehearse, seat, why) {
    state.calls += 1;
    $("n-wire").textContent = state.calls; $("n-wire-dock").textContent = state.calls;
    $("wire-empty").hidden = true;
    var refused = !out.ok, d = out.data || {};
    var curl = "curl -X " + method + " '" + location.origin + path + "' \\\n  -H \"Authorization: Bearer $KEY\"" +
      (rehearse ? " \\\n  -H \"Prefer: dry-run\"" : "") +
      (body !== undefined ? " \\\n  -H \"Content-Type: application/json\" \\\n  -d '" + JSON.stringify(body) + "'" : "");
    var shown = d && Array.isArray(d.data) && d.data.length > 2 ? { data: d.data.slice(0, 2), "…": (d.data.length - 2) + " more rows" } : out.data;
    var item = h("li", null, h("details", { class: "call" + (refused ? " refused" : ""), open: method !== "GET" },
      h("summary", null,
        h("span", { class: "verb", text: method }),
        h("span", { class: "path", text: path }),
        h("span", { class: "status", text: out.status + " · " + ms + " ms" })),
      h("p", { class: "call-as" }, "as " + seat.login + (why ? " · " + why : ""),
        refused ? h("span", { class: "call-why" }, " · ", h("code", { text: d.code || "error" }))
          : method !== "GET" ? h("span", { class: "call-why", text: out.rehearsed ? " · ran, answered, rolled back" : " · committed" }) : null),
      h("div", { class: "call-label" }, "Request",
        h("button", { class: "btn small", type: "button", text: "Copy curl", onclick: function () { copy(curl); } })),
      h("pre", { text: curl, tabindex: "0" }),
      h("div", { class: "call-label", text: refused ? "Refusal · application/problem+json" : "Answer" }),
      h("pre", { text: JSON.stringify(shown, null, 2), tabindex: "0" })));
    $("calls").insertBefore(item, $("calls").firstChild);
    while ($("calls").children.length > 80) $("calls").lastChild.remove();
  }
  function copy(text) {
    var done = function () { toast("Copied. Put your own key in $KEY."); };
    var fail = function () { toast("Copying is blocked here: select the text instead.", true); };
    if (navigator.clipboard && navigator.clipboard.writeText) navigator.clipboard.writeText(text).then(done, fail); else fail();
  }

  // an action's answer: what it returned, or the refusal with its code, its message, the way to recover and the field
  function answer(r, okTitle) {
    if (r.ok) {
      var res = r.data && r.data.result !== undefined ? "result " + JSON.stringify(r.data.result) : "row returned";
      return h("div", { class: "answer ok", role: "status" },
        h("div", { class: "ans-head" }, h("span", { class: "ans-tag", text: "Accepted" }), h("code", { text: r.status + " · " + res })),
        h("p", { class: "ans-title", text: okTitle }),
        h("p", { class: "ans-note", text: r.rehearsed ? "Rehearsed: the database ran it and answered, then rolled back. Nothing was saved." : "Saved." }));
    }
    var d = r.data || {};
    return h("div", { class: "answer refused", role: "alert" },
      h("div", { class: "ans-head" }, h("span", { class: "ans-tag", text: "Redline" }), h("code", { text: r.status + " · " + (d.code || "error") })),
      h("p", { class: "ans-title", text: d.detail || "Refused." }),
      d.hint ? h("p", { class: "ans-hint" }, h("b", { text: "To recover " }), d.hint) : null,
      d.field ? h("p", { class: "ans-field" }, h("b", { text: "Field " }), h("code", { text: d.field })) : null);
  }

  // ---- data
  function load() {
    return Promise.all([
      api("GET", "/" + SLUG + "/installations?limit=200&order=ref&expand=party_id"),
      api("GET", "/" + SLUG + "/settings?limit=1"),
      api("GET", "/core/app_users?fields=id,login&limit=100")
    ]).then(function (r) {
      state.rows = r[0].ok ? r[0].data.data : [];
      state.byRef = {};
      state.rows.forEach(function (i) { state.byRef[i.ref] = i; state.known[i.ref] = i.id; });
      state.setting = r[1].ok && r[1].data.data.length ? r[1].data.data[0] : null;
      state.users = {};
      (r[2].ok ? r[2].data.data : []).forEach(function (u) {
        var s = state.seats.filter(function (x) { return x.login === u.login; })[0];
        state.users[u.id] = s ? s.name : u.login;
      });
      if (!state.byRef[state.current]) {
        state.current = (state.rows.filter(function (i) { return i.state === "install"; })[0] || state.rows[0] || {}).ref || null;
      }
      drawRegister();
    });
  }
  function engineer(i) { return state.users[i.owner_id] || "user " + i.owner_id; }
  function customer(i) { return i.party ? i.party.name : "party " + i.party_id; }
  // how the crew date reads on the register: display only
  function mark(i) {
    if (i.state === "commissioned") return { t: "Comm. " + nice(i.commissioned_on), c: "done" };
    if (i.state === "cancelled") return { t: "Cancelled", c: "off" };
    var d = days(i.planned_install_on);
    if (d == null) return { t: "No crew date", c: "dim" };
    if (d < 0) return { t: "Crew " + (-d) + " d late", c: "late" };
    if (d <= 14) return { t: d === 0 ? "Crew today" : "Crew in " + d + " d", c: "due" };
    return { t: "Crew " + nice(i.planned_install_on), c: "" };
  }

  // ---- the register
  function drawRegister() {
    var box = $("register"), groups = STATES.concat(["cancelled"]), kwp = 0;
    state.rows.forEach(function (i) { kwp += Number(i.system_kwp); });
    $("register-note").textContent = state.rows.length + " installations · " + D.num(kwp, 1) + " kWp · as " + first(state.seat.name);
    if (!state.rows.length) {
      box.replaceChildren(h("p", { class: "empty" }, h("b", { text: "No drawing for this seat." }), " The database returned no installation."));
      return;
    }
    box.replaceChildren.apply(box, groups.map(function (st) {
      var rows = state.rows.filter(function (i) { return i.state === st; });
      if (!rows.length) return null;
      return h("section", { class: "reg-group" },
        h("h3", null, D.symbol(st), h("span", { text: LABEL[st] }), h("span", { class: "n", text: String(rows.length) })),
        h("ul", null, rows.map(function (i) {
          var m = mark(i);
          return h("li", null, h("a", { class: "reg-row", href: "#/sheet/" + i.ref, "aria-current": i.ref === state.current ? "true" : null },
            h("span", { class: "reg-ref", text: i.ref }),
            h("span", { class: "reg-name", text: customer(i) }),
            h("span", { class: "reg-kwp", text: D.num(i.system_kwp, 1) + " kWp" }),
            h("span", { class: "reg-eng", text: first(engineer(i)) }),
            h("span", { class: "reg-mark " + m.c, text: m.t })));
        })));
    }).filter(Boolean));
  }

  // ---- the sheet of one installation
  function paneSheet(ref) {
    var i = state.byRef[ref], pane = $("pane");
    if (!i) {
      pane.replaceChildren(h("div", { class: "empty big" }, h("b", { text: ref ? "No drawing " + ref + " for this seat." : "No drawing for this seat." }),
        h("p", { text: "It may exist for someone else. The database returns the rows this person may see, and says no more." })));
      return;
    }
    var m = mark(i), box = h("div", { class: "answer-slot", id: "move-answer" }), sheet = h("div", { class: "checks", id: "checks" }, h("p", { class: "fine", text: "Loading the inspection sheet" }));
    var at = STATES.indexOf(i.state);
    var sld = h("div", { class: "sld", role: "group", "aria-label": "Single-line diagram of " + i.ref + ": click a station to move the installation there" });
    STATES.forEach(function (st, k) {
      if (k) sld.appendChild(h("div", { class: "sld-gap" + (at >= k ? " live" : "") }, D.connector(at >= k), h("span", { class: "needs", text: NEEDS[st] })));
      var inner = [D.symbol(st), h("span", { class: "st-name", text: LABEL[st] }), k === at ? h("span", { class: "st-here", text: "Here" }) : null];
      if (!k) { sld.appendChild(h("div", { class: "station" + (k === at ? " here" : at > k ? " passed" : "") }, inner)); return; }
      var b = h("button", { type: "button", class: "station" + (k === at ? " here" : at > k ? " passed" : ""), "data-to": st,
        "aria-label": "Move " + i.ref + " to " + LABEL[st] + (k === at ? " (it is here)" : "") }, inner);
      b.addEventListener("click", function () { move(i, st, box, b); });
      sld.appendChild(b);
    });
    var facts = [
      ["Customer", customer(i)], ["Site", i.site_address], ["Engineer", engineer(i)],
      ["System size", D.num(i.system_kwp) + " kWp", "system_kwp"],
      ["Panels", i.panel_qty, "panel_qty"],
      ["Roof area", i.roof_area_sqm == null ? null : D.num(i.roof_area_sqm) + " m²", "roof_area_sqm"],
      ["Pitch", i.roof_pitch_deg == null ? null : D.num(i.roof_pitch_deg) + "°", "roof_pitch_deg"],
      ["Shading", i.shading_percent == null ? null : D.num(i.shading_percent) + " %", "shading_percent"],
      ["Density", i.roof_area_sqm == null ? null : D.num(i.system_kwp / i.roof_area_sqm, 3) + " kWp/m²" + (state.setting ? " · limit " + D.num(state.setting.max_kwp_per_sqm) : "")],
      ["Permit ref", i.permit_ref, "permit_ref"],
      ["Approved", i.permit_approved_on ? nice(i.permit_approved_on) : null, "permit_approved_on"],
      ["Crew booked", i.planned_install_on ? nice(i.planned_install_on) : null],
      ["Commissioned", i.commissioned_on ? nice(i.commissioned_on) : null]
    ];
    if (i.cancel_reason) facts.push(["Cancelled", i.cancel_reason]);
    pane.replaceChildren(
      h("header", { class: "sheet-head" },
        h("div", null, h("p", { class: "kicker", text: "Installation · sheet " + (state.rows.indexOf(i) + 1) + " of " + state.rows.length }),
          h("h2", null, h("span", { class: "ref", text: i.ref }), " " + customer(i)),
          h("p", { class: "sub", text: i.site_address + " · " + D.num(i.system_kwp) + " kWp · " + engineer(i) })),
        h("div", { class: "sheet-state" }, h("span", { class: "state-stamp " + i.state, text: LABEL[i.state] }), h("span", { class: "reg-mark " + m.c, text: m.t }))),
      h("section", { class: "block" },
        h("h3", null, "Single-line diagram", h("span", { class: "h-note", text: "click a station to move the installation there · the database decides" })),
        sld,
        h("div", { class: "moves" },
          h("button", { class: "btn", type: "button", text: "Cancel the installation", onclick: function () { cancelDialog(i, box); } }),
          h("button", { class: "btn quiet", type: "button", text: "Write the state directly (PATCH)", onclick: function () { directWrite(i, box); } })),
        box),
      h("div", { class: "two" },
        h("section", { class: "block" }, h("h3", { text: "Roof plan" }), D.roofPlan(i)),
        h("section", { class: "block" }, h("h3", { text: "Survey and permit" }),
          h("dl", { class: "facts", id: "facts" }, facts.map(function (f) {
            return h("div", { class: "fact", "data-field": f[2] || null }, h("dt", { text: f[0] }),
              f[1] == null || f[1] === "" ? h("dd", { class: "none", text: "not recorded" }) : h("dd", { text: String(f[1]) }));
          })))),
      h("section", { class: "block" }, sheet));
    drawChecks(i, sheet);
  }
  function flagField(field, code) {
    Array.prototype.forEach.call(document.querySelectorAll("#facts .fact"), function (el) {
      el.classList.remove("flagged");
      var old = el.querySelector(".flag"); if (old) old.remove();
      if (field && el.getAttribute("data-field") === field) { el.classList.add("flagged"); el.appendChild(h("span", { class: "flag", text: code })); }
    });
  }
  function move(i, to, box, station) {
    Array.prototype.forEach.call(document.querySelectorAll(".station"), function (el) { el.classList.remove("refused", "accepted"); });
    return api("POST", "/" + SLUG + "/actions/installation_advance", { installation_id: i.id, to: to }).then(function (r) {
      box.replaceChildren(answer(r, i.ref + " would move to " + LABEL[to] + ". The sheet stays at " + LABEL[i.state] + ": this was a rehearsal."));
      flagField(r.ok ? null : r.data && r.data.field, r.data && r.data.code);
      if (station) station.classList.add(r.ok ? "accepted" : "refused");
      return r;
    });
  }
  function directWrite(i, box) {
    return api("PATCH", "/" + SLUG + "/installations/" + i.id, { state: "commissioned" }).then(function (r) {
      box.replaceChildren(answer(r, "The database accepted the write."));
      flagField(null);
      return r;
    });
  }

  // cancelling takes a reason: a modal, focus kept inside, Escape closes
  function cancelDialog(i, slot) {
    var back = $("modal"), opener = document.activeElement;
    var reason = h("input", { type: "text", id: "m-reason", autocomplete: "off", placeholder: "Customer withdrew, roof unsuitable, permit refused" });
    var err = h("p", { class: "field-err", id: "m-reason-err" }), box = h("div", { class: "answer-slot" });
    var ok = h("button", { class: "btn solid", type: "button", text: "Cancel the installation" }), keep = h("button", { class: "btn", type: "button", text: "Keep it" });
    function close() { back.hidden = true; back.replaceChildren(); document.removeEventListener("keydown", key); if (opener && opener.focus) opener.focus(); }
    function key(e) {
      if (e.key === "Escape") close();
      if (e.key === "Tab") {
        var f = [reason, keep, ok], k = f.indexOf(document.activeElement);
        e.preventDefault();
        f[(k + (e.shiftKey ? f.length - 1 : 1) + f.length) % f.length].focus();
      }
    }
    keep.addEventListener("click", close);
    ok.addEventListener("click", function () {
      api("POST", "/" + SLUG + "/actions/installation_advance", { installation_id: i.id, to: "cancelled", reason: reason.value }).then(function (r) {
        var a = answer(r, i.ref + " would be cancelled, with its reason on record.");
        box.replaceChildren(a);
        err.textContent = !r.ok && r.data && r.data.field === "reason" ? r.data.detail : "";
        reason.classList.toggle("invalid", !!err.textContent);
        if (slot) slot.replaceChildren(a.cloneNode(true));
      });
    });
    back.replaceChildren(h("div", { class: "modal", role: "dialog", "aria-modal": "true", "aria-labelledby": "m-title" },
      h("h3", { id: "m-title", text: "Cancel " + i.ref }),
      h("p", { text: "A cancelled installation moves no further. Only the operations manager may do this, and a reason is required. The database checks both." }),
      h("label", { for: "m-reason", text: "Reason" }), reason, err,
      box,
      h("div", { class: "modal-actions" }, keep, ok)));
    back.hidden = false;
    back.onclick = function (e) { if (e.target === back) close(); };
    document.addEventListener("keydown", key);
    reason.focus();
  }

  // ---- the inspection sheet
  function limits(c) {
    var u = unit(c.unit);
    if (!c.unit) return "no measurement";
    if (c.min_value != null && c.max_value != null) return D.num(c.min_value) + " to " + D.num(c.max_value) + " " + u;
    if (c.min_value != null) return "at least " + D.num(c.min_value) + " " + u;
    if (c.max_value != null) return "at most " + D.num(c.max_value) + " " + u;
    return u;
  }
  function drawChecks(i, sheet) {
    api("GET", "/" + SLUG + "/checklist_items?installation_id=" + i.id + "&order=sequence&limit=50").then(function (r) {
      if (state.current !== i.ref) return;
      var rows = r.ok ? r.data.data : [], passed = rows.filter(function (c) { return c.is_passed === true; }).length;
      if (!rows.length) {
        sheet.replaceChildren(h("h3", { text: "Inspection sheet" }),
          h("p", { class: "empty" }, h("b", { text: "No sheet yet." }), " The database opens the commissioning checklist when the installation enters Install."));
        return;
      }
      sheet.replaceChildren(
        h("h3", null, "Inspection sheet", h("span", { class: "h-note", text: passed + " of " + rows.length + " passed · select a check to record its result" })),
        h("ol", { class: "check-list" }, rows.map(function (c, k) { return checkRow(i, c, k + 1); })));
    });
  }
  function checkRow(i, c, no) {
    var picked = null, form = h("form", { class: "check-form", hidden: true, novalidate: true });
    var bPass = h("button", { type: "button", "aria-pressed": "false", text: "Passed" }), bFail = h("button", { type: "button", "aria-pressed": "false", text: "Failed" });
    function pick(v) { picked = v; bPass.setAttribute("aria-pressed", String(v === true)); bFail.setAttribute("aria-pressed", String(v === false)); }
    bPass.addEventListener("click", function () { pick(picked === true ? null : true); });
    bFail.addEventListener("click", function () { pick(picked === false ? null : false); });
    var value = h("input", { type: "number", step: "any", inputmode: "decimal", id: "v-" + c.id, placeholder: c.unit ? unit(c.unit) : "none" });
    var note = h("input", { type: "text", id: "n-" + c.id, placeholder: "What you saw" });
    var eRes = h("p", { class: "field-err" }), eVal = h("p", { class: "field-err" }), box = h("div", { class: "answer-slot" });
    var wild = c.max_value != null ? Number(c.max_value) * 4 + 1 : c.min_value != null ? Number(c.min_value) - 1 : 0;
    form.append(
      h("div", { class: "cf-field" }, h("span", { class: "lab", text: "Result" }), h("div", { class: "toggle", role: "group", "aria-label": "Result" }, bPass, bFail), eRes),
      h("div", { class: "cf-field" }, h("label", { for: "v-" + c.id, text: "Measured" + (c.unit ? ", " + unit(c.unit) : "") }), value, eVal),
      h("div", { class: "cf-field wide" }, h("label", { for: "n-" + c.id, text: "Note" }), note),
      h("div", { class: "cf-try" }, h("span", { text: "Try" }),
        h("button", { type: "button", text: "No result", onclick: function () { pick(null); value.value = ""; } }),
        c.unit ? h("button", { type: "button", text: "Passed, no value", onclick: function () { pick(true); value.value = ""; } }) : null,
        c.unit ? h("button", { type: "button", text: "Passed, " + D.num(wild) + " " + unit(c.unit), onclick: function () { pick(true); value.value = String(wild); } }) : null),
      h("button", { class: "btn solid", type: "submit", text: "Record the result" }),
      box);
    form.addEventListener("submit", function (e) {
      e.preventDefault();
      eRes.textContent = ""; eVal.textContent = ""; value.classList.remove("invalid");
      api("POST", "/" + SLUG + "/actions/checklist_item_record",
        { checklist_item_id: c.id, is_passed: picked, measured_value: value.value === "" ? null : Number(value.value), note: note.value || null }).then(function (r) {
        box.replaceChildren(answer(r, "Recorded. " + (r.ok ? r.data.result : "") + " of this sheet's checks would still be open."));
        if (!r.ok && r.data && r.data.field === "is_passed") eRes.textContent = r.data.detail;
        if (!r.ok && r.data && r.data.field === "measured_value") { eVal.textContent = r.data.detail; value.classList.add("invalid"); }
      });
    });
    var head = h("button", { type: "button", class: "check-head", "aria-expanded": "false" },
      D.box(c.is_passed),
      h("span", { class: "ck-no", text: String(no).padStart(2, "0") }),
      h("span", { class: "ck-item", text: c.item }),
      h("span", { class: "ck-lim", text: limits(c) }),
      h("span", { class: "ck-val", text: c.measured_value != null ? D.num(c.measured_value) + " " + unit(c.unit) : c.is_passed == null ? "not inspected" : c.is_passed ? "passed" : "failed" }),
      h("span", { class: "ck-by", text: c.checked_by ? first(state.users[c.checked_by] || "") + " · " + nice(c.checked_at) : "" }));
    head.addEventListener("click", function () {
      form.hidden = !form.hidden;
      head.setAttribute("aria-expanded", String(!form.hidden));
    });
    return h("li", { class: "check " + (c.is_passed === true ? "pass" : c.is_passed === false ? "fail" : "open"), "data-seq": c.sequence },
      head, c.note ? h("p", { class: "ck-note", text: c.note }) : null, form);
  }

  // ---- invoices: posting one is SORlean's own action; this company's hook answers inside it
  function paneInvoices() {
    var pane = $("pane");
    pane.replaceChildren(h("header", { class: "sheet-head" }, h("div", null, h("p", { class: "kicker", text: "Billing gate" }), h("h2", { text: "Draft invoices" }),
      h("p", { class: "sub", text: "Posting is SORlean's own action. Brightfield's hook runs inside it." }))), h("p", { class: "fine", text: "Loading" }));
    api("GET", "/accounting/journal_entries?type=customer_invoice&state=draft&order=id&limit=50&expand=party_id").then(function (r) {
      if ($("board").getAttribute("data-pane") !== "invoices") return;
      var head = pane.firstChild;
      if (!r.ok) {
        pane.replaceChildren(head, h("section", { class: "block" }, h("h3", { text: "This seat and the invoices" }), answer(r),
          h("p", { class: "fine", text: "The same request, answered for this person's roles. Sign in as the operations manager to post an invoice." })));
        return;
      }
      var rows = r.data.data;
      pane.replaceChildren(head,
        h("section", { class: "block" },
          h("h3", null, "Draft customer invoices", h("span", { class: "h-note", text: state.setting ? "deposit ceiling " + money(state.setting.deposit_ceiling) + " before tax" : rows.length + " drafts" })),
          rows.length ? h("ul", { class: "inv-list" }, rows.map(function (e) {
            var i = state.byRef[e.ref], box = h("div", { class: "answer-slot" });
            return h("li", { class: "inv", "data-ref": e.ref },
              h("div", { class: "inv-row" },
                h("span", { class: "inv-party" }, e.party ? e.party.name : "party " + e.party_id,
                  h("small", null, e.ref ? h("a", { href: "#/sheet/" + e.ref, text: e.ref }) : "no installation", i ? " · at " + LABEL[i.state] : "")),
                h("span", { class: "inv-amt" }, money(e.net_total), h("small", { text: "before tax · " + money(e.gross_total) + " with tax" })),
                h("button", { class: "btn solid", type: "button", text: "Post the invoice", onclick: function () { postInvoice(e, box); } })),
              box);
          })) : h("p", { class: "empty" }, h("b", { text: "No draft invoice." }), " The database returned none for this seat.")));
    });
  }
  function postInvoice(e, box) {
    return api("POST", "/accounting/actions/journal_entry_post", { journal_entry_id: e.id }).then(function (r) {
      if (box) box.replaceChildren(answer(r, "The invoice would be posted as " + (r.ok ? r.data.result : "") + "."));
      return r;
    });
  }

  // ---- test points: one request per refusal, and the moves that pass. The page sends; the database answers.
  function idOf(ref) { return state.known[ref]; }
  function lookup(path, why) {   // a row this seat may not see is looked up with a colleague's seat, so the request can still be sent as this one
    var order = [state.seat].concat(state.seats.filter(function (s) { return s !== state.seat; }));
    function next(k) {
      if (k >= order.length) return Promise.resolve(null);
      return api("GET", path, undefined, { seat: order[k], why: k ? "lookup for " + why : null }).then(function (r) {
        return r.ok && r.data.data.length ? r.data.data[0] : next(k + 1);
      });
    }
    return next(0);
  }
  function advance(ref, to, reason) {
    var body = { installation_id: idOf(ref), to: to };
    if (reason !== undefined) body.reason = reason;
    return api("POST", "/" + SLUG + "/actions/installation_advance", body);
  }
  function record(ref, seq, passed, value) {
    return lookup("/" + SLUG + "/checklist_items?installation_id=" + idOf(ref) + "&sequence=" + seq + "&fields=id&limit=1", "the check").then(function (c) {
      return api("POST", "/" + SLUG + "/actions/checklist_item_record", { checklist_item_id: c ? c.id : 0, is_passed: passed, measured_value: value == null ? null : value });
    });
  }
  function post(ref) {
    return lookup("/accounting/journal_entries?type=customer_invoice&state=draft&ref=" + ref + "&fields=id&limit=1", "the invoice").then(function (e) {
      return api("POST", "/accounting/actions/journal_entry_post", { journal_entry_id: e ? e.id : 0 });
    });
  }
  var PROBES = [
    { id: "TP01", expect: "survey_missing", ref: "BF-1001", title: "Leave survey with no roof survey", sends: "advance BF-1001 to design", run: function () { return advance("BF-1001", "design"); } },
    { id: "TP02", expect: "system_exceeds_roof", ref: "BF-1002", title: "A system too large for the roof", sends: "advance BF-1002 to design", run: function () { return advance("BF-1002", "design"); } },
    { id: "TP03", expect: "stage_skipped", ref: "BF-1003", title: "Skip from survey to install", sends: "advance BF-1003 to install", run: function () { return advance("BF-1003", "install"); } },
    { id: "TP04", expect: "design_incomplete", ref: "BF-1006", title: "Leave design with no panel count", sends: "advance BF-1006 to permit", run: function () { return advance("BF-1006", "permit"); } },
    { id: "TP05", expect: "permit_missing", ref: "BF-1009", title: "Go on the roof with no permit", sends: "advance BF-1009 to install", run: function () { return advance("BF-1009", "install"); } },
    { id: "TP06", expect: "permit_in_future", ref: "BF-1010", title: "A permit approved next week", sends: "advance BF-1010 to install", run: function () { return advance("BF-1010", "install"); } },
    { id: "TP07", expect: "checklist_incomplete", ref: "BF-1014", title: "Commission with checks still open", sends: "advance BF-1014 to commissioned", run: function () { return advance("BF-1014", "commissioned"); } },
    { id: "TP08", expect: "installation_closed", ref: "BF-1018", title: "Move a commissioned installation", sends: "advance BF-1018 to commissioned", run: function () { return advance("BF-1018", "commissioned"); } },
    { id: "TP09", expect: "reason_required", ref: "BF-1007", title: "Cancel without a reason", sends: "advance BF-1007 to cancelled, reason empty · as the manager", run: function () { return advance("BF-1007", "cancelled", ""); } },
    { id: "TP10", expect: "not_installing", ref: "BF-1018", title: "Record a check after commissioning", sends: "record check 20 of BF-1018 as passed, 400 V", run: function () { return record("BF-1018", 20, true, 400); } },
    { id: "TP11", expect: "result_required", ref: "BF-1014", title: "A result that is neither passed nor failed", sends: "record check 40 of BF-1014 with no result", run: function () { return record("BF-1014", 40, null, null); } },
    { id: "TP12", expect: "measurement_required", ref: "BF-1014", title: "Pass a measured check without its value", sends: "record check 40 of BF-1014 as passed, no value", run: function () { return record("BF-1014", 40, true, null); } },
    { id: "TP13", expect: "measurement_out_of_limits", ref: "BF-1014", title: "Pass a check outside its limits", sends: "record check 40 of BF-1014 as passed, 4 Ω", run: function () { return record("BF-1014", 40, true, 4); } },
    { id: "TP14", expect: "invoice_before_commissioning", ref: "BF-1014", title: "Invoice the balance before commissioning", sends: "post the draft invoice of BF-1014 · as the manager", run: function () { return post("BF-1014"); } },
    { id: "TP15", expect: "action_only", ref: "BF-1001", title: "Write the state past the action", sends: "PATCH BF-1001, state commissioned", run: function () { return api("PATCH", "/" + SLUG + "/installations/" + idOf("BF-1001"), { state: "commissioned" }); } },
    { id: "TP16", expect: "permission_denied", ref: "BF-1007", title: "An engineer cancels", sends: "advance BF-1007 to cancelled, with a reason · as an engineer", run: function () { return advance("BF-1007", "cancelled", "Customer withdrew"); } },
    { id: "TP17", expect: "not_found", ref: "BF-1004", title: "Move a colleague's installation", sends: "advance BF-1004 to design · as Owen", run: function () { return advance("BF-1004", "design"); } },
    { id: "OK01", expect: "200", ref: "BF-1003", title: "Surveyed and sized to the roof", sends: "advance BF-1003 to design", run: function () { return advance("BF-1003", "design"); } },
    { id: "OK02", expect: "200", ref: "BF-1011", title: "Permit approved: the crew may start", sends: "advance BF-1011 to install", run: function () { return advance("BF-1011", "install"); } },
    { id: "OK03", expect: "200", ref: "BF-1014", title: "Record a check within its limits", sends: "record check 40 of BF-1014 as passed, 0.3 Ω", run: function () { return record("BF-1014", 40, true, 0.3); } },
    { id: "OK04", expect: "200", ref: "BF-1015", title: "Every check passed: commission", sends: "advance BF-1015 to commissioned", run: function () { return advance("BF-1015", "commissioned"); } },
    { id: "OK05", expect: "200", ref: "BF-1003", title: "A deposit invoice, under the ceiling", sends: "post the draft invoice of BF-1003 · as the manager", run: function () { return post("BF-1003"); } },
    { id: "OK06", expect: "200", ref: "BF-1018", title: "The balance, once commissioned", sends: "post the draft invoice of BF-1018 · as the manager", run: function () { return post("BF-1018"); } }
  ];
  function paneTests() {
    var list = h("ol", { class: "tp-list" });
    function row(p) {
      var box = h("div", { class: "answer-slot" }), got = h("span", { class: "tp-got" });
      var li = h("li", { class: "tp", "data-tp": p.id },
        h("div", { class: "tp-row" },
          h("span", { class: "tp-id", text: p.id }),
          h("span", { class: "tp-what" }, h("b", { text: p.title }), h("small", null, p.sends + " · ", h("a", { href: "#/sheet/" + p.ref, text: "sheet " + p.ref }))),
          h("span", { class: "tp-expect" }, h("small", { text: p.expect === "200" ? "passes as" : "written to trip" }), h("code", { text: p.expect }), got),
          h("button", { class: "btn", type: "button", text: "Probe", onclick: function () { p.go(); } })),
        box);
      p.go = function () {
        if (idOf(p.ref) == null) { got.textContent = "no id known"; return Promise.resolve(); }
        return p.run().then(function (r) {
          var code = r.ok ? "200" : (r.data && r.data.code) || String(r.status);
          li.setAttribute("data-got", code);
          li.classList.toggle("as-written", code === p.expect);
          li.classList.toggle("other", code !== p.expect);
          got.textContent = code === p.expect ? "answered so" : "this seat got " + code;
          box.replaceChildren(answer(r, p.title + ": the database accepted it."));
        });
      };
      return li;
    }
    PROBES.forEach(function (p) { list.appendChild(row(p)); });
    $("pane").replaceChildren(
      h("header", { class: "sheet-head" }, h("div", null, h("p", { class: "kicker", text: "Test points" }), h("h2", { text: "One request per rule" }),
        h("p", { class: "sub", text: "Each probe sends one request as " + first(state.seat.name) + ". The code beside it is the refusal it was written to trip; what comes back is the database's answer for this seat." })),
        h("div", { class: "sheet-state" }, h("button", { class: "btn solid", type: "button", id: "probe-all", text: "Probe all " + PROBES.length, onclick: function () {
          PROBES.reduce(function (chain, p) { return chain.then(function () { return p.go(); }); }, Promise.resolve()).then(function () {
            toast("Probed " + PROBES.length + " test points as " + first(state.seat.name) + ". Nothing was saved.");
          });
        } }))),
      h("section", { class: "block" }, list));
  }

  // ---- routing, seats, title block
  function route() {
    var p = location.hash.replace(/^#\/?/, "").split("/"), tab = p[0] || "sheet";
    if (["sheet", "invoices", "tests", "register"].indexOf(tab) < 0) tab = "sheet";
    if (tab === "sheet" && p[1]) state.current = p[1];
    $("board").setAttribute("data-pane", tab);
    Array.prototype.forEach.call(document.querySelectorAll("#tabs a, #dock a"), function (a) {
      if (a.getAttribute("data-tab") === tab) a.setAttribute("aria-current", "page"); else a.removeAttribute("aria-current");
    });
    Array.prototype.forEach.call(document.querySelectorAll(".reg-row"), function (a) {
      if (a.getAttribute("href") === "#/sheet/" + state.current) a.setAttribute("aria-current", "true"); else a.removeAttribute("aria-current");
    });
    if (tab === "invoices") paneInvoices();
    else if (tab === "tests") paneTests();
    else if (tab === "sheet") paneSheet(state.current);
    if (tab !== "register") window.scrollTo(0, 0);
  }
  function drawSeats() {
    $("seats").replaceChildren.apply($("seats"), state.seats.map(function (s) {
      var c = state.counts[s.login];
      return h("button", { class: "seat", type: "button", role: "radio", "aria-checked": String(s === state.seat), title: s.description, onclick: function () {
        signIn(s).then(function () { toast("Signed in as " + s.name + ": " + state.rows.length + " installations returned."); });
      } },
        h("b", { text: s.kind === "agent" ? "Agent" : first(s.name) }),
        h("small", { text: (c == null ? "·" : c) + " dwg" }));
    }));
  }
  function titleBlock() {
    var perms = (state.me && state.me.permissions) || [], rank = { read: 1, write: 2, admin: 3 };
    function best(domain) {
      return perms.filter(function (p) { return p.domain === domain || p.domain === "*"; }).sort(function (a, b) { return rank[b.level] - rank[a.level]; })[0];
    }
    var s = best(SLUG), a = best("accounting"), roles = (state.me && state.me.roles) || state.seat.roles || [];
    var may = !s ? "Nothing in this domain."
      : s.level === "admin" ? "Move and inspect every installation, set the thresholds, cancel."
      : s.level === "write" ? (s.scope === "own" ? "Move and inspect the installations they are responsible for." : "Move and inspect every installation.")
      : "Read every installation. Change nothing.";
    may += a && a.level !== "read" ? " Post invoices." : a ? " Read invoices." : " No access to invoices.";
    $("tb-role").textContent = roles.filter(function (r) { return r !== "employee"; }).join(", ") + (s ? " · " + s.level + " / " + s.scope : "");
    $("tb-may").textContent = state.seat.name + ". " + may;
  }
  function signIn(seat) {
    state.seat = seat;
    drawSeats();
    return api("GET", "/me").then(function (r) {
      state.me = r.ok ? r.data : null;
      titleBlock();
      return load();
    }).then(route);
  }
  function countSeats() {   // one figure per person: the same request, answered differently by the database
    return Promise.all(state.seats.map(function (s) {
      return api("GET", "/" + SLUG + "/installations?fields=id,ref&limit=200", undefined, { seat: s, why: "count for the seat switch" }).then(function (r) {
        var rows = r.ok ? r.data.data : [];
        state.counts[s.login] = rows.length;
        rows.forEach(function (i) { state.known[i.ref] = i.id; });
        drawSeats();
      });
    }));
  }
  function start() {
    function wire(open) { $("board").classList.toggle("wire-open", open); $("wire-open").setAttribute("aria-expanded", String(open)); }
    $("wire-open").addEventListener("click", function () { wire(!$("board").classList.contains("wire-open")); });
    $("dock-wire").addEventListener("click", function () { wire(true); });
    $("wire-close").addEventListener("click", function () { wire(false); });
    document.addEventListener("keydown", function (e) { if (e.key === "Escape" && $("modal").hidden) wire(false); });
    window.addEventListener("hashchange", route);

    fetch("/heads/index.json").then(function (r) { return r.json(); }).then(function (all) {
      var me = all.filter(function (e) { return e.slug === SLUG; })[0];
      if (!me) return;
      var a = me.adds || {};
      $("adds").textContent = "Added to SORlean for this business: " + a.tables + " tables · " + a.actions + " actions · " + a.hooks + " hook · " + a.roles + " roles · " + a.assertions + " test assertions.";
      if (me.source) $("source").href = me.source;
    }).catch(function () { /* the footer keeps its static text */ });

    fetch("/demo/users?showcase=" + SLUG).then(function (r) { if (!r.ok) throw new Error("no seats"); return r.json(); }).then(function (seats) {
      if (!seats.length) throw new Error("no seats");
      state.seats = seats;
      return countSeats().then(function () {
        return signIn(seats.filter(function (s) { return /owen$/.test(s.login); })[0] || seats[0]);
      });
    }).catch(function () {
      $("pane").replaceChildren(h("div", { class: "empty big" }, h("b", { text: "No demo seats here." }),
        h("p", { text: "This front end signs in with the demo seats of a SORlean showcase. On your own installation it would take your key." })));
    });
  }
  start();
})();
