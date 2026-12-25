target=vmohammad@192.168.1.31
remote() {
  ssh -o BatchMode=yes -o ConnectTimeout=5 -o ServerAliveInterval=5 -o ServerAliveCountMax=2 "$target" "$@"
}

health() {
  remote bash -se -o pipefail <<'CHECK'
for unit in sshd nginx postgresql unbound netbird-server prometheus jellyfin vaultwarden nscd wg qbittorrent cloudflared-tunnel-*.service; do
  systemctl is-active --quiet "$unit" || { echo "$unit unavailable" >&2; exit 1; }
done
mountpoint -q /mnt/HDD
pg_isready -q
getent ahostsv4 home.lan.vmohammad.dev | grep -Fq 192.168.1.31
curl -fsS --max-time 8 -o /dev/null https://home.lan.vmohammad.dev
curl -fsS --max-time 8 http://127.0.0.1:9713/metrics | grep '^qbittorrent_app_version{' >/dev/null || {
  echo "qBittorrent API metrics unavailable" >&2
  exit 1
}
failed=$(systemctl --failed --no-legend --plain)
[[ -z $failed ]] || { echo "$failed" >&2; exit 1; }
server-report --check-health
CHECK
}

switch_server() {
  nh os switch "$system" --target-host "$target" --build-host localhost --elevation-strategy passwordless
}

wait_healthy() {
  local attempt
  for attempt in {1..12}; do
    if [[ $(remote readlink -f /run/current-system) == "$system" ]] && health; then
      return 0
    fi
    echo "Health check $attempt failed." >&2
    if (( attempt < 12 )); then sleep 10; fi
  done
  return 1
}

check_profile() {
  local paths expected
  paths=$(remote readlink -f /run/current-system /nix/var/nix/profiles/system)
  expected=${1:-${paths%%$'\n'*}}
  [[ $paths == "$expected"$'\n'"$expected" ]] || {
    echo "Running system and boot profile do not both match $expected" >&2
    return 1
  }
}

if [[ ${1:-} == --check ]]; then
  health
  check_profile
  exit
fi
[[ $# == 0 ]] || { echo "Usage: nrbs [--check]" >&2; exit 2; }
tmp=$(mktemp -d)
cleanup() {
  rm -rf "$tmp"
  if [[ -n ${id:-} ]]; then
    echo "Deployment unconfirmed. Check server-rollback.timer on the server." >&2
  fi
}
trap cleanup EXIT
nix build --out-link "$tmp/server" .#nixosConfigurations.server.config.system.build.toplevel
system=$(readlink -f "$tmp/server")
nix copy --to "ssh://$target" "$system"
guard='sudo -n /run/current-system/sw/bin/server-deploy'
started=$SECONDS
id=$(remote "$guard arm")
echo "Rollback armed for ten minutes. Checking the new generation before confirming."
if ! switch_server; then
  echo "Switch failed. Checking whether the target generation recovered." >&2
  wait_healthy
  if (( SECONDS - started >= 300 )); then
    echo "Too little time left before rollback to retry the switch." >&2
    exit 1
  fi
  remote systemctl is-active --quiet server-rollback.timer
  echo "Target recovered. Retrying the switch once to persist the generation."
  switch_server
fi
wait_healthy
check_profile "$system"
remote "$guard confirm" <<<"$id"
unset id
echo "Server healthy. Rollback cancelled."
