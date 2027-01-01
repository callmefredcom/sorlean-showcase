"""The examples on a public demo, checked over HTTP (./test.sh starts it and runs this): each front end is served, its
card says what the example really adds, its seats sign in, read, are refused a plain write and may rehearse one.

    python3 tests/demo.py http://127.0.0.1:8080 <database> <file of assertion counts per example>"""
import json, os, re, subprocess, sys, urllib.error, urllib.request

BASE, DB = sys.argv[1].rstrip("/"), sys.argv[2]
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
failed = 0


def call(method, path, body=None, key=None, headers=None):
    """(status, parsed JSON or text, headers)."""
    h = dict(headers or {})
    if key:
        h["Authorization"] = f"Bearer {key}"
    data = None
    if body is not None:
        data, h["Content-Type"] = json.dumps(body).encode(), "application/json"
    try:
        with urllib.request.urlopen(urllib.request.Request(BASE + path, data=data, method=method, headers=h), timeout=30) as r:
            status, raw, hd = r.status, r.read(), r.headers
    except urllib.error.HTTPError as e:
        status, raw, hd = e.code, e.read(), e.headers
    try:
        return status, json.loads(raw), hd
    except ValueError:
        return status, raw.decode("utf-8", "replace"), hd


def ok(cond, msg):
    global failed
    print(("ok  " if cond else "FAIL ") + msg, flush=True)
    failed += 0 if cond else 1


def psql(sql):
    return subprocess.run(["psql", "-qAtX", "-d", DB, "-c", sql], capture_output=True, text=True, check=True).stdout.strip()


def main():
    names = sorted(n for n in os.listdir(os.path.join(ROOT, "addons")) if os.path.isdir(os.path.join(ROOT, "addons", n, "migrations")))
    s, index, _ = call("GET", "/heads/index.json")
    listed = {e["slug"]: e for e in index} if s == 200 else {}
    s, default, _ = call("GET", "/demo/users")
    default = {u["login"] for u in default} if s == 200 else set()
    s, page, _ = call("GET", "/showcase")
    ok(s == 200 and "/app/js/showcase.js" in str(page), "the gallery is served at /showcase")
    logins = {}
    for name in names:
        about = json.load(open(os.path.join(ROOT, "addons", name, "showcase.json"), encoding="utf-8"))
        public = os.path.join(ROOT, "addons", name, "public")
        entry = listed.get(name, {})
        ok(entry.get("path") == f"/heads/{name}/" and entry.get("name") == about["name"] and "seats" not in entry, f"{name}: listed in /heads/index.json, without its seats")
        ok(all(about.get(k) for k in ("name", "business", "tagline", "look", "rules", "adds", "domains", "card", "source", "seats")), f"{name}: showcase.json is complete")
        s, html, hd = call("GET", f"/heads/{name}/")
        ok(s == 200 and "<html" in str(html).lower() and "script-src 'self'" in hd.get("Content-Security-Policy", ""), f"{name}: its front end is served under the site's content security policy")
        low = str(html).lower()
        ok("<script>" not in low and " onclick=" not in low and "https://cdn" not in low and "fonts.googleapis" not in low, f"{name}: the page has no inline script and loads nothing from a CDN")
        ok('href="/showcase"' in str(html), f"{name}: the page links back to the gallery")
        s, _, hd = call("GET", f"/heads/{name}/{about['card']}")
        ok(s == 200 and hd.get("Content-Type", "").startswith("image/"), f"{name}: its card image is served")
        for root, _, files in os.walk(public):
            for f in files:
                if f.endswith((".js", ".html")):
                    text = open(os.path.join(root, f), encoding="utf-8").read()
                    ok(not re.search(r"(?<![\w.])(alert|confirm|prompt)\(", text), f"{name}: {f} uses no native dialog")
        # the card's figures are counted
        adds = about["adds"]
        tables = int(psql(f"select count(*) from pg_tables where schemaname = '{name}'"))
        actions = int(psql(f"select count(*) from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = '{name}' and obj_description(p.oid, 'pg_proc') like '@action%'"))
        hooks = int(psql(f"select count(*) from core.hook where handler::text like '{name}.%'"))
        asserts = sum(int(line.split()[1]) for line in open(sys.argv[3]) if line.split()[0] == name)
        got = {"tables": tables, "actions": actions, "hooks": hooks, "assertions": asserts}
        want = {k: adds.get(k) for k in got}
        ok(got == want, f"{name}: the card's figures are the real ones (counted {got}, card says {want})")
        # its seats
        s, seats, _ = call("GET", f"/demo/users?showcase={name}")
        seats = seats if s == 200 else []
        ok([u["login"] for u in seats] == [x["login"] for x in about["seats"]] and len(seats) >= 3, f"{name}: GET /demo/users?showcase={name} hands out its seats ({len(seats)})")
        ok(not {u["login"] for u in seats} & default, f"{name}: its seats stay out of the demo's sign-in list")
        for u in seats:
            ok(u["login"] not in logins, f"{name}: the login {u['login']} is its own")
            logins[u["login"]] = name
            s, me, _ = call("GET", "/me", key=u["key"])
            ok(s == 200, f"{name}: {u['login']} signs in")
        ok(any(u.get("kind") == "agent" and u.get("roles") == ["agent_readonly"] for u in seats), f"{name}: one seat is a read-only agent")
        ext = None
        if seats:
            s, listing, _ = call("GET", "/extensions", key=seats[0]["key"])
            ext = next((e for e in listing.get("data", []) if e["name"] == name), None) if s == 200 else None
            ok(ext is not None and ext["actions"], f"{name}: its first seat sees the example's actions")
            s, problem, _ = call("POST", "/crm/leads", {"name": "A visitor's lead"}, key=seats[0]["key"])
            ok(s == 403 and problem.get("code") == "demo_showroom", f"{name}: a plain write by a seat is refused (read-only showroom)")
            s, problem, hd = call("POST", f"/{name}/actions/no_such_action", {}, key=seats[0]["key"], headers={"Prefer": "dry-run"})
            ok(s == 404, f"{name}: a rehearsed call reaches the rules ({s})")
        # one company of its own, apart from the demo business
        companies = psql(f"select count(distinct u.company_id) from core.app_user u where u.login in ({', '.join(chr(39) + u['login'] + chr(39) for u in seats) or 'null'})")
        ok(companies == "1", f"{name}: its seats belong to one company")
    if failed:
        sys.exit(f"{failed} check(s) failed")
    print("== the examples answer as a public demo")


if __name__ == "__main__":
    main()
