{
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.myConfig.backups;
  backupRoot = "/var/backup/server";
  postgresqlBackupDir = "/var/backup/postgresql";
  vaultwardenBackup = "${backupRoot}/vaultwarden";
  statePaths = lib.unique (lib.concatLists (lib.attrValues cfg.state));
  sqliteDir = "/var/tmp/restic-sqlite";
  backupPaths = cfg.paths ++ statePaths ++ [sqliteDir];
  hdd = "/mnt/HDD";
  mountCheck = {
    RequiresMountsFor = hdd;
    AssertPathIsMountPoint = hdd;
  };
  metricsDir = "/var/lib/prometheus-node-exporter-text-files";

  recordBackupSuccess = pkgs.writeShellScript "record-restic-backup-success" ''
    set -eu
    backup_name="$1"
    metric_tmp="${metricsDir}/restic_backup_''${backup_name}.prom.tmp"
    ${pkgs.coreutils}/bin/printf \
      'restic_backup_last_success_timestamp_seconds{backup="%s"} %s\n' \
      "$backup_name" "$(${pkgs.coreutils}/bin/date +%s)" >"$metric_tmp"
    read -r damaged < /var/tmp/sqlite-damaged-count
    ${pkgs.coreutils}/bin/printf 'restic_damaged_sqlite_databases{backup="%s"} %s\n' \
      "$backup_name" "$damaged" >>"$metric_tmp"
    ${pkgs.coreutils}/bin/chmod 0644 "$metric_tmp"
    ${pkgs.coreutils}/bin/mv "$metric_tmp" \
      "${metricsDir}/restic_backup_''${backup_name}.prom"
  '';

  pgRestore = pkgs.writeShellScript "restore-postgresql" (builtins.readFile ./restore-postgresql.sh);
  restoreDatabases = ["tss" "status"] ++ lib.optional config.myConfig.honcho.enable "honcho";

  restoreTest = pkgs.writeShellScript "restic-restore-test" ''
    set -eu
    umask 077
    restore_root=$(${pkgs.coreutils}/bin/mktemp -d /var/tmp/restore.XXXXXXXX)
    trap '${pkgs.coreutils}/bin/rm -rf "$restore_root"' EXIT
    ${pkgs.restic}/bin/restic restore latest \
      --no-cache \
      --include ${postgresqlBackupDir}/all.sql \
      --target "$restore_root"
    ${pkgs.util-linux}/bin/unshare --net -- \
      ${pkgs.util-linux}/bin/setpriv --reuid=restic-verify --regid=restic-verify --clear-groups \
      ${pkgs.coreutils}/bin/env -i \
      PATH=${lib.makeBinPath [config.services.postgresql.finalPackage pkgs.coreutils]} \
      LOCALE_ARCHIVE=${config.i18n.glibcLocales}/lib/locale/locale-archive \
      LANG=${config.i18n.defaultLocale} \
      ${pgRestore} ${lib.escapeShellArgs restoreDatabases} \
      < "$restore_root${postgresqlBackupDir}/all.sql"
  '';

  mkRestoreTest = name: extra:
    lib.recursiveUpdate {
      description = "Restore-test the ${name} Restic backup";
      after = ["network-online.target"];
      wants = ["network-online.target"];
      serviceConfig = {
        Type = "oneshot";
        RuntimeDirectory = "restic-restore-test-${name}";
        ExecStart = restoreTest;
        NoNewPrivileges = true;
        PrivateTmp = true;
        ProtectHome = true;
        ProtectSystem = "strict";
      };
    }
    extra;

  mkBackup = destination: {
    initialize = true;
    paths = backupPaths ++ ["${postgresqlBackupDir}/all.sql"];
    repository = destination.repository or null;
    passwordFile = destination.passwordFile or null;
    environmentFile = destination.environmentFile or null;
    timerConfig = destination.timerConfig;
    backupPrepareCommand = ''
      #!${pkgs.runtimeShell}
      set -eu
      ${pkgs.python3}/bin/python3 ${./backup-sqlite.py} ${sqliteDir} ${lib.escapeShellArgs statePaths}
    '';
    extraBackupArgs = ["--exclude-file=/var/tmp/sqlite-excludes"];
    pruneOpts = [
      "--keep-daily 7"
      "--keep-weekly 5"
      "--keep-monthly 12"
      "--keep-yearly 3"
    ];
    checkOpts = ["--read-data-subset=5%"];
  };
in {
  imports = [./backup-state.nix];

  options.myConfig.backups = {
    state = lib.mkOption {
      type = lib.types.attrsOf (lib.types.listOf lib.types.str);
      default = {};
      description = "Service directories to include with online SQLite snapshots.";
    };

    enable = lib.mkEnableOption "encrypted Restic backups for server state";

    paths = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [
        vaultwardenBackup
      ];
      description = "Server state paths to include.";
    };
  };

  config = lib.mkIf cfg.enable {
    users.groups.restic-verify = {};
    users.users.restic-verify = {
      isSystemUser = true;
      group = "restic-verify";
    };

    systemd.tmpfiles.rules = [
      "d ${backupRoot} 0711 root root - -"
      "d /mnt/HDD/backups 0700 root root - -"
      "d ${metricsDir} 0755 root root - -"
    ];

    services.vaultwarden.backupDir = vaultwardenBackup;

    services.postgresqlBackup = {
      enable = true;
      backupAll = true;
      location = postgresqlBackupDir;
      compression = "none";
      startAt = "*-*-* 02:00:00";
    };

    services.restic.backups = {
      local = mkBackup {
        repository = "/mnt/HDD/backups/restic-server";
        passwordFile = config.age.secrets.restic-local-password.path;
        timerConfig = {
          OnCalendar = "*-*-* 03:00:00";
          Persistent = true;
          RandomizedDelaySec = "30m";
        };
      };

      s3 = mkBackup {
        environmentFile = config.age.secrets.restic-s3-env.path;
        timerConfig = {
          OnCalendar = "*-*-* 04:00:00";
          Persistent = true;
          RandomizedDelaySec = "30m";
        };
      };
    };

    systemd.services = {
      restic-backups-local = {
        requires = [
          "backup-vaultwarden.service"
          "postgresqlBackup.service"
        ];
        after = [
          "backup-vaultwarden.service"
          "postgresqlBackup.service"
        ];
        unitConfig = mountCheck;
        serviceConfig.ExecStartPost = "${recordBackupSuccess} local";
      };
      restic-backups-s3 = {
        unitConfig = lib.mkIf config.myConfig.rr.enable mountCheck;
        requires = [
          "backup-vaultwarden.service"
          "postgresqlBackup.service"
        ];
        after = [
          "backup-vaultwarden.service"
          "postgresqlBackup.service"
        ];
        serviceConfig.ExecStartPost = "${recordBackupSuccess} s3";
      };

      restic-restore-test-local = mkRestoreTest "local" {
        unitConfig = mountCheck;
        serviceConfig.ReadWritePaths = [
          "/mnt/HDD/backups/restic-server/locks"
        ];
        environment = {
          RESTIC_REPOSITORY = "/mnt/HDD/backups/restic-server";
          RESTIC_PASSWORD_FILE = config.age.secrets.restic-local-password.path;
        };
      };

      restic-restore-test-s3 = mkRestoreTest "s3" {
        serviceConfig.EnvironmentFile = config.age.secrets.restic-s3-env.path;
      };
    };

    systemd.timers = {
      restic-restore-test-local = {
        wantedBy = ["timers.target"];
        timerConfig = {
          OnCalendar = "*-*-01 05:00:00";
          Persistent = true;
          RandomizedDelaySec = "30m";
        };
      };
      restic-restore-test-s3 = {
        wantedBy = ["timers.target"];
        timerConfig = {
          OnCalendar = "*-*-01 06:00:00";
          Persistent = true;
          RandomizedDelaySec = "30m";
        };
      };
    };
  };
}
