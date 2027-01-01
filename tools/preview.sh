#!/bin/sh
# ./tools/preview.sh [port] [dbname]: the examples as a public demo runs them, on this machine, until Ctrl-C.
# http://127.0.0.1:<port>/showcase is the gallery and /heads/<example>/ each front end. The add-ons are linked, so a
# change to a file in public/ shows on reload; a change to a migration or a demo.sql needs a restart (the database is
# created again). Run ./test.sh once first: it fetches SORlean and installs its Python packages into .sorlean/.
# Needs the same PostgreSQL variables as ./test.sh (PGHOST, PGPORT, PGUSER, PGPASSWORD).
PORT=${1:-8090}; DB=${2:-sorlean_showcase_preview}
cd "$(dirname "$0")/.." || exit 1
ROOT=$(pwd); VERSION=$(tr -d ' \n\r' < SORLEAN_VERSION); TREE="$ROOT/.sorlean/$VERSION"; PY=${PY:-$ROOT/.sorlean/venv/bin/python}
[ -f "$TREE/.sorlean-version" ] && [ -x "$PY" ] || { echo "run ./test.sh once first"; exit 1; }
rm -rf "$TREE/addons"; mkdir -p "$TREE/addons"
for a in addons/*; do [ ! -d "$a" ] || ln -s "$ROOT/$a" "$TREE/addons/$(basename "$a")"; done
dropdb --if-exists "$DB" 2>/dev/null; createdb "$DB" || exit 1
export DATABASE_URL="dbname=$DB" PORT SORLEAN_SEED_DEMO=1 SORLEAN_PUBLIC_DEMO=1 SORLEAN_EMAIL_PROVIDER=console WEB_CONCURRENCY=1
export SORLEAN_GATEWAY_PASSWORD=$("$PY" -c "import secrets; print(secrets.token_hex(20))")
export SORLEAN_SECRET_KEY=$("$PY" -c "import secrets; print(secrets.token_hex(32))")
unset SORLEAN_ADDONS SORLEAN_AUTO_MIGRATE REDIS_URL
TMPDIR=$(mktemp -d); export TMPDIR   # the demo's keys and the generated contract, apart from any other run's
cd "$TREE" && exec "$PY" server/bootstrap.py serve
