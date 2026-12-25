{pkgs, ...}: let
  rollback = pkgs.writeShellApplication {
    name = "rollback-server";
    runtimeInputs = [pkgs.nix pkgs.util-linux pkgs.coreutils];
    text = ''
      exec 9>/run/server-deploy.lock
      flock 9
      [[ -f /run/server-deploy.pending ]] || exit 0
      nix-env --profile /nix/var/nix/profiles/system --set "$1"
      "$1/bin/switch-to-configuration" switch
      rm -f /run/server-deploy.pending
    '';
  };
  guard = pkgs.writeShellApplication {
    name = "server-deploy";
    runtimeInputs = [pkgs.systemd pkgs.util-linux pkgs.coreutils];
    text = ''
      exec 9>/run/server-deploy.lock
      flock 9
      pending=/run/server-deploy.pending
      case "$1" in
        arm)
          [[ ! -e $pending ]] || { echo "Deployment already pending" >&2; exit 1; }
          previous=$(readlink -f /run/current-system)
          [[ $previous == /nix/store/*-nixos-system-server-* ]]
          [[ $previous == "$(readlink -f /nix/var/nix/profiles/system)" ]]
          id=$(cat /proc/sys/kernel/random/uuid)
          systemd-run --quiet --unit=server-rollback --on-active=10m --timer-property=AccuracySec=1s \
            ${rollback}/bin/rollback-server "$previous"
          echo "$id" > "$pending"
          echo "$id"
          ;;
        confirm)
          read -r id
          [[ $id == "$(cat "$pending")" ]]
          systemctl is-active --quiet server-rollback.timer
          systemctl stop server-rollback.timer
          rm "$pending"
          ;;
        *) exit 2 ;;
      esac
    '';
  };
in {
  environment.systemPackages = [guard];
  security.sudo.extraRules = [
    {
      users = ["vmohammad"];
      commands = map (action: {
        command = "/run/current-system/sw/bin/server-deploy ${action}";
        options = ["NOPASSWD"];
      }) ["arm" "confirm"];
    }
  ];
}
