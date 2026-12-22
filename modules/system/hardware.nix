{
  lib,
  pkgs,
  config,
  ...
}: {
  config = lib.mkIf config.myConfig.isDesktop {
    hardware.graphics = {
      enable = true;
      enable32Bit = true;

      extraPackages = with pkgs; [
        rocmPackages.clr.icd
        rocmPackages.clr
        libva
        libva-utils
        mesa
      ];
    };

    hardware.bluetooth = {
      enable = true;
    };

    powerManagement.cpuFreqGovernor = "performance";

    hardware.openrazer.enable = true;
    hardware.openrazer.users = ["vmohammad"];
    environment.systemPackages = with pkgs; [openrazer-daemon];

    services.xserver.videoDrivers = lib.mkDefault ["amdgpu"];
    hardware.amdgpu.overdrive.enable = true;
    services.lact.enable = true;

    boot.kernelModules = ["i2c-dev"];

    systemd.services.openrgb-rgb-off = {
      description = "Turn off GPU and RAM RGB";
      wantedBy = ["multi-user.target"];
      after = ["systemd-modules-load.service"];
      script = ''
        ${pkgs.openrgb}/bin/openrgb -d "HyperX Fury RGB" -m Static -c 000000 -d "Sapphire Radeon RX 9070 XT Nitro+" -m Off -d "Razer Huntsman V2 TKL" -m Off
      '';
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
      };
    };

    boot.initrd.kernelModules = [
      "amdgpu"
      "usbmon"
    ];

    environment.sessionVariables = {
      NIXOS_OZONE_WL = "1";
      GDK_BACKEND = "wayland,x11";
    };

    boot.kernel.sysctl."vm.max_map_count" = 2097152;

    services.udev.extraRules = ''
      # WlMouse (beast) 8k dongle
      SUBSYSTEM=="hidraw", ATTRS{idVendor}=="36a7", MODE="0666", TAG+="uaccess"
      SUBSYSTEM=="usb", ATTRS{idVendor}=="36a7", MODE="0666", TAG+="uaccess"

      # KVM
      KERNEL=="udmabuf", GROUP="kvm", MODE="0660"

      # Razer Huntsman TKL V2 (1532:026B) - force 8kHz polling rate
      SUBSYSTEM=="hid", KERNEL=="0003:1532:026B.*", ATTR{poll_rate}="8000"
      SUBSYSTEM=="usb", ATTRS{idVendor}=="1532", ATTRS{idProduct}=="026b", TEST=="power/control", ATTR{power/control}="on", ATTR{power/autosuspend_delay_ms}="-1"
    '';

    boot.supportedFilesystems = ["ntfs3"];

    fileSystems."/mnt/sam" = {
      device = "/dev/disk/by-uuid/d0dcdc59-c697-4040-a0dd-3b1fe339a184";
      fsType = "xfs";
      options = [
        "defaults"
        "noatime"
        "nofail"
        "logbsize=256k"
      ];
    };

    # network stuff
    boot.kernel.sysctl = {
      "net.core.default_qdisc" = "fq";
      "net.ipv4.tcp_congestion_control" = "bbr";
      "net.core.rmem_max" = 16777216;
      "net.core.wmem_max" = 16777216;
      "net.ipv4.tcp_rmem" = "4096 87380 16777216";
      "net.ipv4.tcp_wmem" = "4096 65536 16777216";
      "net.core.netdev_max_backlog" = 16384;
      "net.ipv4.tcp_mtu_probing" = 1;
      "net.ipv4.tcp_fastopen" = 3;
      "net.ipv4.tcp_slow_start_after_idle" = 0;
    };
  };
}
