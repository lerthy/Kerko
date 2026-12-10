#!/usr/bin/env bash
# Verifies the whole Supabase backend locally, without Docker or a Supabase project:
#   1. applies supabase/migrations to a throwaway PostgreSQL cluster (with stub Supabase roles/auth),
#   2. runs the SQL RLS + payment-flow tests,
#   3. runs the Edge Function unit tests and an end-to-end run of the real functions against that database.
# Requirements: PostgreSQL server+client binaries (set PGBIN if not on PATH), Node >= 22.6.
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

PSQL_K=("$PGBIN/psql" -q -d kerko -v ON_ERROR_STOP=1)
"${PSQL_K[@]}" -f supabase/tests/local_bootstrap.sql
for f in supabase/migrations/*.sql; do echo "migration: $f"; "${PSQL_K[@]}" -f "$f"; done
echo "== SQL tests (RLS, state machine, idempotency)"; "${PSQL_K[@]}" -f supabase/tests/payment_flow.test.sql
echo "== SQL tests (groups)";                      "${PSQL_K[@]}" -f supabase/tests/groups.test.sql
echo "== SQL tests (receipts)";                    "${PSQL_K[@]}" -f supabase/tests/receipts.test.sql
echo "== SQL tests (member links)";                "${PSQL_K[@]}" -f supabase/tests/member_links.test.sql
echo "== Edge Function unit tests";                    node --experimental-strip-types --no-warnings --test supabase/functions/_shared/shared.test.ts
echo "== Edge Function end-to-end";                    node --experimental-strip-types --no-warnings supabase/tests/edge_e2e.mjs
echo "ALL BACKEND CHECKS PASSED"
