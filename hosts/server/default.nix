{
  config,
  lib,
  pkgs,
  ...
}: {
  imports = [
    ./hardware-configuration.nix
    ./backups.nix
    ./deploy.nix
    ./secrets.nix
    ./selfhost
    ./nvidia-block.nix
  ];

  networking.hostName = "server";

  services.timesyncd.servers = ["162.159.200.1" "162.159.200.123"];

  systemd.services =
    lib.mapAttrs' (id: port:
      lib.nameValuePair "cloudflared-tunnel-${id}" {
        startLimitIntervalSec = 0;
        after = ["unbound.service"];
        wants = ["unbound.service"];
        environment.TUNNEL_METRICS = "127.0.0.1:${toString port}";
        serviceConfig.RestartSec = 5;
      }) (import ./tunnels.nix)
    // {
      rfkill-block-wifi = {
        wantedBy = ["multi-user.target"];
        serviceConfig = {
          Type = "oneshot";
          ExecStart = "${pkgs.util-linux}/bin/rfkill block wifi";
        };
      };

      searx = {
        startLimitIntervalSec = 0;
        serviceConfig = {
          Restart = "on-failure";
          RestartSec = 15;
        };
      };
    };

  boot.kernel.sysctl = {
    "net.ipv6.conf.all.accept_ra" = 2;
    "net.ipv6.conf.default.accept_ra" = 2;
    "net.ipv6.conf.eno2.accept_ra" = 2;
  };

  nix.settings.trusted-users = ["vmohammad"];

  myConfig.ai.enable = false;
  myConfig.backups.enable = true;
  myConfig.monitoring.enable = true;
  myConfig.rr.enable = true;
  myConfig.forgejo-runner.enable = false;
  myConfig.honcho.enable = true;
  myConfig.gpu.enable = false;
  myConfig.rffmpeg = {
    enable = true;
    role = "controller";
    interface = "eno2";
    vaapiVendorId = "0x8086";
  };
  virtualisation.docker.enable = config.myConfig.forgejo-runner.enable;

  powerManagement.cpuFreqGovernor = "powersave";
  powerManagement.powertop.enable = true;
  services.thermald.enable = true;
  boot.kernelParams = [
    "intel_pstate=no_turbo"
    "video=eDP-1:d"
    "consoleblank=60"
  ];

  services.udev.extraRules = ''
    SUBSYSTEM=="cpu", ACTION=="add", ATTR{cpufreq/energy_performance_preference}="power"
  '';

  services.logind.settings = {
    Login = {
      HandleLidSwitch = "ignore";
      HandleLidSwitchExternalPower = "ignore";
      HandleLidSwitchDocked = "ignore";
    };
  };

  systemd.sleep.settings.Sleep = {
    AllowSuspend = false;
    AllowHibernation = false;
    AllowSuspendThenHibernate = false;
    AllowHybridSleep = false;
  };

  security.sudo.extraRules = [
    {
      users = ["vmohammad"];
      commands = [
        {
          command = "/run/current-system/sw/bin/nix build --no-link --profile /nix/var/nix/profiles/system *";
          options = ["NOPASSWD"];
        }
        {
          command = "/run/current-system/sw/bin/nix-env --profile /nix/var/nix/profiles/system --set *";
          options = ["NOPASSWD"];
        }
        {
          command = "^/nix/store/[a-z0-9]{32}-nixos-system-server-[^/]+/bin/switch-to-configuration$ ^(switch|boot|test)$";
          options = ["NOPASSWD" "SETENV"];
        }
        {
          command = "^/run/current-system/sw/bin/sh$ ^-c if test -d /run/systemd/system; then systemd-run -E LOCALE_ARCHIVE -E NIXOS_INSTALL_BOOTLOADER -E NIXOS_NO_CHECK --collect --no-ask-password (--wait --verbose '?--output=cat'? --quiet '?--service-type=exec'? '?--unit=nixos-rebuild-switch-to-configuration'?|--quiet '?--service-type=exec'? '?--unit=nixos-rebuild-switch-to-configuration'? (--wait --verbose '?--output=cat'?|--pipe)) /nix/store/[a-z0-9]{32}-nixos-system-server-[^/]+/bin/switch-to-configuration (switch|boot|test); else /nix/store/[a-z0-9]{32}-nixos-system-server-[^/]+/bin/switch-to-configuration (switch|boot|test); fi$";
          options = ["NOPASSWD" "SETENV"];
        }
      ];
    }
  ];

  services.openssh = {
    enable = true;
    settings = {
      PermitRootLogin = "no";
      PasswordAuthentication = false;
    };
    openFirewall = true;
  };

  users.users.vmohammad.openssh.authorizedKeys.keys = [
    "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIBXYZZHOoZbjw3SWHxdJh2FAc7yEnusqmjcScpF0gjDW hermes@main-desktop"
  ];

  fileSystems."/mnt/HDD" = {
    device = "/dev/disk/by-uuid/a8a13d43-ce2d-43a6-b50d-34a1084722f4";
    fsType = "xfs";
    options = [
      "defaults"
      "noatime"
      "nofail"
      "x-gvfs-show"
    ];
  };

  systemd.tmpfiles.rules = ["d /mnt/HDD 0755 root root - -"];
}
