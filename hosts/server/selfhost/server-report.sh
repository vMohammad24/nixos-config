case ${1-} in
  --check-health | --publish | "") ;;
  *) echo "Usage: server-report [--check-health|--publish]" >&2; exit 2 ;;
esac

probe() {
  local code
  code=$(curl -q --noproxy '*' -s --max-time 5 -o /dev/null -w '%{http_code}' "$1") || return 1
  [[ $code == 200 ]]
}

declare -A pids=()
for name in "${!checks[@]}"; do
  probe "${checks[$name]}" &
  pids[$name]=$!
done

failed=()
for name in "${!checks[@]}"; do
  if ! wait "${pids[$name]}"; then
    failed+=("$name")
  fi
done
health="$((${#checks[@]} - ${#failed[@]}))/${#checks[@]} endpoints healthy"
if ((${#failed[@]})); then
  health+=" (failed: ${failed[*]})"
fi
if [[ ${1-} == --check-health ]]; then
  echo "$health"
  ((${#failed[@]} == 0))
  exit
fi

backup_age() {
  local path metric timestamp now age damaged
  path="/var/lib/prometheus-node-exporter-text-files/restic_backup_$1.prom"
  if ! read -r metric timestamp < "$path" ||
     [[ $metric != restic_backup_last_success_timestamp_seconds* || ! $timestamp =~ ^[0-9]+$ ]]; then
    echo "unknown"
    return
  fi
  now=$(date +%s)
  age=$((now - timestamp))
  printf '%dh ago' "$((age / 3600))"
  if ((age > 129600)); then printf ' (stale)'; fi
  while read -r metric damaged; do
    if [[ $metric == restic_damaged_sqlite_databases* && $damaged =~ ^[1-9][0-9]*$ ]]; then
      printf ' (%s damaged SQLite copies quarantined)' "$damaged"
    fi
  done < "$path"
}

summary() {
  echo "$health"
  echo "Failed units: $(systemctl show -p NFailedUnits --value)"
  echo "Last completed backup: local $(backup_age local), S3 $(backup_age s3)"
  echo "Nix cleanup: $(systemctl show nh-clean.service -p Result --value)"
  echo "NixOS $(</run/current-system/nixos-version)"
  if [[ ! /run/current-system/kernel -ef /run/booted-system/kernel ]]; then
    echo "A reboot is pending for the new kernel."
  fi
}

if [[ ${1-} == --publish ]]; then
  summary | curl -q --noproxy '*' -fsS --max-time 10 -o /dev/null \
    -H 'Title: Weekly server report' --data-binary @- "$topic"
else
  summary
fi
