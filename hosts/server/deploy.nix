{
  config,
  lib,
  pkgs,
  ...
}: let
  runtime = with pkgs; [coreutils util-linux systemd curl config.services.postgresql.finalPackage];
  verifyPG = pkgs.writeShellApplication {
    name = "verify-deployment-postgres";
    runtimeInputs = runtime;
    text = ''
      exec unshare --net -- setpriv --reuid=restic-verify --regid=restic-verify --clear-groups \
        env -i PATH="$PATH" LOCALE_ARCHIVE=${config.i18n.glibcLocales}/lib/locale/locale-archive \
        LANG=${config.i18n.defaultLocale} ${pkgs.bash}/bin/bash ${./restore-postgresql.sh} "$@"
    '';
  };
  health = pkgs.writeShellApplication {
    name = "server-deploy-health";
    runtimeInputs = runtime;
    text = ''
      cd /
      exec timeout 60 ${pkgs.python3}/bin/python3 -I ${./deployment-health.py}
    '';
  };
  nixarr = config.nixarr.stateDir;
  state = config.myConfig.backups.state;
  apps = ["bazarr" "jellyfin" "sonarr" "radarr" "prowlarr" "seerr"];
  settings = pkgs.writeText "server-deploy.json" (builtins.toJSON {
    inherit nixarr;
    health = lib.getExe health;
    verifyPG = lib.getExe verifyPG;
    sqlite = ./backup-sqlite.py;
    vaultBackup = config.services.vaultwarden.backupDir;
    tunnels = lib.mapAttrs' (name: port: lib.nameValuePair "cloudflared-tunnel-${name}" port) (import ./tunnels.nix);
    required =
      lib.genAttrs ["qui" "bazarr" "sonarr" "radarr" "prowlarr" "grafana" "jellyfin"] (name: "${name}.db")
      // {
        vaultwarden = "db.sqlite3";
        seerr = "db.sqlite3";
      };
    services =
      lib.genAttrs apps (name: ["${nixarr}/${name}"])
      // {
        qui = ["${nixarr}/qbittorrent/qui"];
        vaultwarden = ["/var/lib/vaultwarden"];
        inherit (state) grafana tss;
        netbird-server = state.netbird;
        tealfm-piper = state.piper;
        knot-rs = state.knot;
        tranquil-pds = state.pds;
        podman-status = [];
      }
      // lib.optionalAttrs config.myConfig.honcho.enable {
        podman-honcho-api = [];
        podman-honcho-deriver = [];
      };
    postgres =
      {
        tss = ["tss"];
        status = ["podman-status"];
      }
      // lib.optionalAttrs config.myConfig.honcho.enable {
        honcho = ["podman-honcho-api" "podman-honcho-deriver"];
      };
  });
  manage = lib.getExe (pkgs.writeShellApplication {
    name = "deployment-state";
    runtimeInputs = runtime ++ [pkgs.nix];
    text = ''
      cd /
      exec ${pkgs.python3}/bin/python3 -I ${./deployment-state.py} ${settings} "$@"
    '';
  });
  rollback = pkgs.writeShellApplication {
    name = "rollback-server";
    runtimeInputs = runtime;
    text = ''
      exec 9>/run/server-deploy.lock
      flock 9
      [[ -f /run/server-deploy.pending ]] || exit 0
      ${manage} rollback "$1"
      rm -f /run/server-deploy.pending
    '';
  };
  guard = pkgs.writeShellApplication {
    name = "server-deploy";
    runtimeInputs = runtime;
    text = ''
      umask 077
      if [[ $1 == probe ]]; then exec ${lib.getExe health}; fi
      exec 9>/run/server-deploy.lock
      flock 9
      pending=/run/server-deploy.pending
      case "$1" in
        arm)
          previous=$(readlink -f /run/current-system)
          [[ $previous == /nix/store/*-nixos-system-server-* ]]
          [[ $previous == "$(readlink -f /nix/var/nix/profiles/system)" ]] || {
            echo "Running system and boot profile differ. Check server-rollback.timer." >&2
            exit 1
          }
          if [[ -e $pending ]]; then
            timer=$(systemctl show server-rollback.timer -p ActiveState --value)
            service=$(systemctl show server-rollback.service -p ActiveState --value)
            if [[ $timer != inactive || ( $service != failed && $service != inactive ) ]]; then
              echo "Deployment already pending" >&2
              exit 1
            fi
            if [[ $service == failed ]]; then
              systemctl reset-failed server-rollback.service
            fi
            echo "Replacing stale deployment marker after rollback." >&2
          fi
          id=$(cat /proc/sys/kernel/random/uuid)
          ${manage} snapshot "$id" >&2
          systemd-run --quiet --unit=server-rollback --on-active=10m --timer-property=AccuracySec=1s \
            ${rollback}/bin/rollback-server "$previous"
          echo "$id" > "$pending"
          echo "$id"
          ;;
        confirm|failure)
          read -r id
          [[ $id == "$(cat "$pending")" ]]
          systemctl is-active --quiet server-rollback.timer
          if [[ $1 == failure ]]; then exec ${manage} failure; fi
          ${manage} verify
          systemctl stop server-rollback.timer
          ${manage} complete
          rm "$pending"
          ;;
        *) exit 2 ;;
      esac
    '';
  };
in {
  environment.systemPackages = [guard health];
  environment.etc."server-deploy.json".source = settings;
  system.preSwitchChecks.deploymentSnapshot = ''
    if [[ $2 == switch || $2 == test ]] && [[ -f /run/server-deploy.pending && ! -e /etc/server-deploy.json ]]; then
      ${manage} snapshot "$(</run/server-deploy.pending)"
    fi
  '';
  system.activationScripts.deploymentRecovery = {
    deps = ["etc"];
    text = ''
      if [[ -d /var/lib/server-deploy ]]; then
        ${manage} activate "$(readlink -f "$systemConfig")"
      fi
    '';
  };
  security.sudo.extraRules = [
    {
      users = ["vmohammad"];
      commands = map (action: {
        command = "/run/current-system/sw/bin/server-deploy ${action}";
        options = ["NOPASSWD"];
      }) ["arm" "confirm" "probe" "failure"];
    }
  ];
}
