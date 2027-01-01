// Polyglot Yard: a language school's portal on SORlean's API. This file draws screens and sends requests. It holds
// no rule: who sees a course, what an action answers and why it is refused all come from the database. Where it picks
// an example to send (the Rules screen), it only chooses what to ask; the database still decides the answer.
(function () {
  "use strict";
  var SLUG = "langschool", API = "/" + SLUG;
  var $ = function (id) { return document.getElementById(id); };
  var state = { seats: [], seat: null, users: {}, counts: {}, courses: [], enrolments: [], parties: {}, setting: null,
                invoices: null, me: null, about: null, calls: 0, term: "running" };
  var LANG = {
    Spanish: { cls: "es", hi: "¡Hola!" }, French: { cls: "fr", hi: "Bonjour !" }, Italian: { cls: "it", hi: "Ciao!" },
    German: { cls: "de", hi: "Hallo!" }, Dutch: { cls: "nl", hi: "Hoi!" }, Japanese: { cls: "ja", hi: "Konnichiwa!" },
    Portuguese: { cls: "pt", hi: "Olá!" }, English: { cls: "en", hi: "Hello!" }
  };
  var DAYS = ["", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"];
  var STATES = { scheduled: "starting soon", running: "running", finished: "finished", cancelled: "cancelled",
                 enrolled: "has a seat", waitlisted: "waiting list", withdrawn: "withdrawn", certified: "certified" };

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
    for (i = 2; i < arguments.length; i++) add(el, arguments[i]);
    return el;
  }
  function add(el, c) {
    if (c == null || c === false) return;
    if (Array.isArray(c)) c.forEach(function (x) { add(el, x); });
    else el.appendChild(typeof c === "string" || typeof c === "number" ? document.createTextNode(String(c)) : c);
  }
  function iso(d) { return d.getFullYear() + "-" + String(d.getMonth() + 1).padStart(2, "0") + "-" + String(d.getDate()).padStart(2, "0"); }
  function today() { return iso(new Date()); }
  function days(date) { return date ? Math.round((new Date(date + "T00:00:00") - new Date(today() + "T00:00:00")) / 86400000) : null; }
  function nice(date, year) {
    return date ? new Date(date + "T00:00:00").toLocaleDateString("en-GB", year ? { day: "numeric", month: "long", year: "numeric" } : { weekday: "short", day: "numeric", month: "short" }) : "";
  }
  function clock(t) { return t ? String(t).slice(0, 5) : ""; }
  function first(name) { return String(name || "").split(" ")[0]; }
  function money(n) { return "€ " + Number(n).toLocaleString("en-GB", { minimumFractionDigits: 2, maximumFractionDigits: 2 }); }
  function lang(c) { return LANG[c.language] || { cls: "xx", hi: "Hello!" }; }
  function partyName(id) { return (state.parties[id] || {}).name || "Student " + id; }
  function teacher(c) { return state.users[c.owner_id] || "a teacher"; }
  function isCoordinator() { return state.seat.roles.indexOf("langschool_manager") >= 0; }
  function toast(text, refused) {
    var t = h("div", { class: "toast" + (refused ? " refused" : ""), text: text });
    $("toasts").appendChild(t);
    setTimeout(function () { t.remove(); }, 3600);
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
    var curl = "curl -X " + method + " '" + location.origin + path + "' \\\n  -H \"Authorization: Bearer $KEY\"" +
      (rehearse ? " \\\n  -H \"Prefer: dry-run\"" : "") +
      (body !== undefined ? " \\\n  -H \"Content-Type: application/json\" \\\n  -d '" + JSON.stringify(body) + "'" : "");
    var shown = out.data && out.data.data && out.data.data.length > 2
      ? { data: out.data.data.slice(0, 2), "…": (out.data.data.length - 2) + " more rows" } : out.data;
    var copy = h("button", { class: "copy", type: "button", text: "Copy as curl", onclick: function () {
      (navigator.clipboard ? navigator.clipboard.writeText(curl) : Promise.reject()).then(function () { toast("Copied. Put your own key in $KEY."); },
        function () { toast("Select the request and copy it by hand.", true); });
    } });
    var item = h("li", null, h("details", { class: "call" + (refused ? " refused" : ""), open: refused || method !== "GET" },
      h("summary", null,
        h("span", { class: "verb v-" + method.toLowerCase(), text: method }),
        h("span", { class: "path", text: path }),
        h("span", { class: "status", text: out.status + (refused && d.code ? " " + d.code : "") + " · " + ms + " ms" })),
      h("p", { class: "call-note", text: "As " + state.seat.login + (method === "GET" ? "." : out.rehearsed ? ". Ran in the database, answered, then rolled back (Prefer: dry-run)." : ".") }),
      h("div", { class: "call-label" }, "Request", copy),
      h("pre", { text: curl }),
      h("div", { class: "call-label", text: refused ? "Refusal (application/problem+json)" : "Answer" }),
      h("pre", { text: JSON.stringify(shown, null, 2) })));
    $("calls").insertBefore(item, $("calls").firstChild);
    $("ticker-last").textContent = method + " " + path + "  →  " + out.status + (refused && d.code ? " " + d.code : "");
    $("ticker").classList.toggle("refused", refused);
  }

  // ---- data: what this seat may read
  function load() {
    $("screen").replaceChildren(h("div", { class: "loading" }, h("span"), h("span"), h("span")));
    return Promise.all([
      api("GET", API + "/courses?limit=500"),
      api("GET", API + "/enrolments?limit=500"),
      api("GET", API + "/settings"),
      api("GET", "/core/parties?limit=500", undefined, { quiet: true })
    ]).then(function (r) {
      state.courses = r[0].ok ? r[0].data.data : [];
      state.enrolments = r[1].ok ? r[1].data.data : [];
      state.setting = r[2].ok && r[2].data.data.length ? r[2].data.data[0] : null;
      state.invoices = null;
      state.parties = {};
      (r[3].ok ? r[3].data.data : []).forEach(function (p) { state.parties[p.id] = p; });
    });
  }
  function loadInvoices() {   // asked for when a screen needs them: the draft course fee invoices this seat may read
    return api("GET", "/accounting/journal_entries?type=customer_invoice&state=draft&limit=50").then(function (r) {
      state.invoices = r.ok ? { rows: r.data.data, problem: null } : { rows: [], problem: r.data || {} };
    });
  }
  function readsInvoices() {   // from GET /me: whether this seat's roles reach accounting at all
    return ((state.me || {}).permissions || []).some(function (p) { return p.domain === "accounting" || p.domain === "*"; });
  }
  function roster(c) {
    return state.enrolments.filter(function (e) { return e.course_id === c.id; })
      .sort(function (a, b) { return a.enrolled_on < b.enrolled_on ? -1 : a.enrolled_on > b.enrolled_on ? 1 : a.id - b.id; });
  }
  function seats(c) {   // counted for display: the database counts again when it decides
    var r = roster(c);
    return { taken: r.filter(function (e) { return e.state === "enrolled" || e.state === "certified"; }).length,
             waiting: r.filter(function (e) { return e.state === "waitlisted"; }).length };
  }
  function students() {
    return Object.keys(state.parties).map(function (k) { return state.parties[k]; })
      .filter(function (p) { return p.kind === "person" && p.is_customer; })
      .sort(function (a, b) { return a.name < b.name ? -1 : 1; });
  }
  function courseById(id) { return state.courses.filter(function (c) { return String(c.id) === String(id); })[0]; }

  // ---- pieces: stickers, dots, answers
  function sticker(text, cls) { return h("span", { class: "sticker " + (cls || ""), text: text }); }
  function dots(on, held, total, label) {   // stamped, held but missed, still to come
    var row = h("span", { class: "dots", role: "img", "aria-label": label || (on + " of " + total) }), i;
    for (i = 0; i < total; i++) row.appendChild(h("i", { class: i < on ? "on" : i < held ? "miss" : "todo" }));
    return row;
  }
  function whenChip(c) {
    if (c.state === "finished") return sticker("ended " + nice(c.ends_on), "st-finished");
    if (c.state === "cancelled") return sticker("cancelled", "st-cancelled");
    var d = days(c.next_session_on);
    if (c.state === "scheduled") return sticker("starts " + nice(c.starts_on), "st-scheduled");
    if (d < 0) return sticker("late · was due " + nice(c.next_session_on), "st-late");
    if (d === 0) return sticker("tonight · " + clock(c.session_time), "st-today");
    return sticker(nice(c.next_session_on) + " · " + clock(c.session_time), "st-next");
  }
  function courseCard(c) {
    var s = seats(c), l = lang(c);
    return h("a", { class: "course l-" + l.cls + " is-" + c.state, href: "#/course/" + c.id },
      h("span", { class: "course-flag" }, h("b", { text: c.language }), h("span", { class: "lvl", text: c.level })),
      h("span", { class: "course-body" },
        h("span", { class: "course-line" }, whenChip(c)),
        h("span", { class: "course-meta", text: [DAYS[c.weekday] ? DAYS[c.weekday] + "s" : "", clock(c.session_time), c.room].filter(Boolean).join(" · ") }),
        h("span", { class: "course-meta" }, h("b", { text: s.taken + "/" + c.capacity }), " seats",
          s.waiting ? h("span", { class: "wait", text: s.waiting + " waiting" }) : null,
          isCoordinator() || state.seat.kind === "agent" ? h("span", { class: "with", text: "with " + first(teacher(c)) }) : null),
        dots(c.sessions_held, c.sessions_held, c.session_count, c.sessions_held + " of " + c.session_count + " sessions held")));
  }
  // an action's answer: what it returned, or the refusal with its code, its field and the way to recover
  function answer(r, okView) {
    if (r.ok) {
      return h("div", { class: "answer yes" }, okView(r.data ? r.data.result : null),
        h("p", { class: "rehearsed", text: r.rehearsed ? "Rehearsed: the database ran it and answered, then rolled back. Nothing was saved." : "Saved." }));
    }
    var d = r.data || {};
    return h("div", { class: "answer no", role: "alert" },
      h("div", { class: "no-head" },
        h("span", { class: "no-stamp", text: r.status === 403 ? "Not allowed" : r.status === 404 ? "Not found for you" : "Refused" }),
        h("code", { text: r.status + " " + (d.code || "") }),
        d.field ? h("span", { class: "no-field", text: "field: " + d.field }) : null),
      h("p", { class: "no-msg", text: d.detail || "" }),
      d.hint ? h("p", { class: "no-hint", text: d.hint }) : null);
  }
  function put(slot, r, okView) {
    slot.replaceChildren(answer(r, okView));
    slot.scrollIntoView({ block: "nearest", behavior: "smooth" });
    return r;
  }

  // ---- the actions: one request each, and how the answer reads
  var act = {
    enrol: function (c, partyId) { return api("POST", API + "/actions/course_enrol", { course_id: c.id, party_id: partyId }); },
    hold: function (c) { return api("POST", API + "/actions/course_hold_session", { course_id: c.id }); },
    attend: function (e, n) { return api("POST", API + "/actions/enrolment_attend", { enrolment_id: e.id, sessions_attended: n }); },
    certify: function (e) { return api("POST", API + "/actions/enrolment_certify", { enrolment_id: e.id }); },
    withdraw: function (e) { return api("POST", API + "/actions/enrolment_withdraw", { enrolment_id: e.id }); },
    cancel: function (c, reason) { return api("POST", API + "/actions/course_cancel", { course_id: c.id, reason: reason }); },
    patch: function (c, body) { return api("PATCH", API + "/courses/" + c.id, body); },
    post: function (inv) { return api("POST", "/accounting/actions/journal_entry_post", { journal_entry_id: inv.id }); }
  };
  var says = {
    enrol: function (d) {
      return d.state === "waitlisted"
        ? h("div", { class: "result wait" }, h("b", { text: d.course + " is full" }), h("p", { text: d.student + " is number " + d.waitlist_position + " on the waiting list. That is an answer, not a refusal." }))
        : h("div", { class: "result" }, h("b", { text: d.student + " has a seat" }), h("p", { text: d.seats_taken + " of " + d.capacity + " seats taken in " + d.course + "." }));
    },
    hold: function (d) {
      return h("div", { class: "result" }, h("b", { text: "Session " + d.sessions_held + " of " + d.session_count + " recorded" }),
        h("p", { text: d.course + " is " + d.state + "." }), dots(d.sessions_held, d.sessions_held, d.session_count));
    },
    attend: function (d) {
      return h("div", { class: "result" }, h("b", { text: d.sessions_attended + " of " + d.sessions_held + " sessions stamped" }),
        h("p", { text: "That is " + Number(d.attendance_pct) + "% of the whole course." }), dots(d.sessions_attended, d.sessions_held, d.session_count));
    },
    certify: function (d) {
      return h("div", { class: "result" }, h("b", { text: "Certificate " + d.certificate_no }),
        h("p", { text: d.student + ", " + d.language + " " + d.level + ": " + d.sessions_attended + " of " + d.session_count + " sessions (" + Number(d.attendance_pct) + "%)." }),
        h("button", { class: "btn small", type: "button", text: "Show the certificate", onclick: function () { showCertificate(d, true); } }));
    },
    withdraw: function (d) {
      return h("div", { class: "result" }, h("b", { text: "Withdrawn from " + d.course }),
        h("p", { text: d.promoted_student ? d.promoted_student + " was first on the waiting list and gets the seat." : "Nobody was waiting for the seat." }));
    },
    cancel: function (d) {
      return h("div", { class: "result" }, h("b", { text: d.course + " would be cancelled" }), h("p", { text: d.students_released + " students released, the waiting list included." }));
    },
    patch: function () { return h("div", { class: "result" }, h("b", { text: "The database accepted the change" })); },
    post: function (d) { return h("div", { class: "result" }, h("b", { text: "Posted as " + d }), h("p", { text: "Every rule passed, the school's own included: this student holds a seat." })); }
  };

  // ---- the certificate, drawn from the action's answer (or from a certified row)
  function showCertificate(d, rehearsed) {
    var cls = (LANG[d.language] || { cls: "xx" }).cls;
    openModal("Certificate " + d.certificate_no, h("div", { class: "cert l-" + cls },
      h("div", { class: "cert-in" },
        h("div", { class: "cert-top" }, h("span", { text: "Polyglot Yard" }), h("span", { text: d.certificate_no })),
        h("p", { class: "cert-kicker", text: "Certificate of completion" }),
        h("p", { class: "cert-name", text: d.student }),
        h("p", { class: "cert-for" }, "has completed the course", h("b", { text: d.course }), "and reached level"),
        h("div", { class: "cert-level" }, h("span", { class: "cert-seal" }, h("b", { text: d.level }), h("small", { text: d.language }))),
        h("p", { class: "cert-att" }, dots(d.sessions_attended, d.session_count, d.session_count),
          h("span", { text: d.sessions_attended + " of " + d.session_count + " sessions attended · " + Number(d.attendance_pct) + "%" })),
        h("div", { class: "cert-foot" },
          h("span", null, h("em", { class: "cert-sign", text: d.teacher || "The teacher" }), h("small", { text: "Teacher" })),
          h("span", null, h("em", { class: "cert-date", text: nice(d.certified_on, true) }), h("small", { text: "Issued" }))),
        rehearsed ? h("span", { class: "cert-rehearsed", text: "Rehearsed, not saved" }) : null)), "cert-modal");
  }
  function certificateOf(e, c) {   // a certificate already on record, drawn from its rows
    return { certificate_no: e.certificate_no, student: partyName(e.party_id), course: c.name, language: c.language, level: c.level,
             sessions_attended: e.sessions_attended, session_count: c.session_count, attendance_pct: Math.round(1000 * e.sessions_attended / c.session_count) / 10,
             certified_on: e.certified_on, teacher: state.users[c.owner_id] };
  }

  // ---- a modal: focus kept inside, Escape closes, focus returns to what opened it
  function openModal(title, body, cls) {
    var back = $("modal"), opener = document.activeElement;
    var close = h("button", { class: "pill", type: "button", text: "Close" });
    var box = h("div", { class: "modal " + (cls || ""), role: "dialog", "aria-modal": "true", "aria-label": title }, h("div", { class: "modal-bar" }, h("h2", { text: title }), close), body);
    function done() { back.hidden = true; back.replaceChildren(); document.removeEventListener("keydown", key); if (opener && opener.focus) opener.focus(); }
    function key(e) {
      if (e.key === "Escape") done();
      if (e.key === "Tab") {
        var f = Array.prototype.slice.call(box.querySelectorAll("button, input, select, textarea, a[href]")), i = f.indexOf(document.activeElement);
        e.preventDefault();
        f[(i + (e.shiftKey ? f.length - 1 : 1)) % f.length].focus();
      }
    }
    close.addEventListener("click", done);
    back.replaceChildren(box);
    back.hidden = false;
    back.onclick = function (e) { if (e.target === back) done(); };
    document.addEventListener("keydown", key);
    close.focus();
    return done;
  }
  function cancelDialog(c) {
    var reason = h("input", { type: "text", id: "m-reason", placeholder: "Too few students, no teacher, no room" });
    var slot = h("div", { class: "slot" }), err = h("p", { class: "field-err", id: "m-reason-err" });
    var field = h("div", { class: "field" }, h("label", { for: "m-reason", text: "Reason" }), reason, err);
    var go = h("button", { class: "btn danger", type: "button", text: "Cancel the course" });
    go.addEventListener("click", function () {
      field.classList.remove("invalid"); err.textContent = "";
      act.cancel(c, reason.value).then(function (r) {
        put(slot, r, says.cancel);
        if (!r.ok && r.data && r.data.field === "reason") { field.classList.add("invalid"); err.textContent = r.data.detail; }
      });
    });
    openModal("Cancel " + c.name, h("div", { class: "modal-body" },
      h("p", { text: "Its students and its waiting list are released. Only the school coordinator may do this, and never without a reason: the database decides both." }),
      field, h("div", { class: "try" }, h("span", { text: "Try" }),
        h("button", { type: "button", text: "No reason", onclick: function () { reason.value = ""; } }),
        h("button", { type: "button", text: "Too few students", onclick: function () { reason.value = "Too few students"; } })),
      go, slot));
    reason.focus();
  }

  // ---- screens
  function head(title, sub, bubble) {
    return h("div", { class: "screen-head" }, bubble ? h("span", { class: "bubble", text: bubble }) : null, h("h1", { text: title }), sub ? h("p", { text: sub }) : null);
  }
  function empty(title, text) { return h("div", { class: "empty" }, h("b", { text: title }), h("p", { text: text })); }
  function list(cards) { return h("div", { class: "cards" }, cards); }
  function byNext(a, b) { return (a.next_session_on || "") < (b.next_session_on || "") ? -1 : 1; }

  function screenToday() {
    var running = state.courses.filter(function (c) { return c.state === "running"; }).sort(byNext);
    var soon = state.courses.filter(function (c) { return c.state === "scheduled"; }).sort(function (a, b) { return a.starts_on < b.starts_on ? -1 : 1; });
    var seated = state.enrolments.filter(function (e) { return e.state === "enrolled"; }).length;
    var waiting = state.enrolments.filter(function (e) { return e.state === "waitlisted"; }).length;
    var hi = running.length ? lang(running[0]).hi : "Hello!";
    $("screen").replaceChildren(
      head("This week at the Yard", null, hi.replace(/\s?!$/, "") + ", " + first(state.seat.name) + "!"),
      h("div", { class: "tally" },
        h("span", { class: "tally-i t1" }, h("b", { text: String(running.length) }), "courses running"),
        h("span", { class: "tally-i t2" }, h("b", { text: String(seated) }), "students with a seat"),
        h("span", { class: "tally-i t3" }, h("b", { text: String(waiting) }), "on a waiting list"),
        h("span", { class: "tally-i t4" }, h("b", { text: String(soon.length) }), "starting soon")),
      h("h2", { class: "sec", text: "Sessions to record" }),
      running.length ? list(running.map(courseCard)) : empty("No course running for you", state.courses.length ? "Nothing on this list right now." : "The database returned no course for this seat."),
      h("h2", { class: "sec", text: "Starting soon" }),
      soon.length ? list(soon.map(courseCard)) : empty("Nothing planned yet", "The coordinator plans the next term."));
  }

  function screenWeek() {
    var terms = [["running", "This term"], ["scheduled", "Next term"], ["finished", "Finished"], ["cancelled", "Cancelled"]];
    var by = {};
    terms.forEach(function (t) { by[t[0]] = state.courses.filter(function (c) { return c.state === t[0]; }); });
    var rows = by[state.term] || [];
    var cols = [1, 2, 3, 4, 5, 6, 7].filter(function (d) { return d <= 6 || rows.some(function (c) { return c.weekday === d; }); });
    $("screen").replaceChildren(
      head("The week", state.courses.length + " courses on this seat's list, one colour per language."),
      h("div", { class: "chips", role: "group", "aria-label": "Term" }, terms.map(function (t) {
        return h("button", { class: "chip", type: "button", "aria-pressed": String(state.term === t[0]), onclick: function () { state.term = t[0]; screenWeek(); } },
          t[1], h("span", { class: "chip-n", text: String(by[t[0]].length) }));
      })),
      rows.length ? h("div", { class: "week" }, cols.map(function (d) {
        var mine = rows.filter(function (c) { return c.weekday === d; }).sort(function (a, b) { return (a.session_time || "") < (b.session_time || "") ? -1 : 1; });
        return h("section", { class: "day" + (mine.length ? "" : " free") }, h("h2", { text: DAYS[d] }),
          mine.length ? mine.map(slotCard) : h("p", { class: "day-free", text: "no class" }));
      })) : empty("No course here", "Nothing in this group for this seat."));
  }
  function slotCard(c) {
    var s = seats(c), l = lang(c);
    return h("a", { class: "slot-card l-" + l.cls + " is-" + c.state, href: "#/course/" + c.id },
      h("span", { class: "slot-time", text: clock(c.session_time) }),
      h("span", { class: "lvl", text: c.level }),
      h("b", { class: "slot-lang", text: c.language }),
      h("span", { class: "slot-meta", text: c.room + " · " + first(teacher(c)) }),
      h("span", { class: "slot-meta" }, s.taken + "/" + c.capacity + " seats", s.waiting ? " · " + s.waiting + " waiting" : ""),
      dots(c.sessions_held, c.sessions_held, c.session_count, c.sessions_held + " of " + c.session_count + " sessions held"));
  }

  function rosterRow(e, c, withWithdraw) {
    var slot = h("div", { class: "slot" });
    var dotsBox = h("span", { class: "row-dots" }, dots(e.sessions_attended, c.sessions_held, c.session_count, e.sessions_attended + " of " + c.sessions_held + " held sessions attended"));
    var stamp = h("button", { class: "btn small stamp", type: "button", text: "Stamp +1", onclick: function () {
      act.attend(e, e.sessions_attended + 1).then(function (r) {
        put(slot, r, says.attend);
        if (r.ok) dotsBox.replaceChildren(h("span", { class: "fresh" }, dots(r.data.result.sessions_attended, r.data.result.sessions_held, r.data.result.session_count)));
      });
    } });
    var cert = h("button", { class: "btn small", type: "button", text: "Certificate", onclick: function () {
      act.certify(e).then(function (r) { put(slot, r, says.certify); if (r.ok) showCertificate(r.data.result, true); });
    } });
    var out = withWithdraw ? h("button", { class: "btn small ghost", type: "button", text: "Withdraw", onclick: function () { act.withdraw(e).then(function (r) { put(slot, r, says.withdraw); }); } }) : null;
    var view = e.state === "certified" ? h("button", { class: "btn small ghost", type: "button", text: "View " + e.certificate_no, onclick: function () { showCertificate(certificateOf(e, c), false); } }) : null;
    return h("li", { class: "row is-" + e.state },
      h("span", { class: "row-name" }, h("b", { text: partyName(e.party_id) }), sticker(STATES[e.state] || e.state, "st-" + e.state)),
      h("span", { class: "row-att" }, dotsBox, h("span", { class: "row-n", text: e.sessions_attended + "/" + c.session_count })),
      h("span", { class: "row-acts" }, stamp, cert, out, view),
      slot);
  }

  function screenCourse(id) {
    var c = courseById(id);
    if (!c) {
      $("screen").replaceChildren(h("a", { class: "back", href: "#/week", text: "‹ The week" }),
        empty("No such course for you", "It may be a colleague's. The database says the same whether a course is missing or hidden."));
      return;
    }
    var l = lang(c), s = seats(c), r = roster(c), all = students();
    var holdSlot = h("div", { class: "slot" }), enrolSlot = h("div", { class: "slot" }), endSlot = h("div", { class: "slot" });
    var inCourse = {};
    r.forEach(function (e) { if (e.state !== "withdrawn") inCourse[e.party_id] = true; });
    var select = h("select", { id: "f-student" }, all.map(function (p) { return h("option", { value: p.id, text: p.name + (inCourse[p.id] ? " (in this course)" : "") }); }));
    var fresh = all.filter(function (p) { return !inCourse[p.id]; })[0], here = all.filter(function (p) { return inCourse[p.id]; })[0];
    if (fresh) select.value = fresh.id;
    var err = h("p", { class: "field-err" }), field = h("div", { class: "field" }, h("label", { for: "f-student", text: "Student" }), select, err);
    var form = h("form", { class: "enrol", novalidate: true }, field,
      h("div", { class: "try" }, h("span", { text: "Try" }),
        fresh ? h("button", { type: "button", text: "Someone new", onclick: function () { select.value = fresh.id; } }) : null,
        here ? h("button", { type: "button", text: "Someone already here", onclick: function () { select.value = here.id; } }) : null),
      h("button", { class: "btn primary", type: "submit", text: "Ask for a seat" }), enrolSlot);
    form.addEventListener("submit", function (ev) {
      ev.preventDefault();
      field.classList.remove("invalid"); err.textContent = "";
      act.enrol(c, Number(select.value)).then(function (res) {
        put(enrolSlot, res, says.enrol);
        if (!res.ok && res.data && res.data.field === "party_id") { field.classList.add("invalid"); err.textContent = res.data.detail; }
      });
    });
    var chairs = h("span", { class: "chairs", role: "img", "aria-label": s.taken + " of " + c.capacity + " seats taken" }), i;
    for (i = 0; i < c.capacity; i++) chairs.appendChild(h("i", { class: i < s.taken ? "on" : "" }));
    $("screen").replaceChildren(
      h("a", { class: "back", href: "#/week", text: "‹ The week" }),
      h("div", { class: "course-hero l-" + l.cls },
        h("span", { class: "bubble", text: l.hi }),
        h("h1", null, c.language, h("span", { class: "lvl big", text: c.level })),
        h("p", { class: "hero-name", text: c.name }),
        h("p", { class: "hero-facts" },
          h("span", { text: (DAYS[c.weekday] || "") + "s " + clock(c.session_time) }), h("span", { text: c.room }),
          h("span", { text: "with " + teacher(c) }), h("span", { text: nice(c.starts_on) + " to " + nice(c.ends_on) })),
        h("p", { class: "hero-state" }, sticker(STATES[c.state], "st-" + c.state), whenChip(c)),
        c.cancel_reason ? h("p", { class: "hero-reason", text: "Cancelled: " + c.cancel_reason }) : null),
      h("div", { class: "panels" },
        h("section", { class: "panel" },
          h("h2", { text: "Sessions" }),
          h("p", { class: "panel-fig" }, h("b", { text: c.sessions_held + " of " + c.session_count }), " held"),
          dots(c.sessions_held, c.sessions_held, c.session_count, c.sessions_held + " of " + c.session_count + " sessions held"),
          h("button", { class: "btn primary", type: "button", text: "Record a session", onclick: function () { act.hold(c).then(function (res) { put(holdSlot, res, says.hold); }); } }),
          holdSlot),
        h("section", { class: "panel" },
          h("h2", { text: "Seats" }),
          h("p", { class: "panel-fig" }, h("b", { text: s.taken + " of " + c.capacity }), " taken", s.waiting ? h("span", { class: "wait", text: s.waiting + " waiting" }) : null),
          chairs, form)),
      h("section", { class: "panel wide" },
        h("h2", { text: "Students" }),
        h("p", { class: "legend" }, h("span", { class: "dots" }, h("i", { class: "on" })), "attended", h("span", { class: "dots" }, h("i", { class: "miss" })), "missed", h("span", { class: "dots" }, h("i", { class: "todo" })), "to come"),
        r.length ? h("ul", { class: "rows" }, r.map(function (e) { return rosterRow(e, c, true); })) : empty("Nobody yet", "No student has asked for a seat in this course.")),
      h("section", { class: "panel wide quiet" },
        h("h2", { text: "Other ways in" }),
        h("p", { text: "The same database answers whatever the page sends, so these buttons are offered to everyone." }),
        h("div", { class: "acts" },
          h("button", { class: "btn", type: "button", text: "Cancel this course…", onclick: function () { cancelDialog(c); } }),
          h("button", { class: "btn ghost", type: "button", text: "Write the state directly", onclick: function () { act.patch(c, { state: "finished" }).then(function (res) { put(endSlot, res, says.patch); }); } }),
          h("button", { class: "btn ghost", type: "button", text: "Add 20 seats directly", onclick: function () { act.patch(c, { capacity: c.capacity + 20 }).then(function (res) { put(endSlot, res, says.patch); }); } })),
        endSlot));
  }

  function screenCertificates() {
    var done = state.courses.filter(function (c) { return c.state === "finished"; }).sort(function (a, b) { return a.ends_on < b.ends_on ? 1 : -1; });
    var pct = state.setting ? Number(state.setting.certificate_attendance_pct) : null;
    $("screen").replaceChildren(
      head("Certificates", pct == null ? "Finished courses and their students." : "A certificate takes a finished course and " + pct + "% of its sessions attended. The database checks both; this page only asks."),
      done.length ? h("div", { class: "terms" }, done.map(function (c) {
        var r = roster(c);
        return h("section", { class: "panel wide term l-" + lang(c).cls },
          h("a", { class: "term-head", href: "#/course/" + c.id }, h("b", { text: c.language }), h("span", { class: "lvl", text: c.level }), h("span", { text: c.name.split(", ")[1] || "" }),
            h("span", { class: "term-sub", text: "ended " + nice(c.ends_on) + " · " + r.filter(function (e) { return e.state === "certified"; }).length + " certified" })),
          h("ul", { class: "rows" }, r.map(function (e) { return rosterRow(e, c, false); })));
      })) : empty("No finished course for you", "Certificates are issued after a course's last session."));
  }

  function screenFees() {
    if (!state.invoices) { loadInvoices().then(screenFees); return; }
    var inv = state.invoices;
    $("screen").replaceChildren(
      head("Course fees", "Draft invoices, waiting to be posted. SORlean posts an invoice; the school's own rule is asked first: no fee for a student without a seat."),
      inv.problem ? h("div", { class: "answer no" },
          h("div", { class: "no-head" }, h("span", { class: "no-stamp", text: "Not for this seat" }), h("code", { text: (inv.problem.status || 403) + " " + (inv.problem.code || "") })),
          h("p", { class: "no-msg", text: inv.problem.detail || "" }), inv.problem.hint ? h("p", { class: "no-hint", text: inv.problem.hint }) : null,
          h("p", { class: "no-hint", text: "Invoices are the coordinator's. Switch seat to see them." }))
        : inv.rows.length ? h("ul", { class: "rows fees" }, inv.rows.map(function (m) {
          var slot = h("div", { class: "slot" }), who = h("b", { text: partyName(m.party_id) });
          return h("li", { class: "row fee" },
            h("span", { class: "row-name" }, who, h("span", { class: "fee-ref", text: m.ref || "Course fee" })),
            h("span", { class: "fee-total", text: money(m.gross_total) }),
            h("span", { class: "row-acts" }, h("button", { class: "btn small primary", type: "button", text: "Post invoice", onclick: function () {
              act.post(m).then(function (r) { put(slot, r, says.post); who.classList.toggle("flagged", !r.ok && r.data && r.data.field === "party_id"); });
            } })),
            slot);
        })) : empty("No draft invoice", "Nothing to post for this seat."));
  }

  // The rule book: each rule with an example to send. find() picks what to ask from the rows on screen; the database answers.
  function open(c) { return c.state === "scheduled" || c.state === "running"; }
  function newcomer(c) {
    var taken = {};
    roster(c).forEach(function (e) { if (e.state !== "withdrawn") taken[e.party_id] = true; });
    return students().filter(function (p) { return !taken[p.id]; }).reverse()[0];
  }
  function pickEnrolment(test) {
    var i, c;
    for (i = 0; i < state.enrolments.length; i++) {
      c = courseById(state.enrolments[i].course_id);
      if (c && test(state.enrolments[i], c)) return { e: state.enrolments[i], c: c };
    }
    return null;
  }
  function pickCourse(test) { return state.courses.filter(test)[0] || null; }
  function enrolTry(test) {
    return function () {
      var c = pickCourse(test), p = c && newcomer(c);
      return c && p ? { text: "Enrol " + p.name + " in " + c.name, run: function () { return act.enrol(c, p.id); }, says: says.enrol } : null;
    };
  }
  function rules() {
    var cut = state.setting ? state.setting.enrol_cutoff_sessions : null, pct = state.setting ? Number(state.setting.certificate_attendance_pct) : null;
    var more = function (c) { return cut != null && c.sessions_held > cut; };
    return [
      { title: "A seat, or the waiting list", text: "Enrolling is one action. A free seat enrols the student; a full course puts them on the waiting list, which is an answer and not a refusal.", tries: [
        ["A course with a free seat", enrolTry(function (c) { return open(c) && !more(c) && seats(c).taken < c.capacity; })],
        ["A full course", enrolTry(function (c) { return open(c) && !more(c) && seats(c).taken >= c.capacity; })]] },
      { title: "Nobody twice, nobody late", text: "A student is in a course once. A finished or cancelled course takes nobody" + (cut == null ? "." : ", and neither does a course that has held more than " + cut + " sessions."), tries: [
        ["Enrol someone twice", function () {
          var x = pickEnrolment(function (e, c) { return open(c) && e.state === "enrolled"; });
          return x ? { text: "Enrol " + partyName(x.e.party_id) + " in " + x.c.name + " again", run: function () { return act.enrol(x.c, x.e.party_id); }, says: says.enrol } : null;
        }],
        ["A finished course", enrolTry(function (c) { return c.state === "finished"; })],
        ["A cancelled course", enrolTry(function (c) { return c.state === "cancelled"; })],
        ["After the cut-off", enrolTry(function (c) { return c.state === "running" && more(c); })]] },
      { title: "The first in line gets the seat", text: "When a student with a seat withdraws, the seat goes to whoever has waited longest.", tries: [
        ["Withdraw from a full course", function () {
          var x = pickEnrolment(function (e, c) { return open(c) && e.state === "enrolled" && seats(c).waiting > 0; });
          return x ? { text: "Withdraw " + partyName(x.e.party_id) + " from " + x.c.name, run: function () { return act.withdraw(x.e); }, says: says.withdraw } : null;
        }]] },
      { title: "Sessions are recorded as they are held", text: "The first session starts a course, the last one finishes it, and none is recorded before the start date.", tries: [
        ["A course that has not started", function () {
          var c = pickCourse(function (c) { return c.state === "scheduled"; });
          return c ? { text: "Record a session of " + c.name, run: function () { return act.hold(c); }, says: says.hold } : null;
        }],
        ["A running course", function () {
          var c = pickCourse(function (c) { return c.state === "running"; });
          return c ? { text: "Record a session of " + c.name, run: function () { return act.hold(c); }, says: says.hold } : null;
        }]] },
      { title: "Stamps never outrun the sessions", text: "Attendance is stamped per student by the course's teacher, and is never higher than the sessions held. A student on the waiting list has none.", tries: [
        ["One stamp too many", function () {
          var x = pickEnrolment(function (e, c) { return c.state === "running" && e.state === "enrolled"; });
          return x ? { text: "Stamp " + (x.c.sessions_held + 1) + " sessions for " + partyName(x.e.party_id) + " (" + x.c.sessions_held + " held)", run: function () { return act.attend(x.e, x.c.sessions_held + 1); }, says: says.attend } : null;
        }],
        ["A fair stamp", function () {
          var x = pickEnrolment(function (e, c) { return c.state === "running" && e.state === "enrolled" && e.sessions_attended < c.sessions_held; });
          return x ? { text: "Stamp " + (x.e.sessions_attended + 1) + " sessions for " + partyName(x.e.party_id), run: function () { return act.attend(x.e, x.e.sessions_attended + 1); }, says: says.attend } : null;
        }],
        ["Someone on the waiting list", function () {
          var x = pickEnrolment(function (e) { return e.state === "waitlisted"; });
          return x ? { text: "Stamp 1 session for " + partyName(x.e.party_id) + ", waiting for " + x.c.name, run: function () { return act.attend(x.e, 1); }, says: says.attend } : null;
        }]] },
      { title: "A certificate is earned", text: "It takes a finished course" + (pct == null ? "" : " and " + pct + "% of its sessions attended") + ". Otherwise the database refuses, with the figures. It is issued once.", tries: [
        ["Before the course ends", certTry(function (e, c) { return c.state === "running" && e.state === "enrolled"; })],
        ["Too few sessions", certTry(function (e, c) { return c.state === "finished" && e.state === "enrolled"; }, 1)],
        ["Enough sessions", certTry(function (e, c) { return c.state === "finished" && e.state === "enrolled"; }, -1)],
        ["A second time", certTry(function (e) { return e.state === "certified"; })]] },
      { title: "Only the coordinator cancels, with a reason", text: "A teacher may not cancel a course. The coordinator may, and says why; the students are released.", tries: [
        ["Without a reason", function () {
          var c = pickCourse(function (c) { return c.state === "scheduled"; });
          return c ? { text: "Cancel " + c.name + " with an empty reason", run: function () { return act.cancel(c, ""); }, says: says.cancel } : null;
        }],
        ["With a reason", function () {
          var c = state.courses.filter(function (c) { return c.state === "scheduled"; }).sort(function (a, b) { return seats(a).taken - seats(b).taken; })[0];
          return c ? { text: "Cancel " + c.name + ": too few students", run: function () { return act.cancel(c, "Too few students"); }, says: says.cancel } : null;
        }]] },
      { title: "No way around the actions", text: "A course's state only moves through its actions, and its seats are the coordinator's to plan: a direct write is refused for everyone else.", tries: [
        ["Write the state directly", function () {
          var c = pickCourse(function (c) { return c.state === "running"; });
          return c ? { text: "PATCH " + c.name + " to finished", run: function () { return act.patch(c, { state: "finished" }); }, says: says.patch } : null;
        }],
        ["Add seats directly", function () {
          var c = pickCourse(function (c) { return c.state === "running"; });
          return c ? { text: "PATCH " + c.name + " to " + (c.capacity + 20) + " seats", run: function () { return act.patch(c, { capacity: c.capacity + 20 }); }, says: says.patch } : null;
        }]] },
      { title: "No fee without a seat", text: "SORlean posts the invoice; the school's hook on that event refuses a course fee for a student who holds no seat in the course.", tries:
        (state.invoices ? state.invoices.rows : []).map(function (m) {
          return [first(partyName(m.party_id)) + "'s invoice", function () { return { text: "Post the invoice of " + partyName(m.party_id) + " (" + (m.ref || "course fee") + ")", run: function () { return act.post(m); }, says: says.post }; }];
        }) }
    ];
  }
  function certTry(test, order) {   // order: 1 = the fewest sessions attended, -1 = the most
    return function () {
      var all = state.enrolments.filter(function (e) { var c = courseById(e.course_id); return c && test(e, c); });
      if (order) all.sort(function (a, b) { return order * (a.sessions_attended / courseById(a.course_id).session_count - b.sessions_attended / courseById(b.course_id).session_count); });
      var e = all[0], c = e && courseById(e.course_id);
      return e ? { text: "Issue the certificate of " + partyName(e.party_id) + " for " + c.name + " (" + e.sessions_attended + " of " + c.session_count + " sessions)",
                   run: function () { return act.certify(e); }, says: says.certify, cert: true } : null;
    };
  }
  function screenRules() {
    if (!state.invoices && readsInvoices()) { loadInvoices().then(screenRules); return; }
    $("screen").replaceChildren(
      head("The rule book", "What the school asked for, and a button to test each rule as " + first(state.seat.name) + ". The page picks an example; the database gives the answer."),
      h("div", { class: "rulebook" }, rules().map(function (rule, n) {
        var slot = h("div", { class: "slot" });
        return h("section", { class: "rule r" + (n % 4) },
          h("span", { class: "rule-n", text: String(n + 1) }),
          h("h2", { text: rule.title }), h("p", { text: rule.text }),
          h("div", { class: "try" }, h("span", { text: "Try" }), rule.tries.length ? rule.tries.map(function (t) {
            return h("button", { type: "button", text: t[0], onclick: function () {
              var x = t[1]();
              if (!x) { slot.replaceChildren(h("div", { class: "answer none" }, h("p", { text: "Nothing on " + first(state.seat.name) + "'s list to try this on: the database showed this seat no such row. Switch seat." }))); return; }
              x.run().then(function (r) {
                slot.replaceChildren(h("p", { class: "sent", text: "Sent: " + x.text }), answer(r, x.says));
                slot.scrollIntoView({ block: "nearest", behavior: "smooth" });
                if (r.ok && x.cert) showCertificate(r.data.result, true);
              });
            } });
          }) : h("em", { text: "no invoice on this seat's list" })),
          slot);
      })));
  }

  function screenAbout() {
    var a = state.about || {}, adds = a.adds || {};
    $("screen").replaceChildren(
      head("About this example", "Polyglot Yard is a made-up evening language school, built to show one thing: the interface is optional."),
      h("div", { class: "about" },
        h("section", { class: "panel" }, h("h2", { text: "What you are looking at" }),
          h("p", { text: "A portal for the school's teachers and coordinator, on the phone they check on the tram. It is static HTML, CSS and JavaScript, and it holds no rule. Every screen is a request to SORlean's API; every refusal is the database's own answer, shown as it came." }),
          h("p", { text: "You act through demo seats. Their writes carry Prefer: dry-run, so each action runs for real, answers, and is rolled back." }),
          h("div", { class: "acts" },
            h("a", { class: "btn primary", href: a.source || $("source").href, rel: "noopener", text: "Read the SQL" }),
            h("a", { class: "btn", href: "/showcase", text: "All examples" }),
            h("a", { class: "btn ghost", href: "/", text: "What is SORlean" }))),
        h("section", { class: "panel" }, h("h2", { text: "Added to SORlean for this school" }),
          h("ul", { class: "ticks" }, (a.rules || []).map(function (t) { return h("li", { text: t }); })),
          adds.tables ? h("p", { class: "adds", text: adds.tables + " tables · " + adds.actions + " actions · " + adds.hooks + " hook · " + adds.roles + " roles · " + adds.assertions + " test assertions" }) : null),
        h("section", { class: "panel" }, h("h2", { text: "Set in" }),
          h("p", { text: "Fredoka, Figtree, Caveat and DM Mono, open-source typefaces under the SIL Open Font License, served from this installation." }))));
  }

  // ---- routing, seats, chrome
  function route() {
    var p = location.hash.replace(/^#\/?/, "").split("/"), tab = p[0] || "today";
    Array.prototype.forEach.call(document.querySelectorAll("#nav a"), function (a) {
      if (a.dataset.tab === (tab === "course" ? "week" : tab)) a.setAttribute("aria-current", "page"); else a.removeAttribute("aria-current");
    });
    if (!state.seat) return;
    if (tab === "course") screenCourse(p[1]);
    else if (tab === "week") screenWeek();
    else if (tab === "certificates") screenCertificates();
    else if (tab === "fees") screenFees();
    else if (tab === "rules") screenRules();
    else if (tab === "about") screenAbout();
    else screenToday();
    window.scrollTo(0, 0);
  }
  function roleOf(s) {
    return s.kind === "agent" ? ["AI agent", "reads every course, student and invoice; every action it tries is refused."]
      : s.roles.indexOf("langschool_manager") >= 0 ? ["Coordinator", "sees every course, plans and cancels them, and posts the course fees."]
      : ["Teacher", "sees their own courses only: enrols students, records sessions, stamps attendance and issues certificates."];
  }
  function drawSeats() {
    $("seats").replaceChildren.apply($("seats"), state.seats.map(function (s, i) {
      var n = state.counts[s.login];
      return h("button", { class: "seat s" + i, type: "button", role: "radio", "aria-checked": String(s === state.seat), onclick: function () { if (s !== state.seat) signIn(s); } },
        h("span", { class: "face", "aria-hidden": "true", text: s.kind === "agent" ? "AI" : first(s.name).charAt(0) }),
        h("b", { text: s.kind === "agent" ? "Agent" : first(s.name) }),
        h("small", { text: roleOf(s)[0] }),
        h("span", { class: "seat-n", text: n == null ? "…" : n + " courses" }));
    }));
    if (state.seat) $("seat-note").replaceChildren(h("b", { text: state.seat.name + ", " + roleOf(state.seat)[0].toLowerCase() + ": " }), roleOf(state.seat)[1] + " PostgreSQL decides that, not this page.");
  }
  function signIn(seat) {
    state.seat = seat;
    drawSeats();
    api("GET", "/me").then(function (r) { state.me = r.ok ? r.data : null; return load(); }).then(route);
  }
  function lookAround() {   // one figure per seat, and who the teachers are: the same requests, answered differently
    state.seats.forEach(function (s) {
      api("GET", API + "/courses?limit=500", undefined, { key: s.key, quiet: true }).then(function (r) { state.counts[s.login] = r.ok ? r.data.data.length : 0; drawSeats(); });
    });
    return Promise.all(state.seats.map(function (s) {
      return api("GET", "/me", undefined, { key: s.key, quiet: true }).then(function (r) { if (r.ok && r.data.user) state.users[r.data.user.id] = s.name; });
    }));
  }
  function wire(show) {
    $("wire").hidden = !show;
    document.body.classList.toggle("wire-on", show);
    (show ? $("wire-close") : $("wire-open")).focus();
  }
  function start() {
    $("wire-open").addEventListener("click", function () { wire(true); });
    $("ticker").addEventListener("click", function () { wire(true); });
    $("wire-close").addEventListener("click", function () { wire(false); });
    document.addEventListener("keydown", function (e) { if (e.key === "Escape" && !$("wire").hidden && $("modal").hidden) wire(false); });
    window.addEventListener("hashchange", route);

    fetch("/heads/index.json").then(function (r) { return r.json(); }).then(function (all) {
      state.about = all.filter(function (e) { return e.slug === SLUG; })[0] || null;
      if (state.about && state.about.source) $("source").href = state.about.source;
      if (location.hash.indexOf("about") >= 0 && state.seat) route();
    }).catch(function () { /* the About screen keeps its static text */ });

    fetch("/demo/users?showcase=" + SLUG).then(function (r) { if (!r.ok) throw new Error("no seats"); return r.json(); }).then(function (list) {
      if (!list.length) throw new Error("no seats");
      state.seats = list;
      return lookAround().then(function () { signIn(list[0]); });
    }).catch(function () {
      $("screen").replaceChildren(empty("No demo seats here", "This portal signs in with the demo seats of a SORlean showcase. On your own installation it would take your key."));
    });
  }
  start();
})();
