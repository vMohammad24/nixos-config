set -euo pipefail
script=$1
target_path="$PWD/target"
mkdir -p "$target_path"
nix() {
  if [[ $1 == build ]]; then ln -s "$target_path" "$3"; fi
}
sleep() { :; }
nh() {
  echo switch >>events
  case $mode in
    transient|stale|failed|expired|wrong)
      if [[ $(grep -c switch events) == 1 || $mode == failed ]]; then return 1; fi;;
  esac
}
ssh() {
  shift 9
  case "$*" in
    *"server-deploy arm")
      [[ $mode != snapshot_failed ]] || return 1
      echo trial;;
    *"server-deploy confirm")
      read -r token
      [[ $token == trial ]]
      echo confirm >>events;;
    *"server-deploy failure") echo failure >>events;;
    "systemctl is-active --quiet server-rollback.timer") [[ $mode != expired ]];;
    "readlink -f /run/current-system")
      if [[ $mode == wrong ]]; then echo previous; else echo "$target_path"; fi;;
    "readlink -f /run/current-system /nix/var/nix/profiles/system")
      echo "$target_path"
      if [[ $mode == stale ]]; then echo previous; else echo "$target_path"; fi;;
    bash*)
      cat >/dev/null
      echo probe >>events
      if [[ $mode == transient && $(grep -c probe events) == 1 ]]; then return 1; fi
      if [[ $mode == unstable ]]; then wc -l <events; else echo stable; fi;;
    *) exit 9;;
  esac
}
for mode in success transient failed stale expired unstable wrong snapshot_failed; do
  : >events
  status=0
  set +e
  (set -e; set --; source "$script") >"$mode.log" 2>&1
  status=$?
  set -e
  tries=$(grep -c switch events || true)
  confirms=$(grep -c confirm events || true)
  case "$mode" in
    success) [[ "$status $tries $confirms" == "0 1 1" && $(grep -c probe events) == 3 ]];;
    transient) [[ "$status $tries $confirms" == "0 2 1" && $(grep -c probe events) == 7 ]];;
    failed|stale) [[ $status != 0 && "$tries $confirms" == "2 0" ]];;
    snapshot_failed) [[ $status != 0 && "$tries $confirms" == "0 0" ]];;
    *) [[ $status != 0 && "$tries $confirms" == "1 0" ]];;
  esac
  echo "$mode passed"
done
