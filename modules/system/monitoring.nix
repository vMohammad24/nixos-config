{
  config,
  lib,
  pkgs,
  ...
}: let
  desktop = config.myConfig.isDesktop;
  inherit (import ../../hosts/server/selfhost/constants.nix) serverIp internalDomain;
  node = config.services.prometheus.exporters.node;
  metricsDir = "/run/desktop-metrics";
  benchmarkDir = "/run/desktop-benchmark";
in {
  options.myConfig.monitoring.enable = lib.mkEnableOption "host metrics";

  config = lib.mkIf config.myConfig.monitoring.enable (lib.mkMerge [
    {
      services.prometheus.exporters.node = {
        enable = true;
        listenAddress =
          if desktop
          then "0.0.0.0"
          else "127.0.0.1";
        enabledCollectors =
          ["rapl" "textfile"]
          ++ lib.optionals desktop [
            "cpu"
            "cpufreq"
            "drm"
            "hwmon"
            "meminfo"
            "netdev"
            "pressure"
            "stat"
            "systemd"
            "uname"
            "vmstat"
          ];
        extraFlags =
          ["--collector.hwmon.chip-exclude=nvme"]
          ++ (
            if desktop
            then [
              "--collector.disable-defaults"
              "--collector.systemd.unit-include=^$"
              "--collector.textfile.directory=${metricsDir}"
              "--collector.textfile.directory=${benchmarkDir}"
            ]
            else ["--collector.textfile.directory=/var/lib/prometheus-node-exporter-text-files"]
          );
      };

      boot.kernelModules = ["intel_rapl_common"];
      services.udev.extraRules = ''
        SUBSYSTEM=="powercap", ACTION=="add", TEST=="energy_uj", RUN+="${pkgs.coreutils}/bin/chgrp node-exporter /sys/%p/energy_uj", RUN+="${pkgs.coreutils}/bin/chmod 0440 /sys/%p/energy_uj"
      '';
      systemd.tmpfiles.rules = ["z /sys/class/powercap/intel-rapl:*/energy_uj 0440 root node-exporter -"];
    }

    (lib.mkIf desktop {
      networking.firewall.extraInputRules = ''
        ip saddr ${serverIp} tcp dport ${toString node.port} accept
      '';
      systemd.services.prometheus-node-exporter.serviceConfig = {
        IPAddressDeny = "any";
        IPAddressAllow = ["localhost" serverIp];
        SupplementaryGroups = ["desktop-metrics"];
      };

      systemd.tmpfiles.rules = [
        "d ${benchmarkDir} 2750 vmohammad node-exporter -"
        "d ${metricsDir} 0750 desktop-metrics desktop-metrics -"
        "z ${metricsDir}/host.prom 0640 desktop-metrics desktop-metrics -"
      ];
      environment.systemPackages = [
        (pkgs.writeShellApplication {
          name = "mangohud-report";
          runtimeInputs = [pkgs.gawk pkgs.coreutils];
          text = ''
            umask 027
            output=$(mktemp ${benchmarkDir}/.mango.XXXXXX)
            trap 'rm -f "$output"' EXIT
            awk -F, -f ${./mangohud.awk} < "''${1:?pass a MangoHud CSV file}" > "$output"
            chmod 640 "$output"
            mv "$output" ${benchmarkDir}/mangohud.prom
          '';
        })
      ];

      users.groups.desktop-metrics = {};
      users.users.desktop-metrics = {
        isSystemUser = true;
        group = "desktop-metrics";
      };

      systemd.services.desktop-metrics = {
        description = "Collect boot, generation and reliability metrics";
        path = [pkgs.systemd pkgs.coreutils pkgs.gawk pkgs.getent];
        serviceConfig = {
          Type = "oneshot";
          User = "desktop-metrics";
          SupplementaryGroups = ["systemd-journal"];
          ReadWritePaths = [metricsDir];
          UMask = "0027";
          NoNewPrivileges = true;
          RestrictSUIDSGID = true;
          RemoveIPC = true;
          ProtectHome = true;
          ProtectSystem = "strict";
          PrivateTmp = true;
          TimeoutStartSec = "30s";
        };
        script = ''
          set -euo pipefail
          cd ${metricsDir}
          {
            echo "# HELP desktop_boot_seconds Seconds from kernel start to systemd startup completion."
            echo "# HELP desktop_generation Current NixOS system profile generation."
            echo "# HELP desktop_zram_original_bytes Uncompressed size of data in zram."
            echo "# HELP desktop_zram_used_bytes Memory allocated to zram."
            echo "# HELP desktop_kernel_errors Kernel error records retained for this boot."
            echo "# HELP desktop_gpu_resets AMD GPU reset attempts retained for this boot."
            echo "# HELP desktop_dns_success Whether the internal Grafana hostname resolved."
            echo "# HELP desktop_dns_duration_seconds Time to resolve the internal Grafana hostname."
            systemctl show --property=FinishTimestampMonotonic --value |
              awk '$1 > 0 {print "desktop_boot_seconds", $1 / 1000000}'
            readlink /nix/var/nix/profiles/system |
              awk -F- '$2 ~ /^[0-9]+$/ {print "desktop_generation", $2}'
            if [[ -r /sys/block/zram0/mm_stat ]]; then
              awk '{print "desktop_zram_original_bytes", $1; print "desktop_zram_used_bytes", $3}' /sys/block/zram0/mm_stat
            fi
            journalctl -k -b -p err --quiet -o json | awk 'END {print "desktop_kernel_errors", NR}'
            journalctl -k -b --quiet -o cat | awk '/amdgpu.*GPU reset begin/ {n++} END {print "desktop_gpu_resets", n+0}'
            start=$(date +%s%N)
            if timeout 5 getent ahostsv4 grafana.${internalDomain} >/dev/null; then
              echo "desktop_dns_success 1"
              echo "desktop_dns_duration_seconds $(( $(date +%s%N) - start ))e-9"
            else
              echo "desktop_dns_success 0"
            fi
          } > host.tmp
          mv host.tmp host.prom
        '';
      };
      systemd.timers.desktop-metrics = {
        wantedBy = ["timers.target"];
        timerConfig = {
          OnBootSec = "1min";
          OnUnitActiveSec = "2min";
          AccuracySec = "10s";
        };
      };
    })
  ]);
}
