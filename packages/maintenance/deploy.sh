target=vmohammad@192.168.1.31
remote() {
  ssh -o BatchMode=yes -o ConnectTimeout=5 -o ServerAliveInterval=5 -o ServerAliveCountMax=2 "$target" "$@"
}

health() {
  remote bash -se <<'CHECK'
for unit in sshd nginx postgresql unbound netbird-server prometheus jellyfin vaultwarden cloudflared-tunnel-*.service; do
  systemctl is-active --quiet "$unit" || { echo "$unit unavailable" >&2; exit 1; }
done
mountpoint -q /mnt/HDD
pg_isready -q
getent ahostsv4 home.lan.vmohammad.dev | grep -Fq 192.168.1.31
curl -fsS --max-time 8 -o /dev/null https://home.lan.vmohammad.dev
systemctl --failed --no-legend --plain | grep . && exit 1
server-report --check-health
CHECK
}

if [[ ${1:-} == --check ]]; then
  health
  exit
fi
[[ $# == 0 ]] || { echo "Usage: nrbs [--check]" >&2; exit 2; }
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
nix build --out-link "$tmp/server" .#nixosConfigurations.server.config.system.build.toplevel
system=$(readlink -f "$tmp/server")
nix copy --to "ssh://$target" "$system"
guard='sudo -n /run/current-system/sw/bin/server-deploy'
id=$(remote "$guard arm")
echo "Rollback armed for ten minutes. Checking the new generation before confirming."
nh os switch "$system" --target-host "$target" --build-host localhost --elevation-strategy passwordless
for attempt in {1..12}; do
  if [[ $(remote readlink -f /run/current-system) == "$system" ]] && health; then
    remote "$guard confirm" <<<"$id"
    echo "Server healthy. Rollback cancelled."
    exit 0
  fi
  echo "Health check $attempt failed. Retrying in 10s." >&2
  sleep 10
done
echo "Health checks failed. Server rollback remains armed." >&2
exit 1
