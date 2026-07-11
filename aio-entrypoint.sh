#!/bin/bash
# Boots the bundled PostgreSQL server, then hands off to Jellystat's own
# entry script. Secrets that the user didn't provide are generated once and
# persisted inside the Postgres data volume so restarts keep working.
set -euo pipefail

PGDATA=${PGDATA:-/var/lib/postgresql/data}
PG_BIN=${PG_BIN:-/usr/lib/postgresql/15/bin}
export POSTGRES_USER=${POSTGRES_USER:-postgres}
export POSTGRES_DB=${POSTGRES_DB:-jfstat}
export POSTGRES_IP=${POSTGRES_IP:-127.0.0.1}
export POSTGRES_PORT=${POSTGRES_PORT:-5432}

log() { echo "[jellystat-aio] $*"; }

run_as_postgres() {
  su postgres -s /bin/bash -c "$1"
}

start_embedded_postgres() {
  mkdir -p "$PGDATA"
  if [ "$(stat -c %U "$PGDATA")" != "postgres" ]; then
    chown -R postgres:postgres "$PGDATA"
  fi
  chmod 700 "$PGDATA"

  # Generate-and-persist secrets the user didn't supply.
  local secret_file="$PGDATA/../.jellystat-secrets"
  mkdir -p "$(dirname "$secret_file")"
  if [ -z "${POSTGRES_PASSWORD:-}" ] || [ -z "${JWT_SECRET:-}" ]; then
    if [ -f "$secret_file" ]; then
      # shellcheck disable=SC1090
      . "$secret_file"
    fi
    if [ -z "${POSTGRES_PASSWORD:-}" ] || [ -z "${JWT_SECRET:-}" ]; then
      POSTGRES_PASSWORD=${POSTGRES_PASSWORD:-$(head -c 24 /dev/urandom | base64 | tr -d '+/=')}
      JWT_SECRET=${JWT_SECRET:-$(head -c 32 /dev/urandom | base64 | tr -d '+/=')}
      printf 'POSTGRES_PASSWORD=%s\nJWT_SECRET=%s\n' "$POSTGRES_PASSWORD" "$JWT_SECRET" > "$secret_file"
      chmod 600 "$secret_file"
      log "Generated credentials (stored in $secret_file)"
    fi
  fi
  export POSTGRES_PASSWORD JWT_SECRET

  if [ ! -s "$PGDATA/PG_VERSION" ]; then
    log "Initializing PostgreSQL data directory at $PGDATA"
    run_as_postgres "$PG_BIN/initdb -D '$PGDATA' -U postgres -E UTF8 --locale=C.UTF-8 --auth-local=peer --auth-host=scram-sha-256"
  fi

  local pg_log="$PGDATA/../postgresql.log"
  touch "$pg_log" && chown postgres:postgres "$pg_log"

  log "Starting PostgreSQL"
  run_as_postgres "$PG_BIN/pg_ctl -D '$PGDATA' -w -t 60 -l '$pg_log' \
    -o \"-c listen_addresses='127.0.0.1' -c port=$POSTGRES_PORT\" start"

  # Ensure role, password, and database exist / are up to date. Quoting of the
  # password goes through psql variables to survive special characters.
  run_as_postgres "psql -v ON_ERROR_STOP=1 -v user=\"$POSTGRES_USER\" -v pass=\"$POSTGRES_PASSWORD\" postgres" <<'SQL'
SELECT format('CREATE ROLE %I LOGIN SUPERUSER', :'user')
WHERE NOT EXISTS (SELECT FROM pg_roles WHERE rolname = :'user') \gexec
SELECT format('ALTER ROLE %I LOGIN SUPERUSER PASSWORD %L', :'user', :'pass') \gexec
SQL
  run_as_postgres "psql -v ON_ERROR_STOP=1 -v db=\"$POSTGRES_DB\" -v user=\"$POSTGRES_USER\" postgres" <<'SQL'
SELECT format('CREATE DATABASE %I OWNER %I', :'db', :'user')
WHERE NOT EXISTS (SELECT FROM pg_database WHERE datname = :'db') \gexec
SQL
  log "PostgreSQL ready on 127.0.0.1:$POSTGRES_PORT (db=$POSTGRES_DB user=$POSTGRES_USER)"
}

stop_embedded_postgres() {
  run_as_postgres "$PG_BIN/pg_ctl -D '$PGDATA' -m fast -w -t 60 stop" || true
}

EMBEDDED_PG=0
case "$POSTGRES_IP" in
  127.0.0.1|localhost|::1) EMBEDDED_PG=1 ;;
  *) log "POSTGRES_IP=$POSTGRES_IP points at an external database; not starting bundled PostgreSQL" ;;
esac

[ "$EMBEDDED_PG" = 1 ] && start_embedded_postgres

# Run Jellystat's stock entrypoint in the background so we can shut both
# services down cleanly on SIGTERM (docker stop).
/entry.sh &
APP_PID=$!

shutdown() {
  log "Shutting down"
  kill -TERM "$APP_PID" 2>/dev/null || true
  wait "$APP_PID" 2>/dev/null || true
  [ "$EMBEDDED_PG" = 1 ] && stop_embedded_postgres
  exit 0
}
trap shutdown TERM INT

EXIT_CODE=0
wait "$APP_PID" || EXIT_CODE=$?
[ "$EMBEDDED_PG" = 1 ] && stop_embedded_postgres
exit $EXIT_CODE
