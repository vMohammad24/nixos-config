set -euo pipefail
umask 077
work=$(mktemp -d /var/tmp/pg-restore.XXXXXXXX)
export PGDATA="$work/data" PGHOST="$work" PGUSER=restic_restore PGDATABASE=postgres
cleanup() {
  if [[ -e "$PGDATA/postmaster.pid" ]]; then
    pg_ctl -D "$PGDATA" -m immediate -w stop >/dev/null
  fi
  rm -rf "$work"
}
trap cleanup EXIT

initdb --no-sync --username="$PGUSER" --encoding=UTF8 --auth-local=trust --auth-host=reject >/dev/null
pg_ctl -l "$work/server.log" -o "-F -k $work -c listen_addresses='' -c unix_socket_permissions=0700" -w start >/dev/null
if ! psql -Xq -v ON_ERROR_STOP=1 -f - >"$work/result" 2>"$work/errors"; then
  echo "PostgreSQL dump failed to restore" >&2
  exit 1
fi
for database in "$@"; do
  tables=$(psql -XAtq -v ON_ERROR_STOP=1 -d "$database" -c \
    "SELECT count(*) FROM pg_tables WHERE schemaname NOT IN ('pg_catalog', 'information_schema')")
  if (( tables < 1 )); then
    echo "No application tables in restored $database" >&2
    exit 1
  fi
  echo "Verified $tables tables in restored $database"
done
