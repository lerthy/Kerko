#!/usr/bin/env bash
# Starts a throwaway local backend for developing the payer web page, no Docker or Supabase project needed:
# PostgreSQL + the real migrations + the real Edge Functions behind Supabase-shaped URLs on http://127.0.0.1:54321.
# Prints demo payment links (payable, paid, cancelled, expired). Everything is discarded on Ctrl+C.
set -euo pipefail
cd "$(dirname "$0")/.."
PGBIN="${PGBIN:-$(dirname "$(command -v initdb || command -v /opt/homebrew/opt/postgresql@14/bin/initdb)")}"
PORT="${PGPORT:-54329}"
TMP="$(mktemp -d)"
trap '"$PGBIN/pg_ctl" -D "$TMP/data" stop -m fast >/dev/null 2>&1 || true; rm -rf "$TMP"' EXIT
export PGHOST=127.0.0.1 PGPORT="$PORT" PGUSER=postgres PSQL="$PGBIN/psql"
"$PGBIN/initdb" -D "$TMP/data" -U postgres --auth=trust >/dev/null
"$PGBIN/pg_ctl" -D "$TMP/data" -o "-p $PORT -c listen_addresses=127.0.0.1 -c unix_socket_directories=" -l "$TMP/pg.log" -w start >/dev/null
"$PGBIN/psql" -q -d postgres -c "create database kerko"
K=("$PGBIN/psql" -q -d kerko -v ON_ERROR_STOP=1)
"${K[@]}" -f supabase/tests/local_bootstrap.sql >/dev/null
for f in supabase/migrations/*.sql; do "${K[@]}" -f "$f" >/dev/null; done
node --experimental-strip-types --no-warnings supabase/tests/dev_server.mjs
