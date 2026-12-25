previous=$(readlink -f /run/current-system)
status=0
nh os switch "$@" || status=$?
elapsed=$SECONDS
if (( status == 0 )); then
  message="Switch complete in ${elapsed}s"
  current=$(readlink -f /run/current-system)
  if [[ $previous != "$current" ]]; then
    nvd diff "$previous" "$current" || echo "Could not compare generations" >&2
  fi
else
  message="Switch failed after ${elapsed}s"
fi
notify-send "NixOS" "$message" || true
if [[ -w /run/desktop-benchmark ]]; then
  tmp=$(mktemp /run/desktop-benchmark/build.XXXXXX)
  printf 'desktop_build_duration_seconds %s\n' "$elapsed" > "$tmp"
  chmod 644 "$tmp"
  mv "$tmp" /run/desktop-benchmark/build.prom
fi
exit "$status"
