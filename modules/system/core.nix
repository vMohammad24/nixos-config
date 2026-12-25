{
  config,
  pkgs,
  lib,
  inputs,
  ...
}: let
  isDesktop = config.myConfig.isDesktop;
in {
  nixpkgs.overlays = [
    inputs.nix-cachyos-kernel.overlays.pinned
    (final: prev: {
      espeak-ng = prev.espeak-ng.override {mbrolaSupport = false;};
    })
  ];
  nixpkgs.config.rocmSupport = isDesktop;
  boot.loader.efi.canTouchEfiVariables = true;
  boot.loader.limine = {
    enable = true;
    efiInstallAsRemovable = true;
    resolution = lib.mkIf isDesktop "2560x1440";
    maxGenerations = 10;
  };

  boot.kernelPackages =
    if isDesktop
    then pkgs.cachyosKernels.linuxPackages-cachyos-bore-lto-x86_64-v3
    else pkgs.cachyosKernels.linuxPackages-cachyos-server;

  networking = {
    networkmanager.enable = false;
    useNetworkd = isDesktop;

    hosts = lib.mkIf isDesktop {
      "0.0.0.0" = [
        "paradise-s1.battleye.com"
        "test-s1.battleye.com"
        "paradiseenhanced-s1.battleye.com"
      ];
    };

    nftables.enable = true;

    firewall = {
      enable = true;
      trustedInterfaces = lib.optionals isDesktop ["virbr0"];
    };
  };

  systemd.network.networks."10-enp5s0" = lib.mkIf isDesktop {
    matchConfig.Name = "enp5s0";

    dns = [
      "192.168.1.31"
      "1.1.1.1"
      "1.0.0.1"
    ];

    domains = [
      "~lan.vmohammad.dev"
    ];

    networkConfig = {
      DHCP = "ipv4";
      IPv6AcceptRA = true;
    };

    dhcpV4Config.UseDNS = false;
    dhcpV6Config.UseDNS = false;
    ipv6AcceptRAConfig.UseDNS = false;
  };

  systemd.network.links."10-enp5s0" = lib.mkIf isDesktop {
    matchConfig.OriginalName = "enp5s0";
    linkConfig.WakeOnLan = "magic";
  };

  time.timeZone = "Asia/Amman";

  nix = {
    settings = {
      experimental-features = ["nix-command" "flakes"];
      auto-optimise-store = true;
      max-jobs = lib.mkDefault 2;
      cores = lib.mkDefault (
        if isDesktop
        then 8
        else 4
      );
      trusted-users = lib.optionals isDesktop ["vmohammad"];
      extra-substituters =
        ["https://cache.lantian.pub/lantian"]
        ++ lib.optionals isDesktop [
          "https://hyprland.cachix.org"
          "https://framr.cachix.org"
          "https://vicinae.cachix.org"
          "https://nix-amd-ai.cachix.org"
          "https://niri-nix.cachix.org"
        ];
      extra-trusted-public-keys =
        ["lantian:WVGO7vsRMSEN+h7Lp7kv6SAmrkEXgUGbbXm7jMDjBuQ="]
        ++ lib.optionals isDesktop [
          "hyprland.cachix.org-1:a7pgxzMz7+chwVL3/pzj6jIBMioiJM7ypFP8PwtkuGc="
          "framr.cachix.org-1:Nn6BXpOrE0I1sO89xW8l2WVcf2FD4UqU6PD30sgRLZk="
          "vicinae.cachix.org-1:1kDrfienkGHPYbkpNj1mWTr7Fm1+zcenzgTizIcI3oc="
          "nix-amd-ai.cachix.org-1:F4OU4vw/lV2oiG6SBHZ+nqjl4EFJuqI4X9A7pvaBmhQ="
          "niri-nix.cachix.org-1:SvFtqpDcf7Sm1SMJdby1/+Y+6f3Yt3/3PMcSTKPJNJ0="
        ];
    };
    extraOptions = lib.optionalString isDesktop ''
      !include /run/agenix/nix_conf
    '';
  };

  security.polkit.enable = true;

  documentation = {
    man.cache.enable = false;
    doc.enable = false;
    info.enable = false;
    nixos.enable = false;
  };

  virtualisation.vmVariant = {
    virtualisation.memorySize = 8192;
    virtualisation.cores = 6;
  };

  boot.kernelParams = ["zswap.enabled=0"];

  zramSwap = {
    enable = true;
    memoryPercent = 50;
  };

  systemd.services.nix-daemon.serviceConfig = {
    MemoryHigh = "75%";
    OOMScoreAdjust = 500;
  };

  security.pam.loginLimits = [
    {
      domain = "@users";
      type = "-";
      item = "memlock";
      value = "unlimited";
    }
  ];

  system.stateVersion = "25.11";
}
