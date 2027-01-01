// The Borrowing Shed: a desk terminal on SORlean's API. This file reads a command line, sends requests and prints the
// answers. It holds no rule: who may borrow, what a late return costs and why something is refused all come from the
// database. What it does decide is display only: which rows a screen lists, how a date reads, what a key is called.
(function () {
  "use strict";
  var SLUG = "toollibrary";
  var $ = function (id) { return document.getElementById(id); };
  var S = { seats: [], seat: null, me: null, tools: [], loans: [], members: [], parties: {}, orders: [], lines: {},
            users: {}, counts: {}, calls: 0, history: [], hpos: 0, about: null };
  var narrow = window.matchMedia("(max-width: 900px)");
  var touch = window.matchMedia("(pointer: coarse)");

  // ---- small helpers
  function h(tag, attrs) {
    var el = document.createElement(tag), i, k;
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
    else el.appendChild(typeof c === "object" ? c : document.createTextNode(String(c)));
  }
  function iso(d) { return d.getFullYear() + "-" + String(d.getMonth() + 1).padStart(2, "0") + "-" + String(d.getDate()).padStart(2, "0"); }
  function today() { return iso(new Date()); }
  function addDays(n) { var d = new Date(); d.setDate(d.getDate() + n); return iso(d); }
  function days(date) { return date ? Math.round((new Date(date + "T00:00:00") - new Date(today() + "T00:00:00")) / 86400000) : null; }
  function nice(date, short) {
    if (!date) return "none";
    return new Date(date + "T00:00:00").toLocaleDateString("en-GB", short ? { day: "2-digit", month: "short" } : { day: "2-digit", month: "short", year: "numeric" });
  }
  function money(n) { return "£" + Number(n || 0).toFixed(2); }
  function first(name) { return String(name || "").split(/[ ,]/)[0]; }
  function plural(n, one, many) { return n + " " + (n === 1 ? one : (many || one + "s")); }
  function toast(text, refused) {
    var t = h("div", { class: "toast" + (refused ? " refused" : ""), text: text });
    $("toasts").appendChild(t);
    setTimeout(function () { t.remove(); }, 3600);
  }

  // ---- the API: every call is logged on the wire
  function api(method, path, body, opts) {
    opts = opts || {};
    var headers = { Authorization: "Bearer " + (opts.key || S.seat.key), Accept: "application/json" };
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
    S.calls += 1;
    $("wire-empty").hidden = true;
    drawKeys();
    var refused = !out.ok, d = out.data || {};
    var curl = "curl -X " + method + " '" + location.origin + path + "' \\\n  -H \"Authorization: Bearer $KEY\"" +
      (rehearse ? " \\\n  -H \"Prefer: dry-run\"" : "") +
      (body !== undefined ? " \\\n  -H \"Content-Type: application/json\" \\\n  -d '" + JSON.stringify(body) + "'" : "");
    var shown = out.data && out.data.data && out.data.data.length > 2
      ? { data: out.data.data.slice(0, 2), "...": (out.data.data.length - 2) + " more rows" } : out.data;
    var item = h("li", null, h("details", { class: "call" + (refused ? " refused" : ""), open: refused || method !== "GET" },
      h("summary", null,
        h("span", { class: "verb", text: method }),
        h("span", { class: "path", text: path }),
        h("span", { class: "status", text: out.status + (refused && d.code ? " " + d.code : "") + " · " + ms + " ms" })),
      h("div", { class: "call-label" }, "Request, as " + S.seat.login,
        h("button", { class: "copy", type: "button", text: "Copy curl", onclick: function () { copy(curl); } })),
      h("pre", { text: curl }),
      h("div", { class: "call-label", text: refused ? "Refusal (application/problem+json)"
        : method === "GET" ? "Answer" : out.rehearsed ? "Answer (ran in the database, then rolled back)" : "Answer" }),
      h("pre", { text: JSON.stringify(shown, null, 1) })));
    $("calls").insertBefore(item, $("calls").firstChild);
  }
  function copy(text) {
    if (navigator.clipboard && navigator.clipboard.writeText) {
      navigator.clipboard.writeText(text).then(function () { toast("curl copied. Set $KEY to an API key."); }, function () { toast("The browser kept the clipboard closed: select the text instead.", true); });
    } else toast("No clipboard here: select the text instead.", true);
  }

  // ---- data: what this operator may see, as the database returns it
  function rows(r) { return r.ok && r.data && r.data.data ? r.data.data : []; }
  function load() {
    var c = S.me && S.me.company_id;
    return Promise.all([
      api("GET", "/" + SLUG + "/tools?limit=200"),
      api("GET", "/" + SLUG + "/loans?limit=500"),
      api("GET", "/" + SLUG + "/memberships?limit=500"),
      api("GET", "/core/parties?company_id=" + c + "&limit=500&fields=id,name,is_customer"),
      api("GET", "/sales/sales_orders?limit=100&fields=id,name,party_id,state,net_total,gross_total,owner_id"),
      api("GET", "/sales/sales_order_lines?limit=300&fields=id,order_id,name,quantity")
    ]).then(function (r) {
      S.tools = rows(r[0]).sort(function (a, b) { return a.asset_tag < b.asset_tag ? -1 : 1; });
      S.loans = rows(r[1]);
      S.parties = {};
      rows(r[3]).forEach(function (p) { S.parties[p.id] = p; });
      S.members = rows(r[2]).sort(function (a, b) { return a.member_no < b.member_no ? -1 : 1; });
      S.orders = rows(r[4]).filter(function (o) { return o.state === "draft" || o.state === "sent"; }).sort(function (a, b) { return a.name < b.name ? -1 : 1; });
      S.lines = {};
      rows(r[5]).forEach(function (l) { (S.lines[l.order_id] = S.lines[l.order_id] || []).push(l); });
    });
  }
  function toolById(id) { return S.tools.filter(function (t) { return t.id === id; })[0] || {}; }
  function memberOf(partyId) { return S.members.filter(function (m) { return m.party_id === partyId; })[0]; }
  function partyName(id) { return (S.parties[id] || {}).name || "party " + id; }
  function openLoans() { return S.loans.filter(function (l) { return l.state === "open"; }); }
  function lateLoans() { return openLoans().filter(function (l) { return days(l.due_on) < 0; }).sort(function (a, b) { return a.due_on < b.due_on ? -1 : 1; }); }
  function by(l) { return S.users[l.owner_id] || "desk"; }

  // ---- printing on the screen
  function print(node) { $("out").appendChild(node); return node; }
  function settle(el) {   // the start of the latest output comes to the top of the screen, or the end of it to the bottom
    var out = $("out");
    out.scrollTop = Math.max(0, Math.min(el.offsetTop - 6, out.scrollHeight));
  }
  function echo(text) {
    var el = h("div", { class: "echo" }, h("span", { class: "prompt", text: "shed> " }));
    text.split(/\s+/).forEach(function (t, i) { el.appendChild(h("span", { class: "arg", "data-i": i, text: t })); el.appendChild(document.createTextNode(" ")); });
    return print(el);
  }
  function say(text, cls) { return print(h("p", { class: "say" + (cls ? " " + cls : ""), text: text })); }
  function fault(text, hint) {   // the terminal could not read the command: nothing was sent
    return print(h("div", { class: "fault" }, h("span", { class: "tag-inv", text: "?" }), " " + text, hint ? h("span", { class: "dim", text: "  " + hint }) : null));
  }
  function box(title, meta, cls) {
    var b = h("section", { class: "box" + (cls ? " " + cls : "") }, h("h3", { class: "legend", text: title }), meta ? h("p", { class: "meta", text: meta }) : null);
    print(b);
    return b;
  }
  function kv(label, value, cls) {
    return h("div", { class: "kv" }, h("span", { class: "k", text: label }), h("span", { class: "v" + (cls ? " " + cls : "") }, value));
  }
  function go(cmd, note) {   // a command to tap: it is typed on the line and run
    return h("div", { class: "try" }, h("button", { class: "go", type: "button", "data-cmd": cmd, text: cmd }), note ? h("span", { class: "dim", text: note }) : null);
  }
  function tok(text, cmd, cls) { return { t: text, cmd: cmd, c: cls }; }
  // cols: {h: heading, w: width in characters, flex, right, wide (left out on a narrow screen)}
  function table(cols, data, empty) {
    var t = h("div", { class: "tbl", role: "table" });
    function cell(col, v, head) {
      var o = v != null && typeof v === "object" ? v : { t: v };
      var el = h("span", { class: "c" + (col.flex ? " flex" : "") + (col.right ? " right" : "") + (col.wide ? " wide" : "") + (o.c ? " " + o.c : ""), role: head ? "columnheader" : "cell" },
        o.cmd ? h("button", { class: "tok", type: "button", "data-cmd": o.cmd, "data-tok": String(o.t), text: String(o.t) }) : String(o.t == null ? "" : o.t));
      if (!col.flex) el.style.width = col.w + "ch";
      return el;
    }
    t.appendChild(h("div", { class: "r head", role: "row" }, cols.map(function (c) { return cell(c, c.h, true); })));
    data.forEach(function (d) { t.appendChild(h("div", { class: "r" + (d.cls ? " " + d.cls : ""), role: "row" }, cols.map(function (c, i) { return cell(c, d[i]); }))); });
    if (!data.length) t.appendChild(h("p", { class: "say dim", text: empty || "Nothing here: the database returned no row for this operator." }));
    return t;
  }

  // an action's answer: the slip it returned, or the refusal with its code, its message, its hint and the field it names
  function answer(r, el, fields, okView) {
    var d = r.data || {}, out;
    if (r.ok) {
      out = okView(d.result);
      out.appendChild(h("p", { class: "meta-foot", text: r.rehearsed ? "Rehearsed: the database ran it, answered, then rolled back. Nothing was kept." : "Done." }));
      return out;
    }
    var label = r.status === 403 ? "Not allowed" : r.status === 404 ? "Not found for you" : "Refused";
    out = h("div", { class: "refusal", role: "alert" },
      h("div", { class: "refusal-head" }, h("span", { class: "tag-inv", text: label }), " " + r.status + " ", h("b", { class: "code", text: d.code || "error" }),
        d.field ? h("span", { class: "field" }, " field ", h("b", { text: d.field })) : null),
      h("p", { class: "detail", text: d.detail || "" }),
      d.hint ? h("p", { class: "hint" }, h("span", { class: "hint-k", text: "Hint " }), d.hint) : null);
    if (el && d.field && fields && fields[d.field] != null) {
      var bad = el.querySelector('.arg[data-i="' + fields[d.field] + '"]');
      if (bad) bad.classList.add("bad");
    }
    return print(out);
  }

  // ---- reading the arguments. A tag, a member number or a name is looked up in what the database returned; an unknown
  // one is a typing mistake, said by the terminal before anything is sent.
  function findTool(t, el) {
    var tool = S.tools.filter(function (x) { return x.asset_tag.toLowerCase() === String(t || "").toLowerCase(); })[0];
    if (!tool) fault(t ? "no tool tagged " + t.toUpperCase() : "a tool tag is missing", "shelf lists the tags.");
    return tool;
  }
  function findMember(t, el) {
    var q = String(t || "").toLowerCase(), m = S.members.filter(function (x) { return x.member_no.toLowerCase() === q; })[0];
    if (m) return { party_id: m.party_id, name: partyName(m.party_id), member: m };
    var hits = Object.keys(S.parties).map(function (k) { return S.parties[k]; }).filter(function (p) { return q && p.is_customer && p.name.toLowerCase().indexOf(q) >= 0; });
    if (hits.length === 1) return { party_id: hits[0].id, name: hits[0].name, member: memberOf(hits[0].id) };
    fault(!q ? "a member is missing" : hits.length ? t + " matches " + hits.length + " people" : "nobody called " + t, "members lists the numbers.");
    return null;
  }
  function findLoan(t, el) {
    var m = /^#?(\d+)$/.exec(String(t || ""));
    if (m) return { id: Number(m[1]) };
    var tool = findTool(t, el);
    if (!tool) return null;
    var loan = openLoans().filter(function (l) { return l.tool_id === tool.id; })[0];
    if (!loan) {
      fault("no open loan of " + tool.asset_tag + " among the loans this operator may see",
        tool.state === "on_loan" ? "The tool is on loan: a colleague made it. A volunteer sees their own." : "The tool is " + tool.state.replace("_", " ") + ".");
      return null;
    }
    return loan;
  }
  function findDue(t) {
    if (!t) return undefined;
    var m = /^([+-])(\d+)d?$/i.exec(t);
    if (m) return addDays(Number(m[2]) * (m[1] === "-" ? -1 : 1));
    if (/^\d{4}-\d{2}-\d{2}$/.test(t)) return t;
    fault("cannot read the due date " + t, "Write +7d, or a date as 2027-01-31.");
    return null;
  }

  // ---- the screens
  function stateWord(t) { return t.state.replace("_", " "); }
  function dueCell(l) {
    if (l.state === "returned") return { t: "back " + nice(l.returned_on, true), c: "dim" };
    if (l.state === "lost") return { t: "lost", c: "inv" };
    var d = days(l.due_on);
    return d < 0 ? { t: -d + "d late", c: "hi" } : d === 0 ? { t: "due today", c: "hi" } : { t: "due " + nice(l.due_on, true) };
  }
  function scrShelf(args) {
    var f = (args[0] || "").toLowerCase();
    var list = S.tools.filter(function (t) { return !f || t.state === f || t.category === f; });
    var n = function (s) { return S.tools.filter(function (t) { return t.state === s; }).length; };
    var b = box("Shelf" + (f ? ": " + f.replace("_", " ") : ""), plural(S.tools.length, "tool") + " · " + n("available") + " available · " + n("on_loan") + " on loan · " + n("in_repair") + " in repair · " + n("retired") + " retired");
    b.appendChild(table(
      [{ h: "Tag", w: 6 }, { h: "Tool", flex: true }, { h: "Shelf", w: 10, wide: true }, { h: "Dep.", w: 7, right: true, wide: true }, { h: "Days", w: 5, right: true, wide: true }, { h: "Cond.", w: 8, wide: true }, { h: "State", w: 10 }],
      list.map(function (t) {
        var row = [tok(t.asset_tag, "tool " + t.asset_tag), t.name, t.category, money(t.deposit), t.max_loan_days, t.condition,
          { t: stateWord(t), c: t.state === "available" ? "hi" : t.state === "retired" ? "dim" : "" }];
        if (t.state === "retired") row.cls = "off";
        return row;
      }), "No tool matches " + f + "."));
    return b;
  }
  function loanRows(list) {
    return list.map(function (l) {
      var t = toolById(l.tool_id), m = memberOf(l.party_id);
      return [tok("#" + l.id, "return #" + l.id, "dim"), tok(t.asset_tag || "?", "tool " + t.asset_tag), { t: t.name || "", c: "dim" }, partyName(l.party_id),
        m ? tok(m.member_no, "who " + m.member_no) : "", dueCell(l), by(l)];
    });
  }
  var LOAN_COLS = [{ h: "Loan", w: 5, wide: true }, { h: "Tag", w: 6 }, { h: "Tool", flex: true, wide: true }, { h: "Member", flex: true }, { h: "No.", w: 7, wide: true }, { h: "Due", w: 12 }, { h: "By", w: 6, wide: true }];
  function scrLoans(args) {
    var f = (args[0] || "open").toLowerCase();
    var list = S.loans.filter(function (l) { return f === "all" || l.state === f; })
      .sort(function (a, b) { return f === "open" ? (a.due_on < b.due_on ? -1 : 1) : (a.lent_on < b.lent_on ? 1 : -1); });
    var b = box("Loans: " + f, plural(S.loans.length, "loan") + " this operator may see · " + openLoans().length + " open");
    b.appendChild(table(LOAN_COLS, loanRows(list), "No " + f + " loan among those this operator may see."));
    if (f === "open") b.appendChild(h("p", { class: "say dim", text: "Also: loans returned · loans lost · loans all" }));
    return b;
  }
  function scrOverdue() {
    var list = lateLoans();
    var b = box("Overdue", plural(list.length, "loan") + " past the due date, of those this operator may see");
    b.appendChild(table(LOAN_COLS, loanRows(list), "Nothing overdue among the loans this operator may see."));
    if (list.length) b.appendChild(go("return " + toolById(list[0].tool_id).asset_tag, "  take the latest one back: the database works out the fee"));
    return b;
  }
  function scrMembers() {
    var b = box("Members", plural(S.members.length, "member") + " · a confirmed order for the annual membership renews one");
    b.appendChild(table(
      [{ h: "No.", w: 7 }, { h: "Member", flex: true }, { h: "Joined", w: 12, wide: true }, { h: "Valid until", w: 12 }, { h: "", w: 7 }, { h: "Out", w: 4, right: true, wide: true }],
      S.members.map(function (m) {
        var lapsed = days(m.expires_on) < 0, out = openLoans().filter(function (l) { return l.party_id === m.party_id; }).length;
        return [tok(m.member_no, "who " + m.member_no), partyName(m.party_id), nice(m.joined_on), nice(m.expires_on), lapsed ? { t: "lapsed", c: "inv" } : { t: "valid", c: "dim" }, out || ""];
      })));
    var others = Object.keys(S.parties).map(function (k) { return S.parties[k]; }).filter(function (p) { return p.is_customer && !memberOf(p.id); });
    if (others.length) b.appendChild(h("p", { class: "say dim", text: "Customers who never joined: " + others.map(function (p) { return p.name; }).join(", ") + "." }));
    return b;
  }
  function scrWho(args, el) {
    var p = findMember(args[0], el);
    if (!p) return null;
    var m = p.member, mine = S.loans.filter(function (l) { return l.party_id === p.party_id; }).sort(function (a, b) { return a.lent_on < b.lent_on ? 1 : -1; });
    var b = box(p.name, m ? m.member_no : "not a member");
    if (m) {
      b.appendChild(kv("Joined", nice(m.joined_on)));
      b.appendChild(kv("Valid until", [nice(m.expires_on) + "  ", days(m.expires_on) < 0 ? h("span", { class: "inv", text: "lapsed " + (-days(m.expires_on)) + " days ago" }) : h("span", { class: "dim", text: days(m.expires_on) + " days left" })]));
    } else b.appendChild(kv("Membership", "none: the shop sells them the annual membership first"));
    b.appendChild(kv("Loans", plural(mine.length, "loan") + " this operator may see, " + mine.filter(function (l) { return l.state === "open"; }).length + " open"));
    if (mine.length) b.appendChild(table(LOAN_COLS, loanRows(mine.slice(0, 8))));
    mine.filter(function (l) { return l.state === "open"; }).slice(0, 3).forEach(function (l) { b.appendChild(go("return " + toolById(l.tool_id).asset_tag)); });
    return b;
  }
  function scrTool(args, el) {
    var t = findTool(args[0], el);
    if (!t) return null;
    var hist = S.loans.filter(function (l) { return l.tool_id === t.id; }).sort(function (a, b) { return a.lent_on < b.lent_on ? 1 : -1; });
    var b = box(t.asset_tag + "  " + t.name, stateWord(t));
    b.appendChild(kv("Shelf", t.category));
    b.appendChild(kv("Deposit", money(t.deposit)));
    b.appendChild(kv("Longest loan", plural(t.max_loan_days, "day")));
    b.appendChild(kv("Condition", t.condition));
    b.appendChild(kv("State", stateWord(t), "hi"));
    if (t.retired_reason) b.appendChild(kv("Retired", t.retired_reason));
    if (hist.length) b.appendChild(table(LOAN_COLS, loanRows(hist.slice(0, 6))));
    else b.appendChild(h("p", { class: "say dim", text: "No loan of it among those this operator may see." }));
    if (t.state === "available") b.appendChild(go("lend " + t.asset_tag + " ", "  then a member: the palette lists them"));
    if (t.state === "on_loan") { b.appendChild(go("return " + t.asset_tag)); b.appendChild(go("return " + t.asset_tag + " damaged")); b.appendChild(go("lost " + t.asset_tag, "  librarian only, with a reason")); }
    if (t.state === "in_repair") b.appendChild(go("fixed " + t.asset_tag));
    if (t.state !== "retired") b.appendChild(go("retire " + t.asset_tag, "  librarian only, with a reason"));
    b.appendChild(go("force " + t.asset_tag + " retired", "  write the state without an action"));
    return b;
  }
  function scrShop() {
    var b = box("Shop", plural(S.orders.length, "quotation") + " this operator may confirm · members only");
    b.appendChild(table(
      [{ h: "Order", w: 7 }, { h: "Customer", flex: true }, { h: "No.", w: 7, wide: true }, { h: "Lines", flex: true, wide: true }, { h: "Total", w: 8, right: true }],
      S.orders.map(function (o) {
        var m = memberOf(o.party_id);
        return [tok(o.name, "confirm " + o.name), partyName(o.party_id), m ? m.member_no : { t: "none", c: "dim" },
          { t: (S.lines[o.id] || []).map(function (l) { return (l.quantity > 1 ? l.quantity + " x " : "") + String(l.name).replace(/^\[[^\]]*\]\s*/, ""); }).join(" + "), c: "dim" }, money(o.gross_total)];
      }), "No quotation: a volunteer sees the ones they wrote."));
    S.orders.forEach(function (o) {
      b.appendChild(h("p", { class: "say dim narrow-only", text: o.name + ": " + (S.lines[o.id] || []).map(function (l) { return String(l.name).replace(/^\[[^\]]*\]\s*/, ""); }).join(" + ") }));
    });
    if (S.orders.length) b.appendChild(h("p", { class: "say dim", text: "Tap an order, or type confirm " + S.orders[0].name + ". An order holding the annual membership renews it; any other is for members in good standing." }));
    return b;
  }
  function scrRules() {
    var back = S.loans.filter(function (l) { return l.state === "returned"; }).sort(function (a, b) { return b.id - a.id; })[0];
    var b = box("Rules to try", "each line is a command: tap it, or type it");
    [
      ["lend DR-03 M-1014", "a member in good standing: the loan slip"],
      ["lend DR-01 M-1014", "the drill is out: tool_not_available"],
      ["lend DR-03 rufus", "never joined: not_a_member"],
      ["lend DR-03 M-1005", "membership ran out: membership_lapsed"],
      ["lend DR-03 M-1004", "holds an overdue tool: member_has_overdue"],
      ["lend DR-03 M-1003", "already holds three: loan_limit_reached"],
      ["lend LD-02 M-1014 +30d", "longer than the ladder allows: loan_too_long"],
      ["lend LD-02 M-1014 -1d", "due yesterday: due_in_past"],
      ["return DR-02", "five days late: the fee and the refund (Omar's loan)"],
      ["return GD-04", "twelve days late: the fee stops at the deposit (Josie's loan)"],
      ["return DR-01 damaged", "comes back damaged: goes to repair"],
      back ? ["return #" + back.id, "already back: loan_not_open"] : null,
      ["fixed SN-03", "off the repair bench, back on the shelf"],
      ["fixed DR-03", "was never in repair: tool_not_in_repair"],
      ["lost DR-02", "asks the reason; the librarian only"],
      ["retire DR-03 motor burnt out", "the librarian only"],
      ["retire DR-01 worn", "it is out on loan: tool_on_loan"],
      ["retire PL-03 again", "retired already: tool_retired"],
      ["force DR-03 retired", "a plain write to the state: action_only"],
      ["shop", "then tap an order: members_only, or confirmed"]
    ].forEach(function (x) { if (x) b.appendChild(go(x[0], "  " + x[1])); });
    b.appendChild(h("p", { class: "say dim", text: "Change operator (F9) and run them again: the same command, another answer." }));
    return b;
  }
  function scrHelp() {
    var b = box("Help", "a command line: Tab completes, up and down recall, Esc clears");
    [
      ["lend <tag> <member> [+7d]", "lend a tool; no date means the tool's longest loan"],
      ["return <tag | #loan> [good|worn|damaged]", "take a tool back: fee, refund, repair"],
      ["who <member>", "a member's card and loans"],
      ["tool <tag>", "a tool's card and history"],
      ["shelf [state | shelf]", "the tools (F2)"],
      ["loans [open|returned|lost|all]", "the loans this operator may see (F3)"],
      ["overdue", "open loans past their due date (F4)"],
      ["members", "the members and their expiry (F6)"],
      ["shop / confirm <order>", "quotations, and confirming one (F7)"],
      ["fixed <tag>", "a repaired tool goes back on the shelf"],
      ["lost <tag | #loan> [reason]", "declare a loan lost (librarian)"],
      ["retire <tag> [reason]", "retire a tool (librarian)"],
      ["force <tag> <state>", "write a state directly, to see it refused"],
      ["rules", "every rule as a command to try"],
      ["seat [name]", "change operator (F9)"],
      ["wire", "the API calls behind the screen (F8)"],
      ["glow / phosphor", "scanlines and glow on or off (F10); amber or green"],
      ["about / clear", "what this is; wipe the screen (Ctrl+L)"]
    ].forEach(function (x) { b.appendChild(h("div", { class: "kv help" }, h("span", { class: "k", text: x[0] }), h("span", { class: "v dim", text: x[1] }))); });
    b.appendChild(go("rules", "  start here"));
    return b;
  }
  function scrAbout() {
    var a = S.about || {}, b = box("About", "a SORlean showcase example");
    b.appendChild(h("p", { class: "say", text: (a.business || "A community tool library") + ". This terminal is one head on SORlean's API; it has no rule of its own. Every refusal on screen is the database's answer." }));
    (a.rules || []).forEach(function (t) { b.appendChild(h("p", { class: "say item", text: t })); });
    if (a.adds) b.appendChild(h("p", { class: "say dim", text: "Added to SORlean: " + a.adds.tables + " tables · " + a.adds.actions + " actions · " + a.adds.hooks + " hook · " + a.adds.roles + " roles · " + a.adds.assertions + " test assertions" }));
    b.appendChild(h("p", { class: "say links" }, h("a", { href: "/showcase", text: "All examples" }), " ", h("a", { href: $("source").href, rel: "noopener", text: "Read the SQL" }), " ", h("a", { href: "/", text: "What is SORlean" })));
    return b;
  }
  function banner() {
    var late = lateLoans().length, due = openLoans().filter(function (l) { return days(l.due_on) === 0; }).length;
    var b = box("The Borrowing Shed", nice(today()), "double");
    b.appendChild(kv("Operator", [h("b", { text: S.seat.name }), S.seat.kind === "agent" ? "  (agent)" : ""]));
    b.appendChild(kv("May", S.seat.description));
    b.appendChild(kv("Sees", plural(S.tools.length, "tool") + " · " + plural(S.loans.length, "loan") + " · " + late + " overdue · " + due + " due today · " + plural(S.members.length, "member")));
    b.appendChild(h("p", { class: "say dim", text: "Type a command, press a function key, or tap the palette under this screen." }));
    b.appendChild(go("rules", "  every rule as a command to try"));
    return b;
  }

  // ---- the actions: each sends one request and prints the answer
  function slip(title, pairs) {
    var b = box(title, null, "double ok");
    pairs.forEach(function (p) { if (p) b.appendChild(kv(p[0], p[1], p[2])); });
    return b;
  }
  function doLend(args, el) {
    var t = findTool(args[0], el), p = t && findMember(args[1], el), due = p && findDue(args[2]);
    if (!t || !p || due === null) return null;
    var body = { tool_id: t.id, party_id: p.party_id };
    if (due) body.due_on = due;
    return api("POST", "/" + SLUG + "/actions/tool_lend", body).then(function (r) {
      return answer(r, el, { tool_id: 1, party_id: 2, due_on: 3 }, function (d) {
        return slip("Loan slip #" + d.loan_id, [["Tool", d.asset_tag + "  " + d.tool], ["Member", d.member + "  " + d.member_no], ["Lent", nice(d.lent_on)],
          ["Due back", nice(d.due_on), "hi"], ["Deposit to take", money(d.deposit_taken), "hi"]]);
      });
    });
  }
  function doReturn(args, el) {
    var l = findLoan(args[0], el), cond = (args[1] || "good").toLowerCase();
    if (!l) return null;
    return api("POST", "/" + SLUG + "/actions/loan_return", { loan_id: l.id, condition: cond }).then(function (r) {
      return answer(r, el, { loan_id: 1, condition: 2 }, function (d) {
        return slip("Return slip #" + d.loan_id, [["Tool", d.asset_tag + "  " + d.tool], ["Came back", nice(d.returned_on) + ", " + d.condition],
          ["Days late", String(d.days_late), d.days_late ? "hi" : ""], ["Late fee", money(d.late_fee), d.late_fee ? "hi" : ""], ["Deposit taken", money(d.deposit_taken)],
          ["Hand back", money(d.deposit_refunded), "hi"], ["Tool goes", d.tool_state === "in_repair" ? "to the repair bench" : "back on the shelf"]]);
      });
    });
  }
  function doFixed(args, el) {
    var t = findTool(args[0], el);
    if (!t) return null;
    return api("POST", "/" + SLUG + "/actions/tool_repair", { tool_id: t.id }).then(function (r) {
      return answer(r, el, { tool_id: 1 }, function () { return slip("Repaired", [["Tool", t.asset_tag + "  " + t.name], ["Tool goes", "back on the shelf, in good condition"]]); });
    });
  }
  function doForce(args, el) {
    var t = findTool(args[0], el);
    if (!t) return null;
    if (!args[1]) { fault("a state is missing", "force " + t.asset_tag + " retired"); return null; }
    return api("PATCH", "/" + SLUG + "/tools/" + t.id, { state: args[1].toLowerCase() }).then(function (r) {
      return answer(r, el, { state: 2 }, function () { return slip("Written", [["Tool", t.asset_tag], ["State", args[1]]]); });
    });
  }
  function doConfirm(args, el) {
    var o = S.orders.filter(function (x) { return x.name.toLowerCase() === String(args[0] || "").toLowerCase(); })[0];
    if (!o) { fault(args[0] ? "no quotation " + args[0] + " among those this operator may see" : "an order number is missing", "shop lists them."); return null; }
    return api("POST", "/sales/actions/order_confirm", { order_id: o.id }).then(function (r) {
      return answer(r, el, { order_id: 1 }, function (name) {
        return slip("Order confirmed", [["Order", name], ["Customer", partyName(o.party_id)], ["Total", money(o.gross_total)],
          ["Rules", "SORlean's own passed, and the shed's: members only"]]);
      });
    });
  }
  // declaring a loan lost and retiring a tool take a reason: given on the line, or asked in a dialog
  function doLost(args, el) {
    var l = findLoan(args[0], el);
    if (!l) return null;
    var send = function (reason) { return api("POST", "/" + SLUG + "/actions/loan_declare_lost", { loan_id: l.id, reason: reason }); };
    var ok = function () { return slip("Declared lost", [["Loan", "#" + l.id], ["Deposit", "kept"], ["Tool", "retired, with the reason"]]); };
    if (args.length > 1) return send(args.slice(1).join(" ")).then(function (r) { return answer(r, el, { loan_id: 1, reason: 2 }, ok); });
    return ask("Declare loan #" + l.id + " lost", "The deposit is kept and the tool is retired. Only the librarian may do this; the database decides.", "Stolen, never returned, member moved away", "Declare lost", send, el, ok);
  }
  function doRetire(args, el) {
    var t = findTool(args[0], el);
    if (!t) return null;
    var send = function (reason) { return api("POST", "/" + SLUG + "/actions/tool_retire", { tool_id: t.id, reason: reason }); };
    var ok = function () { return slip("Retired", [["Tool", t.asset_tag + "  " + t.name], ["State", "retired: it is never lent again"]]); };
    if (args.length > 1) return send(args.slice(1).join(" ")).then(function (r) { return answer(r, el, { tool_id: 1, reason: 2 }, ok); });
    return ask("Retire " + t.asset_tag, t.name + " leaves the library for good. Only the librarian may do this; the database decides.", "Worn out, unsafe, beyond repair, replaced", "Retire", send, el, ok);
  }

  // the dialog: focus kept inside, Escape closes, the answer is shown in it and printed on the screen
  function ask(title, text, placeholder, verb, send, el, okView) {
    var back = $("modal"), opener = document.activeElement;
    var reason = h("input", { type: "text", id: "m-reason", placeholder: placeholder, autocomplete: "off" });
    var err = h("div", { class: "field-err", id: "m-err", role: "alert" });
    var ok = h("button", { class: "btn primary", type: "submit", text: verb }), cancel = h("button", { class: "btn", type: "button", text: "Cancel" });
    function close() { back.hidden = true; back.replaceChildren(); document.removeEventListener("keydown", key, true); (opener && opener.focus ? opener : $("cmd")).focus(); }
    function key(e) {
      if (e.key === "Escape") { e.preventDefault(); e.stopPropagation(); close(); }
      if (e.key === "Tab") {
        var f = [reason, cancel, ok], i = f.indexOf(document.activeElement);
        e.preventDefault();
        f[(i + (e.shiftKey ? f.length - 1 : 1)) % f.length].focus();
      }
    }
    cancel.addEventListener("click", function () { say("Cancelled: nothing was sent.", "dim"); close(); });
    var form = h("form", { class: "modal", role: "dialog", "aria-modal": "true", "aria-labelledby": "m-title", novalidate: true },
      h("h3", { id: "m-title", class: "legend", text: title }),
      h("p", { text: text }),
      h("label", { for: "m-reason", text: "Reason" }), reason, err,
      h("div", { class: "modal-keys" }, cancel, ok));
    form.addEventListener("submit", function (e) {
      e.preventDefault();
      ok.disabled = true;
      send(reason.value).then(function (r) {
        ok.disabled = false;
        var d = r.data || {};
        if (!r.ok && d.field === "reason") {   // the database named this field: the message goes next to it, and the dialog stays
          err.replaceChildren(h("b", { text: d.code + ": " }), d.detail + ". ", h("span", { text: d.hint || "" }));
          reason.setAttribute("aria-invalid", "true"); reason.setAttribute("aria-describedby", "m-err");
          reason.focus();
          answer(r, el, {}, okView);
          return;
        }
        close();
        settle(answer(r, el, {}, okView));
      });
    });
    back.replaceChildren(form);
    back.hidden = false;
    back.onclick = function (e) { if (e.target === back) close(); };
    document.addEventListener("keydown", key, true);
    reason.focus();
    return null;
  }

  // ---- the commands
  var C = {
    help:     { run: scrHelp },
    rules:    { run: scrRules },
    about:    { run: scrAbout },
    shelf:    { args: ["filter"], run: scrShelf },
    loans:    { args: ["loanstate"], run: scrLoans },
    overdue:  { run: scrOverdue },
    members:  { run: scrMembers },
    who:      { args: ["member"], need: 1, run: scrWho },
    tool:     { args: ["tool"], need: 1, run: scrTool },
    shop:     { run: scrShop },
    lend:     { args: ["tool", "member", "due"], need: 2, run: doLend },
    "return": { args: ["loan", "cond"], need: 1, run: doReturn },
    fixed:    { args: ["tool"], need: 1, run: doFixed },
    lost:     { args: ["loan", "reason"], need: 1, run: doLost },
    retire:   { args: ["tool", "reason"], need: 1, run: doRetire },
    force:    { args: ["tool", "state"], need: 2, run: doForce },
    confirm:  { args: ["order"], need: 1, run: doConfirm },
    seat:     { args: ["seat"], run: function (a) { return cmdSeat(a); } },
    wire:     { run: function () { openPanel("wire-panel"); return say("The wire: " + plural(S.calls, "call") + " so far, the newest first.", "dim"); } },
    glow:     { run: function () { return flip("glow", "on", "off"); } },
    phosphor: { run: function () { return flip("phosphor", "amber", "green"); } },
    clear:    { run: function () { $("out").replaceChildren(); return null; } }
  };
  var ALIAS = { "?": "help", ls: "shelf", tools: "shelf", late: "overdue", su: "seat", operator: "seat", cls: "clear", ret: "return", repaired: "fixed", sell: "shop", member: "who" };
  var ORDER = ["lend", "return", "who", "tool", "overdue", "loans", "shelf", "members", "shop", "confirm", "fixed", "lost", "retire", "force", "rules", "seat", "wire", "help", "glow", "phosphor", "about", "clear"];

  function run(text) {
    text = String(text || "").trim();
    if (!text || !S.seat) return;
    if (S.history[S.history.length - 1] !== text) S.history.push(text);
    S.hpos = S.history.length;
    var parts = text.split(/\s+/), verb = parts[0].toLowerCase();
    verb = ALIAS[verb] || verb;
    if (verb === "clear") { C.clear.run(); return; }
    var el = echo(text), c = C[verb], out;
    if (!c) { fault("unknown command " + parts[0], "help lists them."); settle(el); return; }
    out = c.run(parts.slice(1), el);
    settle(el);
    if (out && out.then) {
      el.classList.add("busy");
      out.then(function () { el.classList.remove("busy"); settle(el); });
    }
  }
  function flip(what, a, b) {
    var now = document.documentElement.getAttribute("data-" + what) === a ? b : a;
    document.documentElement.setAttribute("data-" + what, now);
    try { localStorage.setItem("shed." + what, now); } catch (e) { /* not kept */ }
    drawKeys();
    toast(what === "glow" ? "Scanlines and glow " + now + "." : "Phosphor: " + now + ".");
    return null;
  }

  // ---- the palette: what could come next on the line, to tap. The same list completes with Tab.
  function candidates(kind) {
    if (kind === "tool") return S.tools.map(function (t) { return { v: t.asset_tag, n: t.name + " · " + stateWord(t) }; });
    if (kind === "member") {
      return S.members.map(function (m) { return { v: m.member_no, n: partyName(m.party_id) }; })
        .concat(Object.keys(S.parties).map(function (k) { return S.parties[k]; }).filter(function (p) { return p.is_customer && !memberOf(p.id); })
          .map(function (p) { return { v: first(p.name).toLowerCase(), n: p.name + " · not a member" }; }));
    }
    if (kind === "loan") return openLoans().sort(function (a, b) { return a.due_on < b.due_on ? -1 : 1; }).map(function (l) { return { v: toolById(l.tool_id).asset_tag, n: partyName(l.party_id) + " · " + dueCell(l).t }; });
    if (kind === "cond") return [{ v: "good" }, { v: "worn" }, { v: "damaged", n: "goes to repair" }];
    if (kind === "due") return [{ v: "+3d" }, { v: "+7d" }, { v: "+30d", n: "too long for any tool" }, { v: "-1d", n: "yesterday" }];
    if (kind === "order") return S.orders.map(function (o) { return { v: o.name, n: partyName(o.party_id) + " · " + money(o.gross_total) }; });
    if (kind === "seat") return S.seats.map(function (s) { return { v: first(s.name).toLowerCase(), n: s.description }; });
    if (kind === "state") return ["available", "on_loan", "in_repair", "retired"].map(function (v) { return { v: v }; });
    if (kind === "loanstate") return ["open", "returned", "lost", "all"].map(function (v) { return { v: v }; });
    if (kind === "filter") return ["available", "on_loan", "in_repair", "retired", "drilling", "sawing", "sanding", "access", "garden", "measuring", "painting", "plumbing"].map(function (v) { return { v: v }; });
    return [];
  }
  function suggest(text) {
    var tokens = text.replace(/^\s+/, "").split(/\s+/), i = tokens.length - 1, cur = tokens[i].toLowerCase(), verb, c, list, ready = false, hint = "";
    if (i === 0) {
      list = ORDER.map(function (v) { return { v: v }; });
    } else {
      verb = ALIAS[tokens[0].toLowerCase()] || tokens[0].toLowerCase();
      c = C[verb];
      var kind = c && c.args ? c.args[Math.min(i - 1, c.args.length - 1)] : null;
      if (c && c.args && i - 1 >= c.args.length && kind !== "reason") kind = null;
      list = kind ? candidates(kind) : [];
      ready = !!c && !cur && i - 1 >= (c.need || 0);
      if (kind === "reason") hint = "type the reason, or run it to be asked";
      else if (c && !kind) hint = "";
    }
    return { tokens: tokens, i: i, cur: cur, ready: ready, hint: hint,
             list: list.filter(function (x) { return x.v.toLowerCase().indexOf(cur) === 0; }) };
  }
  function drawPalette() {
    var cmd = $("cmd"), s = suggest(cmd.value), p = $("palette");
    var chips = [];
    if (s.ready) chips.push(h("button", { class: "chip run", type: "button", text: "Enter: run it", onclick: function () { submit(); } }));
    s.list.forEach(function (x) {
      chips.push(h("button", { class: "chip", type: "button", onclick: function () { pick(s, x.v); } }, h("b", { text: x.v }), x.n ? h("span", { text: " " + x.n }) : null));
    });
    if (s.hint) chips.push(h("span", { class: "chip-hint", text: s.hint }));
    if (cmd.value) chips.push(h("button", { class: "chip back", type: "button", "aria-label": "Clear the command line", text: "Clear", onclick: function () { setLine(""); } }));
    p.replaceChildren(h("span", { class: "palette-label", text: s.i === 0 ? "Commands" : "Next" }), h("div", { class: "palette-chips" }, chips));
    p.querySelector(".palette-chips").scrollTop = 0;
  }
  function pick(s, value) {
    var t = s.tokens.slice();
    t[s.i] = value;
    setLine(t.join(" ") + " ");
    if (!touch.matches) $("cmd").focus();
  }
  function complete() {   // Tab: the longest common start of what fits; true when the line changed
    var cmd = $("cmd"), s = suggest(cmd.value);
    if (!cmd.value.trim() || !s.list.length || cmd.selectionStart !== cmd.value.length) return false;
    var pre = s.list[0].v, t;
    s.list.forEach(function (x) { while (x.v.toLowerCase().indexOf(pre.toLowerCase()) !== 0) pre = pre.slice(0, -1); });
    if (pre.length <= s.cur.length && s.list.length > 1) return false;
    t = s.tokens.slice();
    t[s.i] = s.list.length === 1 ? s.list[0].v : pre;
    setLine(t.join(" ") + (s.list.length === 1 ? " " : ""));
    return true;
  }

  // ---- the command line: a real input under a drawn line with a block cursor
  function setLine(text) {
    var cmd = $("cmd");
    cmd.value = text;
    try { cmd.setSelectionRange(text.length, text.length); } catch (e) { /* not focusable yet */ }
    drawLine();
  }
  function drawLine() {
    var cmd = $("cmd"), v = cmd.value, at = document.activeElement === cmd ? cmd.selectionStart : v.length, m = $("mirror");
    if (at == null) at = v.length;
    m.replaceChildren(
      v || document.activeElement === cmd ? document.createTextNode(v.slice(0, at)) : h("span", { class: "ghost", text: touch.matches ? "tap the palette, or type" : "type a command, Tab completes" }),
      h("span", { class: "cursor", text: v.charAt(at) || " " }),
      document.createTextNode(v.slice(at + 1)));
    drawPalette();
  }
  function submit() {
    var v = $("cmd").value;
    setLine("");
    run(v);
  }

  // ---- operators (the seats), panels, keys
  function drawSeats() {
    $("seats").replaceChildren.apply($("seats"), S.seats.map(function (s) {
      var c = S.counts[s.login];
      return h("button", { class: "seat", type: "button", role: "radio", "aria-checked": String(s === S.seat), onclick: function () { signIn(s, true); } },
        h("span", { class: "seat-mark", "aria-hidden": "true", text: s === S.seat ? "(*)" : "( )" }),
        h("span", { class: "seat-body" }, h("b", { text: s.name }), h("small", { text: s.description })),
        h("span", { class: "seat-count", text: (c == null ? "··" : String(c)) + " loans" }));
    }));
    $("seat-role").textContent = S.seat ? S.seat.description : "";
  }
  function cmdSeat(args) {
    if (!args[0]) { openPanel("seat-panel"); return say("Operators: " + S.seats.map(function (s) { return first(s.name).toLowerCase(); }).join(", ") + ". Type seat and a name, or choose in the panel.", "dim"); }
    var q = args[0].toLowerCase(), s = S.seats.filter(function (x) { return x.name.toLowerCase().indexOf(q) === 0 || x.login.toLowerCase().split(".").pop() === q; })[0];
    if (!s) return fault("no operator called " + args[0], "seat lists them.");
    signIn(s, true);
    return null;
  }
  function signIn(seat, announce) {
    S.seat = seat;
    $("operator-name").textContent = first(seat.name) + (seat.kind === "agent" ? " (agent)" : "");
    drawSeats();
    closePanels();
    return api("GET", "/me").then(function (r) {
      S.me = r.ok ? r.data.user : null;
      return load();
    }).then(function () {
      $("out").replaceChildren();
      var b = banner();
      scrOverdue();
      settle(b);
      drawLine();
      if (!touch.matches) $("cmd").focus();
    });
  }
  function countSeats() {   // one figure per operator: the same request, answered differently by the database
    S.seats.forEach(function (s) {
      api("GET", "/me", undefined, { key: s.key, quiet: true }).then(function (r) { if (r.ok) S.users[r.data.user.id] = first(s.name); });
      api("GET", "/" + SLUG + "/loans?limit=500&fields=id", undefined, { key: s.key, quiet: true }).then(function (r) {
        S.counts[s.login] = rows(r).length;
        drawSeats();
      });
    });
  }
  var opener = null;
  function openPanel(id) {
    var p = $(id);
    if (narrow.matches) {
      closePanels();
      opener = document.activeElement;
      p.classList.add("open");
      p.querySelector(".panel-close").focus();
    } else {
      var f = p.querySelector('[aria-checked="true"], summary, a');
      if (f) f.focus();
    }
  }
  function closePanels() {
    var was = document.querySelector(".panel.open");
    Array.prototype.forEach.call(document.querySelectorAll(".panel.open"), function (p) { p.classList.remove("open"); });
    if (was && opener && opener.focus) opener.focus();
    opener = null;
    return !!was;
  }
  var KEYS = [["F1", "Help", "help"], ["F2", "Shelf", "shelf"], ["F3", "Loans", "loans"], ["F4", "Overdue", "overdue"], ["F6", "Members", "members"],
              ["F7", "Shop", "shop"], ["F8", "Wire", "wire"], ["F9", "Operator", "seat"], ["F10", "Glow", "glow"], ["^L", "Clear", "clear"]];
  function drawKeys() {
    $("keys").replaceChildren.apply($("keys"), KEYS.map(function (k) {
      var label = k[2] === "wire" ? "Wire " + S.calls : k[2] === "glow" ? "Glow " + (document.documentElement.getAttribute("data-glow") === "off" ? "off" : "on") : k[1];
      return h("button", { class: "key", type: "button", "data-cmd": k[2], "aria-keyshortcuts": k[0] === "^L" ? "Control+L" : k[0] }, h("kbd", { text: k[0] }), h("span", { text: label }));
    }));
  }

  function start() {
    var cmd = $("cmd");
    drawKeys();
    $("line").addEventListener("submit", function (e) { e.preventDefault(); submit(); });
    ["input", "keyup", "click", "focus", "blur", "select"].forEach(function (ev) { cmd.addEventListener(ev, drawLine); });
    cmd.addEventListener("keydown", function (e) {
      if (e.key === "ArrowUp" && S.history.length) { e.preventDefault(); S.hpos = Math.max(0, S.hpos - 1); setLine(S.history[S.hpos]); }
      else if (e.key === "ArrowDown" && S.history.length) { e.preventDefault(); S.hpos = Math.min(S.history.length, S.hpos + 1); setLine(S.history[S.hpos] || ""); }
      else if (e.key === "Tab" && !e.shiftKey && complete()) e.preventDefault();
    });
    document.addEventListener("keydown", function (e) {
      if (!$("modal").hidden) return;
      var k = KEYS.filter(function (x) { return x[0] === e.key; })[0];
      if (k && !e.ctrlKey && !e.metaKey && !e.altKey) { e.preventDefault(); run(k[2]); return; }
      if (e.key === "l" && e.ctrlKey) { e.preventDefault(); run("clear"); return; }
      if (e.key === "Escape") { if (!closePanels()) { setLine(""); cmd.focus(); } return; }
      // typing anywhere on the screen goes to the command line
      if (e.key.length === 1 && !e.ctrlKey && !e.metaKey && !e.altKey && (e.target === document.body || e.target === $("out"))) cmd.focus();
    });
    // a tag, a number or a command printed on the screen: run it on an empty line, or add it to what is being typed
    $("tube").addEventListener("click", function (e) {
      var b = e.target.closest ? e.target.closest("[data-cmd]") : null;
      if (!b) return;
      var c = b.getAttribute("data-cmd"), t = b.getAttribute("data-tok");
      if (t && cmd.value.trim()) { setLine(cmd.value.replace(/\s*$/, " ") + t + " "); if (!touch.matches) cmd.focus(); return; }
      if (/\s$/.test(c)) { setLine(c); if (!touch.matches) cmd.focus(); return; }
      run(c);
      if (!touch.matches && !b.classList.contains("key")) cmd.focus();
    });
    $("operator").addEventListener("click", function () { openPanel("seat-panel"); });
    Array.prototype.forEach.call(document.querySelectorAll(".panel-close"), function (b) { b.addEventListener("click", closePanels); });
    drawLine();

    fetch("/heads/index.json").then(function (r) { return r.json(); }).then(function (all) {
      var me = all.filter(function (e) { return e.slug === SLUG; })[0];
      if (!me) return;
      S.about = me;
      $("rules").replaceChildren.apply($("rules"), (me.rules || []).map(function (t) { return h("li", { text: t }); }));
      var a = me.adds || {};
      $("adds").textContent = "Added to SORlean: " + a.tables + " tables · " + a.actions + " actions · " + a.hooks + " hook · " + a.assertions + " test assertions";
      if (me.source) { $("source").href = me.source; $("source-2").href = me.source; }
    }).catch(function () { /* the panel keeps its static text */ });

    fetch("/demo/users?showcase=" + SLUG).then(function (r) { if (!r.ok) throw new Error("no seats"); return r.json(); }).then(function (seats) {
      if (!seats.length) throw new Error("no seats");
      S.seats = seats;
      countSeats();
      signIn(seats.filter(function (s) { return /omar$/.test(s.login); })[0] || seats[0]);
    }).catch(function () {
      var b = box("No demo seats here");
      b.appendChild(h("p", { class: "say", text: "This terminal signs in with the demo seats of a SORlean showcase. On your own installation it would take your key." }));
    });
  }
  start();
})();
