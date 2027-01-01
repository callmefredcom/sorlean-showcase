// Loudfield Productions: the production office's run sheet on SORlean's API. This file draws the screen and sends
// requests. It holds no rule: what a seat sees, what an action answers and why it is refused all come from the database.
(function () {
  "use strict";
  const SLUG = "festival";
  const $ = (id) => document.getElementById(id);
  const state = { seats: [], seat: null, shows: [], kit: [], bookings: [], cues: [], orders: [], parties: {}, setting: null, showId: null, calls: 0, counts: {} };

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
    kids.flat(Infinity).forEach((c) => { if (c != null && c !== false) el.appendChild(typeof c === "string" ? document.createTextNode(c) : c); });
    return el;
  }
  const pad = (n) => String(n).padStart(2, "0");
  const ms = (ts) => new Date(ts).getTime();
  const hm = (ts) => { const d = new Date(ts); return pad(d.getHours()) + ":" + pad(d.getMinutes()); };
  const dayOf = (ts) => { const d = new Date(ts); return new Date(d.getFullYear(), d.getMonth(), d.getDate()).getTime(); };
  function dayTag(ts) {   // "", "+1D", "−2D": how many calendar days from today
    const n = Math.round((dayOf(ts) - dayOf(Date.now())) / 86400000);
    return n === 0 ? "" : (n > 0 ? "+" : "−") + Math.abs(n) + "D";
  }
  const when = (ts) => new Date(ts).toLocaleString("en-GB", { weekday: "short", day: "numeric", month: "short", hour: "2-digit", minute: "2-digit" });
  function span(msAbs) {   // 2h 40m, 45m, 3d 4h
    const m = Math.floor(Math.abs(msAbs) / 60000), d = Math.floor(m / 1440), hh = Math.floor((m % 1440) / 60), mm = m % 60;
    return d ? d + "d " + hh + "h" : hh ? hh + "h " + pad(mm) + "m" : mm + "m";
  }
  const words = (s) => String(s || "").replace(/_/g, " ");
  const first = (name) => String(name || "").split(" ")[0];
  const money = (n) => "€" + Number(n).toLocaleString("en-GB", { maximumFractionDigits: 0 });
  const showOf = (id) => state.shows.find((s) => s.id === id);
  const kitOf = (id) => state.kit.find((k) => k.id === id);
  const current = () => showOf(state.showId);
  function toast(text, refused) {
    const t = h("div", { class: "toast" + (refused ? " refused" : ""), text: text });
    $("toasts").appendChild(t);
    setTimeout(() => t.remove(), 3600);
  }
  function roleOf(seat) {
    if (seat.kind === "agent") return "AI show caller";
    if (seat.roles.indexOf("festival_manager") >= 0) return "Head of production";
    if (seat.roles.indexOf("festival_crew_chief") >= 0) return "Crew chief";
    return "Reader";
  }

  // ---- the API: every call is logged on the wire
  function api(method, path, body, opts) {
    opts = opts || {};
    const headers = { Authorization: "Bearer " + (opts.key || state.seat.key), Accept: "application/json" };
    if (body !== undefined) headers["Content-Type"] = "application/json";
    const rehearse = method !== "GET";
    if (rehearse) headers.Prefer = "dry-run";
    const t0 = performance.now();
    return fetch(path, { method: method, headers: headers, body: body === undefined ? undefined : JSON.stringify(body) }).then((res) => res.text().then((text) => {
      let data = null;
      try { data = text ? JSON.parse(text) : null; } catch (e) { data = { detail: text.slice(0, 300) }; }
      const out = { ok: res.ok, status: res.status, data: data, rehearsed: res.headers.get("Preference-Applied") === "dry-run" };
      if (!opts.quiet) logCall(method, path, body, out, Math.round(performance.now() - t0), rehearse);
      return out;
    }));
  }
  function logCall(method, path, body, out, took, rehearse) {
    state.calls += 1;
    $("n-wire").textContent = state.calls;
    $("wire-empty").hidden = true;
    const refused = !out.ok, d = out.data || {};
    const curl = "curl -X " + method + " '" + location.origin + path + "' \\\n  -H \"Authorization: Bearer $KEY\"" +
      (rehearse ? " \\\n  -H \"Prefer: dry-run\"" : "") +
      (body !== undefined ? " \\\n  -H \"Content-Type: application/json\" \\\n  -d '" + JSON.stringify(body) + "'" : "");
    const shown = d && Array.isArray(d.data) && d.data.length > 3 ? { data: d.data.slice(0, 3), "…": (d.data.length - 3) + " more rows" } : out.data;
    const copy = h("button", { class: "copy", type: "button", text: "Copy curl", onclick: () => {
      (navigator.clipboard ? navigator.clipboard.writeText(curl) : Promise.reject()).then(() => toast("Copied. Set $KEY to your own API key."), () => toast("Select the text to copy it.", true));
    } });
    const item = h("li", null, h("details", { class: "call" + (refused ? " refused" : ""), open: refused || method !== "GET" },
      h("summary", null,
        h("span", { class: "verb", text: method }),
        h("span", { class: "path", text: path }),
        h("span", { class: "status", text: out.status + " · " + took + " ms" })),
      refused ? h("p", { class: "why" }, h("code", { text: d.code || "error" }), " " + (d.detail || ""))
        : method !== "GET" ? h("p", { class: "why dry", text: out.rehearsed ? "Ran in the database, answered, then rolled back (Prefer: dry-run)." : "Committed." }) : null,
      h("div", { class: "label" }, "Request, as " + state.seat.login, copy),
      h("pre", { text: curl }),
      h("div", { class: "label", text: refused ? "Refusal (application/problem+json)" : "Answer" }),
      h("pre", { text: JSON.stringify(shown, null, 2) })));
    $("calls").insertBefore(item, $("calls").firstChild);
    $("tick-text").textContent = method + " " + path + "  →  " + out.status + (refused ? " " + (d.code || "") : rehearse ? " rehearsed" : "");
    $("ticker").className = "ticker" + (refused ? " refused" : "");
  }

  // an action's answer: what it returned, or the refusal with its code, its message, the way to recover and the field
  function answer(r, title) {
    const d = r.data || {};
    if (r.ok) {
      const res = d && d.result !== undefined ? d.result : d;
      const facts = res && typeof res === "object" ? Object.keys(res).filter((k) => res[k] == null || typeof res[k] !== "object").slice(0, 7).map((k) => h("li", null, h("span", { text: words(k) }), h("b", { text: String(res[k]) }))) : [];
      return h("div", { class: "answer ok", role: "status" },
        h("p", { class: "a-head" }, h("b", { text: title || "Done" }), h("span", { class: "code", text: String(r.status) })),
        facts.length ? h("ul", { class: "facts" }, facts) : null,
        h("p", { class: "hint", text: r.rehearsed ? "Rehearsed: the database ran it and answered, then rolled back. Nothing was kept." : "Saved." }));
    }
    return h("div", { class: "answer refused", role: "alert", "data-code": d.code || String(r.status) },
      h("p", { class: "a-head" }, h("b", { text: r.status === 403 ? "Not allowed" : r.status === 404 ? "Not found for you" : "Refused" }),
        h("span", { class: "code", text: r.status + " " + (d.code || "") })),
      h("p", { class: "msg", text: d.detail || d.title || "" }),
      d.hint ? h("p", { class: "hint", text: d.hint }) : null,
      d.field ? h("p", { class: "field" }, "Field ", h("code", { text: d.field })) : null);
  }

  // ---- data: the same requests for every seat; the database decides what comes back
  function load() {
    const rows = (r) => (r.ok && r.data && r.data.data) || [];
    return Promise.all([
      api("GET", "/" + SLUG + "/shows?order=load_in_at&limit=100"),
      api("GET", "/" + SLUG + "/kits?order=asset_tag&limit=500"),
      api("GET", "/" + SLUG + "/kit_bookings?limit=500"),
      api("GET", "/" + SLUG + "/cues?order=cue_at&limit=500"),
      api("GET", "/sales/sales_orders?limit=50"),
      api("GET", "/" + SLUG + "/settings?limit=1", undefined, { quiet: true }),
      api("GET", "/core/parties?limit=200", undefined, { quiet: true })
    ]).then((r) => {
      state.shows = rows(r[0]); state.kit = rows(r[1]); state.bookings = rows(r[2]); state.cues = rows(r[3]);
      state.orders = rows(r[4]).filter((o) => o.state !== "cancelled");
      state.setting = rows(r[5])[0] || null;
      state.parties = {};
      rows(r[6]).forEach((p) => { state.parties[p.id] = p.name; });
      if (!current()) {   // open on the show that is on site now with the longest run sheet, else the next one to load in
        const now = Date.now(), n = (s) => state.cues.filter((c) => c.show_id === s.id).length;
        const live = state.shows.filter((s) => ms(s.load_in_at) <= now && now < ms(s.load_out_at)).sort((a, b) => n(b) - n(a));
        const next = state.shows.filter((s) => ms(s.load_in_at) > now);
        state.showId = (live[0] || next[0] || state.shows[0] || {}).id || null;
      }
    });
  }

  // ---- the run sheet
  function drawShows() {
    const now = Date.now();
    $("shows").replaceChildren(...state.shows.map((s) => {
      const on = ms(s.load_in_at) <= now && now < ms(s.load_out_at), over = now >= ms(s.load_out_at);
      return h("button", { class: "show-tab" + (on ? " on-site" : ""), type: "button", role: "tab", "aria-selected": String(s.id === state.showId), onclick: () => { state.showId = s.id; $("doors-answer").replaceChildren(); drawSheet(); } },
        h("b", { text: s.code }),
        h("small", { text: s.state === "doors_open" ? "doors open" : on ? "on site" : over ? "over" : ms(s.load_in_at) - now > 86400000 ? "in " + Math.floor((ms(s.load_in_at) - now) / 86400000) + " d" : "in " + span(ms(s.load_in_at) - now) }));
    }));
  }
  function drawHero() {
    const s = current();
    if (!s) {
      $("hero").replaceChildren(h("div", { class: "empty" }, h("b", { text: "No show for this seat" }), "This seat is responsible for no show, so the database returns none."));
      return;
    }
    const cues = state.cues.filter((c) => c.show_id === s.id), done = cues.filter((c) => c.state === "done").length;
    const safety = cues.filter((c) => c.is_safety_critical && c.state !== "done").length;
    const held = state.bookings.filter((b) => b.show_id === s.id).length;
    const doors = cues.find((c) => c.is_doors);
    const total = ms(s.load_out_at) - ms(s.load_in_at), pos = (t) => Math.max(0, Math.min(100, (t - ms(s.load_in_at)) / total * 100));
    const digit = (id) => h("span", { class: "d", id: id, text: "0" });
    $("hero").replaceChildren(
      h("div", { class: "hero-top" },
        h("div", { class: "hero-name" }, h("b", { text: s.code }), h("span", null, s.name, h("small", { text: [state.parties[s.party_id], s.venue].filter(Boolean).join(" · ") }))),
        h("div", { class: "hero-now" }, h("span", { text: "Now" }), h("b", { id: "now", text: "--:--:--" }))),
      h("p", { class: "clock-label", id: "clock-label", text: "To doors" }),
      h("div", { class: "clock", id: "clock", role: "timer", "aria-label": "Time to doors" },
        h("span", { class: "pre" }, h("span", { id: "c-sign", text: "T−" }), h("span", { id: "c-days" })),
        digit("c-h1"), digit("c-h2"), h("span", { class: "colon", text: ":" }), digit("c-m1"), digit("c-m2"), h("span", { class: "colon", text: ":" }), digit("c-s1"), digit("c-s2")),
      h("div", { class: "line", "aria-hidden": "true" },
        h("span", { class: "line-fill", style: "width:" + pos(Date.now()) + "%" }),
        s.doors_at ? h("span", { class: "line-doors", style: "left:" + pos(ms(s.doors_at)) + "%" }) : null),
      h("div", { class: "line-ends" }, h("span", { text: "Load-in " + when(s.load_in_at) }), s.doors_at ? h("span", { class: "mid", text: "Doors " + hm(s.doors_at) }) : null, h("span", { text: "Load-out " + when(s.load_out_at) })),
      h("div", { class: "hero-foot" },
        h("ul", { class: "stats" },
          h("li", null, h("b", { text: done + "/" + cues.length }), "cues done"),
          h("li", { class: safety ? "warn" : "" }, h("b", { text: String(safety) }), "safety open"),
          h("li", null, h("b", { text: String(held) }), "kit held")),
        h("button", { class: "btn go doors", id: "open-doors", type: "button", disabled: !doors, onclick: () => {
          api("POST", "/" + SLUG + "/actions/cue_sign", { cue_id: doors.id, state: "done" }).then((r) => {
            $("doors-answer").replaceChildren(answer(r, s.code + ": doors would be open"));
          });
        } }, "Open doors")));
    tick();
  }
  function tick() {
    const s = current(), now = new Date();
    if ($("now")) $("now").textContent = pad(now.getHours()) + ":" + pad(now.getMinutes()) + ":" + pad(now.getSeconds());
    if (!s || !$("clock")) return;
    let target = s.doors_at ? ms(s.doors_at) : null, label = "To doors", mode = "";
    if (s.state === "doors_open") { target = ms(s.doors_opened_at || s.doors_at); label = "Doors open for"; mode = "open"; }
    else if (target == null) { label = "No doors time set"; }
    else if (target < now.getTime()) { label = "Doors overdue by"; mode = "late"; }
    const diff = target == null ? 0 : Math.abs(target - now.getTime());
    const sec = Math.floor(diff / 1000), d = Math.floor(sec / 86400), hh = pad(Math.floor((sec % 86400) / 3600)), mm = pad(Math.floor((sec % 3600) / 60)), ss = pad(sec % 60);
    $("clock-label").textContent = label;
    $("clock-label").className = "clock-label " + mode;
    $("clock").className = "clock " + mode;
    $("c-sign").textContent = mode === "" ? "T−" : "T+";
    $("c-days").textContent = d ? d + "D" : "";
    [["c-h1", hh[0]], ["c-h2", hh[1]], ["c-m1", mm[0]], ["c-m2", mm[1]], ["c-s1", ss[0]], ["c-s2", ss[1]]].forEach((p) => { if ($(p[0]).textContent !== p[1]) $(p[0]).textContent = p[1]; });
  }
  function cueRow(c) {
    const late = c.state !== "done" && ms(c.cue_at) < Date.now();
    const box = h("div", { class: "ans" });
    const send = (step) => api("POST", "/" + SLUG + "/actions/cue_sign", { cue_id: c.id, state: step }).then((r) => {
      box.replaceChildren(answer(r, step === "ready" ? "Would stand by" : "Would be signed off"));
    });
    return h("li", { class: "cue", "data-state": c.state, "data-cue": String(c.id) },
      h("span", { class: "t" }, hm(c.cue_at), dayTag(c.cue_at) ? h("small", { text: dayTag(c.cue_at) }) : null),
      h("span", { class: "dept", text: words(c.department) }),
      h("span", { class: "title" }, h("span", { class: "tt", text: c.title }),
        c.is_doors ? h("i", { class: "badge doors", text: "Doors" }) : null,
        c.is_safety_critical ? h("i", { class: "badge safety", text: "Safety" }) : null,
        late ? h("i", { class: "badge late", text: "Late " + span(Date.now() - ms(c.cue_at)) }) : null),
      h("span", { class: "st", text: c.state === "done" && c.signed_at ? "Done " + hm(c.signed_at) : c.state }),
      h("span", { class: "acts" }, c.state === "done"
        ? h("button", { class: "btn ghost", type: "button", text: "Sign again", "aria-label": "Sign off again: " + c.title, onclick: () => send("done") })
        : [h("button", { class: "btn", type: "button", text: "Stand by", "aria-label": "Stand by: " + c.title, onclick: () => send("ready") }),
           h("button", { class: "btn go", type: "button", text: "Sign off", "aria-label": "Sign off: " + c.title, onclick: () => send("done") })]),
      box);
  }
  function drawSheet() {
    drawShows(); drawHero();
    const s = current(), cues = s ? state.cues.filter((c) => c.show_id === s.id) : [];
    $("cues").replaceChildren(...(cues.length ? cues.map(cueRow) : s ? [h("li", { class: "empty" }, h("b", { text: "No cue on this run sheet" }))] : []));
  }

  // ---- kit against shows
  function book(k, s, cell, row) {
    api("POST", "/" + SLUG + "/actions/kit_book", { kit_id: k.id, show_id: s.id }).then((r) => {
      const code = r.ok ? "" : (r.data && r.data.code) || "";
      row.classList.toggle("hit", code === "kit_double_booked");
      cell.className = "cell " + (r.ok ? "would" : code === "kit_double_booked" ? "clash" : "no") + (cell.dataset.held ? " was-held" : "");
      cell.querySelector("span").textContent = r.ok ? "OK" : code === "kit_double_booked" ? "Clash" : "No";
      showKitAnswer(row, answer(r, k.asset_tag + " would be held for " + s.code));
    });
  }
  function showKitAnswer(row, node) {
    let next = row.nextElementSibling;
    if (!next || !next.classList.contains("ans-row")) {
      next = h("tr", { class: "ans-row" }, h("td", { colspan: String(state.shows.length + 1) }));
      row.after(next);
    }
    next.firstChild.replaceChildren(node);
  }
  function drawGrid() {
    const now = Date.now();
    if (!state.kit.length) {
      $("grid").replaceChildren(h("div", { class: "empty" }, h("b", { text: "No kit for this seat" }), "The database returned none."));
      return;
    }
    const head = h("tr", null, h("th", { class: "corner", scope: "col" }, "Kit", h("small", { text: state.kit.length + " pieces" })),
      state.shows.map((s) => h("th", { scope: "col", class: "col" + (s.id === state.showId ? " sel" : "") },
        h("b", { text: s.code }), h("small", { text: ms(s.load_in_at) <= now && now < ms(s.load_out_at) ? "now" : now >= ms(s.load_out_at) ? "over" : dayTag(s.load_in_at) || "today" }))));
    const body = [];
    let cat = null;
    state.kit.slice().sort((a, b) => a.category === b.category ? (a.asset_tag < b.asset_tag ? -1 : 1) : a.category < b.category ? -1 : 1).forEach((k) => {
      if (k.category !== cat) {
        cat = k.category;
        body.push(h("tr", { class: "group" }, h("th", { colspan: String(state.shows.length + 1), scope: "colgroup", text: cat })));
      }
      const row = h("tr", { class: "kit-row", "data-state": k.state, "data-kit": String(k.id) });
      row.appendChild(h("th", { scope: "row" }, h("button", { class: "kit-name", type: "button", "aria-label": k.name + ", " + k.asset_tag + ": open", onclick: () => kitCard(k) },
        h("b", { text: k.name }), h("small", null, h("span", { class: "tag", text: k.asset_tag }), k.state !== "available" ? h("i", { class: "kstate " + k.state, text: words(k.state) }) : null))));
      state.shows.forEach((s) => {
        const held = state.bookings.some((b) => b.kit_id === k.id && b.show_id === s.id);
        const cell = h("button", { class: "cell " + (held ? "held" : "free"), type: "button", "data-held": held ? "1" : null, "data-show": s.code,
          "aria-label": (held ? k.asset_tag + " is held for " + s.code + ": book again" : "Book " + k.asset_tag + " for " + s.code) }, h("span", { text: held ? "Held" : "+" }));
        cell.addEventListener("click", () => book(k, s, cell, row));
        row.appendChild(h("td", null, cell));
      });
      body.push(row);
    });
    $("grid").replaceChildren(h("table", { class: "clash-grid" }, h("thead", null, head), h("tbody", null, body)));
    $("kit-note").textContent = "One piece of kit is on one show at a time" + (state.setting ? ", booked at least " + Number(state.setting.min_lead_hours) + " hours before load-in" : "") + ". Hit a cell to book it: the database answers.";
  }

  // a modal: focus kept inside, Escape closes, focus returns to what opened it
  function modal(title, build) {
    const back = $("modal"), opener = document.activeElement;
    const close = () => { back.hidden = true; back.replaceChildren(); document.removeEventListener("keydown", key); if (opener && opener.focus) opener.focus(); };
    const box = h("div", { class: "modal", role: "dialog", "aria-modal": "true", "aria-labelledby": "m-title" }, h("h3", { id: "m-title", text: title }));
    build(box, close);
    function key(e) {
      if (e.key === "Escape") close();
      if (e.key === "Tab") {
        const f = Array.from(box.querySelectorAll("button, input, a[href]")).filter((x) => !x.disabled), i = f.indexOf(document.activeElement);
        e.preventDefault();
        f[(i + (e.shiftKey ? f.length - 1 : 1)) % f.length].focus();
      }
    }
    back.replaceChildren(box);
    back.hidden = false;
    back.onclick = (e) => { if (e.target === back) close(); };
    document.addEventListener("keydown", key);
    (box.querySelector("input") || box.querySelector("button")).focus();
  }
  function kitCard(k) {
    modal(k.name, (box, close) => {
      const reason = h("input", { type: "text", id: "m-reason", autocomplete: "off", placeholder: "Sold, written off, failed inspection" });
      const err = h("p", { class: "err", id: "m-err" }), out = h("div", { class: "ans" });
      const field = h("div", { class: "field" }, h("label", { for: "m-reason", text: "Reason to retire it" }), reason, err);
      const patch = (body, title) => {
        field.classList.remove("invalid"); err.textContent = "";
        api("PATCH", "/" + SLUG + "/kits/" + k.id, body).then((r) => {
          out.replaceChildren(answer(r, title));
          if (!r.ok && r.data && r.data.field === "retired_reason") { field.classList.add("invalid"); err.textContent = r.data.detail || ""; reason.focus(); }
        });
      };
      const on = state.bookings.filter((b) => b.kit_id === k.id).map((b) => (showOf(b.show_id) || {}).code).filter(Boolean);
      box.append(
        h("p", { class: "m-sub" }, h("span", { class: "tag", text: k.asset_tag }), " " + k.category + " · " + words(k.state) + (k.retired_reason ? " · " + k.retired_reason : "")),
        h("p", { class: "m-sub", text: on.length ? "Held for " + on.join(", ") + " (the shows this seat sees)." : "No booking this seat can see." }),
        field,
        h("p", { class: "m-note", text: "Only the head of production retires kit, with a reason, and never while a show to come holds it. The database decides, whoever asks." }),
        out,
        h("div", { class: "m-acts" },
          h("button", { class: "btn go", type: "button", text: "Retire", onclick: () => patch({ state: "retired", retired_reason: reason.value }, k.asset_tag + " would be retired") }),
          h("button", { class: "btn", type: "button", text: "To repair", onclick: () => patch({ state: "in_repair" }, k.asset_tag + " would go to repair") }),
          h("button", { class: "btn", type: "button", text: "In service", onclick: () => patch({ state: "available" }, k.asset_tag + " would be available") }),
          h("button", { class: "btn ghost", type: "button", text: "Close", onclick: close })));
    });
  }

  // ---- the office: orders, and one tap per rule
  function drawOrders() {
    $("orders").replaceChildren(...(state.orders.length ? state.orders.map((o) => {
      const box = h("div", { class: "ans" });
      return h("li", { class: "order", "data-order": String(o.id) },
        h("span", { class: "o-name" }, h("b", { text: o.name || "Quotation" }), h("small", { text: state.parties[o.party_id] || "Customer" })),
        h("span", { class: "o-sum" }, money(o.net_total), h("small", { text: o.state === "confirmed" ? "confirmed" : "quotation" })),
        h("button", { class: "btn", type: "button", text: "Cancel order", "aria-label": "Cancel " + (o.name || "the quotation"), onclick: () => {
          api("POST", "/sales/actions/order_cancel", { order_id: o.id }).then((r) => box.replaceChildren(answer(r, (o.name || "The quotation") + " would be cancelled")));
        } }),
        box);
    }) : [h("li", { class: "empty" }, h("b", { text: "No order for this seat" }), "A crew chief sees the orders they own, and these belong to the head of production. The database returned none.")]));
    if (state.setting) $("orders-note").textContent = "A confirmed order is not cancelled within " + Number(state.setting.cancel_freeze_hours) + " hours of load-in once kit is held for the customer's show.";
  }

  // Picks a row that shows each rule. Choosing a sample is all this does: the request goes out as is, and the
  // database says yes or no.
  function samples() {
    const now = Date.now(), cur = state.showId;
    const mine = (c) => (c.show_id === cur ? 0 : 1);
    const cues = state.cues.slice().sort((a, b) => mine(a) - mine(b));
    const ahead = state.shows.filter((s) => ms(s.load_out_at) > now);
    const farthest = ahead.slice().sort((a, b) => ms(b.load_in_at) - ms(a.load_in_at))[0];
    const nearest = ahead.slice().sort((a, b) => ms(a.load_in_at) - ms(b.load_in_at))[0];
    const bookedOn = (k) => state.bookings.filter((b) => b.kit_id === k.id);
    const spare = state.kit.filter((k) => k.state === "available" && !bookedOn(k).length);
    const overlap = (a, b) => ms(a.load_in_at) < ms(b.load_out_at) && ms(b.load_in_at) < ms(a.load_out_at);
    const earlierOpen = (c) => state.cues.some((q) => q.show_id === c.show_id && q.department === c.department && q.state !== "done" && ms(q.cue_at) < ms(c.cue_at));
    const safetyOpen = (c) => state.cues.some((q) => q.show_id === c.show_id && q.is_safety_critical && q.state !== "done");
    let clash = null;
    state.bookings.forEach((b) => {
      const a = showOf(b.show_id);
      ahead.forEach((s) => { if (a && s.id !== a.id && overlap(a, s) && (!clash || ms(s.load_in_at) > ms(clash.show.load_in_at))) clash = { kit: kitOf(b.kit_id), show: s }; });
    });
    if (!clash && state.bookings.length) {
      const b = state.bookings.slice().sort((x, y) => ms((showOf(y.show_id) || {}).load_in_at) - ms((showOf(x.show_id) || {}).load_in_at))[0];
      clash = { kit: kitOf(b.kit_id), show: showOf(b.show_id) };
    }
    const bookedAhead = state.bookings.map((b) => ({ kit: kitOf(b.kit_id), show: showOf(b.show_id) })).find((x) => x.kit && x.show && ms(x.show.load_out_at) > now && x.kit.state !== "retired");
    const partyNear = (o) => ahead.filter((s) => s.party_id === o.party_id && state.bookings.some((b) => b.show_id === s.id)).map((s) => ms(s.load_in_at)).sort((a, b) => a - b)[0];
    const confirmed = state.orders.filter((o) => o.state === "confirmed");
    const lateOrder = confirmed.filter((o) => partyNear(o) != null).sort((a, b) => partyNear(a) - partyNear(b))[0];
    const freeOrder = confirmed.slice().sort((a, b) => (partyNear(b) || Infinity) - (partyNear(a) || Infinity))[0];
    const sign = (c, step) => c && { say: "cue_sign · " + (showOf(c.show_id) || {}).code + " " + hm(c.cue_at) + " " + c.title, run: () => api("POST", "/" + SLUG + "/actions/cue_sign", { cue_id: c.id, state: step || "done" }) };
    const bk = (k, s) => k && s && { say: "kit_book · " + k.asset_tag + " for " + s.code, run: () => api("POST", "/" + SLUG + "/actions/kit_book", { kit_id: k.id, show_id: s.id }) };
    const kt = (k, body) => k && { say: "PATCH kit " + k.asset_tag + " · " + JSON.stringify(body), run: () => api("PATCH", "/" + SLUG + "/kits/" + k.id, body) };
    const oc = (o) => o && { say: "order_cancel · " + (o.name || "quotation") + " " + (state.parties[o.party_id] || ""), run: () => api("POST", "/sales/actions/order_cancel", { order_id: o.id }) };
    const pending = cues.find((c) => c.state === "pending");
    return {
      trips: [
        ["kit_double_booked", "Book kit that another show holds", clash && bk(clash.kit, clash.show)],
        ["kit_unavailable", "Book kit that is in repair", bk(state.kit.find((k) => k.state === "in_repair"), farthest)],
        ["lead_time_short", "Book kit for the show that loads in first", bk(spare[0], nearest)],
        ["cue_not_ready", "Sign off a cue nobody called ready", sign(pending)],
        ["cue_out_of_order", "Sign off a cue before an earlier one", sign(cues.find((c) => c.state === "ready" && !c.is_doors && earlierOpen(c)))],
        ["cue_already_done", "Sign off a cue twice", sign(cues.find((c) => c.state === "done"))],
        ["safety_cues_open", "Open doors with safety cues open", sign(cues.find((c) => c.is_doors && c.state === "ready" && safetyOpen(c)))],
        ["action_only", "Write a cue's state past the action", pending && { say: "PATCH cue " + pending.title + " · {\"state\":\"done\"}", run: () => api("PATCH", "/" + SLUG + "/cues/" + pending.id, { state: "done" }) }],
        ["reason_required", "Retire kit without a reason", kt(spare[0], { state: "retired", retired_reason: "" })],
        ["kit_still_booked", "Retire kit a show still holds", bookedAhead && kt(bookedAhead.kit, { state: "retired", retired_reason: "Sold" })],
        ["kit_retired", "Put retired kit back in service", kt(state.kit.find((k) => k.state === "retired"), { state: "available" })],
        ["kit_committed", "Cancel an order days before load-in", oc(lateOrder)]
      ],
      passes: [
        ["cue_sign", "Sign off a ready cue, in order", sign(cues.find((c) => c.state === "ready" && !c.is_doors && !earlierOpen(c)))],
        ["cue_sign", "Open doors, every safety cue done", sign(cues.find((c) => c.is_doors && c.state === "ready" && !safetyOpen(c) && !earlierOpen(c)))],
        ["kit_book", "Book spare kit for a later show", bk(spare[0], farthest)],
        ["kits", "Retire spare kit, with a reason", kt(spare[spare.length - 1], { state: "retired", retired_reason: "Sold to another hire company" })],
        ["order_cancel", "Cancel an order well before load-in", oc(freeOrder !== lateOrder ? freeOrder : null)]
      ]
    };
  }
  function drawTrips() {
    const all = samples();
    const item = (t, pass) => {
      const box = h("div", { class: "ans" });
      return h("li", { "data-trip": t[0] },
        h("button", { class: "trip", type: "button", disabled: !t[2], onclick: () => t[2].run().then((r) => box.replaceChildren(answer(r, t[1] + ": it passes"))) },
          h("code", { text: t[0] }), h("b", { text: t[1] }), h("small", { text: t[2] ? t[2].say : "No row for this seat to try it on" })),
        box);
    };
    $("trips").replaceChildren(...all.trips.map((t) => item(t)));
    $("passes").replaceChildren(...all.passes.map((t) => item(t, true)));
  }

  // ---- seats and chrome
  function drawSeats() {
    $("seats").replaceChildren(...state.seats.map((s) => {
      const c = state.counts[s.login];
      return h("button", { class: "seat", type: "button", role: "radio", "aria-checked": String(s === state.seat), "data-login": s.login, onclick: () => signIn(s) },
        h("b", { text: first(s.name) === "Loudfield" ? "Echo" : first(s.name) }),
        h("small", { text: roleOf(s) }),
        h("span", { class: "count", text: c == null ? "·" : c + (c === 1 ? " show" : " shows") }));
    }));
  }
  function drawWho() {
    const s = state.seat;
    $("who").replaceChildren(h("b", { text: s.name + ", " + roleOf(s).toLowerCase() + "." }), " " + s.description + " ",
      h("span", { id: "sees", text: "The database returned " + state.shows.length + " shows, " + state.cues.length + " cues, " + state.kit.length + " pieces of kit, " + state.bookings.length + " bookings and " + state.orders.length + " orders." }));
  }
  function draw() { drawWho(); drawSheet(); drawGrid(); drawOrders(); drawTrips(); }
  function signIn(seat) {
    state.seat = seat; state.showId = null;
    drawSeats();
    $("doors-answer").replaceChildren();
    $("who").textContent = "Signing in as " + seat.login;
    return api("GET", "/me").then(load).then(draw);
  }
  function countSeats() {   // one number per seat: the same request, answered differently by the database
    state.seats.forEach((s) => {
      api("GET", "/" + SLUG + "/shows?limit=100", undefined, { key: s.key, quiet: true }).then((r) => {
        state.counts[s.login] = r.ok ? r.data.data.length : 0;
        drawSeats();
      });
    });
  }
  function start() {
    document.querySelectorAll(".dock .tab[data-view]").forEach((b) => b.addEventListener("click", () => {
      document.body.dataset.view = b.dataset.view;
      window.scrollTo(0, 0);
    }));
    const wire = $("wire");
    let opener = null;
    const closeWire = () => { wire.hidden = true; if (opener) opener.focus(); };
    $("wire-open").addEventListener("click", () => { opener = $("wire-open"); wire.hidden = false; $("wire-close").focus(); });
    $("ticker").addEventListener("click", () => $("wire-open").click());
    $("wire-close").addEventListener("click", closeWire);
    document.addEventListener("keydown", (e) => { if (e.key === "Escape" && !wire.hidden && $("modal").hidden) closeWire(); });
    setInterval(tick, 1000);

    fetch("/heads/index.json").then((r) => r.json()).then((all) => {
      const me = all.find((e) => e.slug === SLUG);
      if (!me) return;
      $("rules").replaceChildren(...(me.rules || []).map((t) => h("li", { text: t })));
      const a = me.adds || {};
      $("adds").textContent = a.tables + " tables · " + a.actions + " actions · " + a.hooks + " hook · " + a.roles + " roles · " + a.assertions + " test assertions";
      if (me.source) $("source").href = me.source;
    }).catch(() => { /* the block keeps its static text */ });

    fetch("/demo/users?showcase=" + SLUG).then((r) => { if (!r.ok) throw new Error("no seats"); return r.json(); }).then((seats) => {
      if (!seats.length) throw new Error("no seats");
      state.seats = seats;
      countSeats();
      signIn(seats[0]);
    }).catch(() => {
      $("who").textContent = "No demo seats here. This front end signs in with the seats of a SORlean showcase; on your own installation it would take your key.";
    });
  }
  start();
})();
