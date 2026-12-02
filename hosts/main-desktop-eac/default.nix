{
  lib,
  pkgs,
  inputs,
  ...
}: {
  imports = [
    ../main-desktop/hardware-configuration.nix
  ];

  networking.hostName = "main-desktop-eac";

  fileSystems."/" = {
    device = "/dev/disk/by-uuid/10dbff9a-e812-40f6-9c18-317fcaa5a557";
    fsType = "ext4";
  };

  fileSystems."/boot" = {
    device = "/dev/disk/by-uuid/074A-A538";
    fsType = "vfat";
    options = [
      "fmask=0022"
      "dmask=0022"
    ];
  };

  boot.initrd.availableKernelModules = [
    "uas"
    "usb_storage"
  ];

  boot.initrd.kernelModules = [
    "amdgpu"
  ];

  myConfig.eac.enable = true;
  myConfig.desktops.hyprland.enable = true;

  nixpkgs.config.rocmSupport = lib.mkForce false;
  nix.extraOptions = lib.mkForce "";

  hardware.graphics = {
    enable = true;
    enable32Bit = true;
    extraPackages = with pkgs; [
      libva
      libva-utils
      mesa
    ];
  };

  hardware.bluetooth.enable = true;
  services.xserver.videoDrivers = ["amdgpu"];
  powerManagement.cpuFreqGovernor = "performance";
  boot.kernel.sysctl."vm.max_map_count" = 2097152;

  services.pipewire = {
    enable = true;
    pulse.enable = true;
    alsa.enable = true;
    alsa.support32Bit = true;
  };
  security.rtkit.enable = true;

  services.gnome.gnome-keyring.enable = true;
  services.udisks2.enable = true;
  services.gvfs.enable = true;

  programs.fish.enable = true;
  programs.firefox = {
    enable = true;
    package = pkgs.wrapFirefox (pkgs.firefox-unwrapped.override {
      onnxruntime = pkgs.onnxruntime.override {rocmSupport = false;};
    }) {};
  };
  programs.gamemode.enable = true;
  programs.gamescope = {
    enable = true;
    capSysNice = false;
  };
  programs.nix-ld = {
    enable = true;
    libraries = with pkgs; [
      stdenv.cc.cc
      stdenv.cc.cc.lib
      vulkan-loader
      zlib
      fuse3
      icu
      nss
      openssl
      curl
      expat
    ];
  };

  services.getty.autologinUser = "vmohammad";
  users.users.vmohammad = {
    isNormalUser = true;
    shell = pkgs.fish;
    extraGroups = [
      "wheel"
      "gamemode"
      "video"
      "render"
    ];
    openssh.authorizedKeys.keys = [
      "ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAABgQDQ5pU3r+Ne1Tc/w4mf0z6J2VjZPj1aQ9eFvVUAPJHmc9CRL8IbcD06DwoCYkA7uYzgSdOZ/1wjGhtyJrNPsewEXcW1ORdsjeZFrtW0NEuasGzG/grYIVzWG2GwIajI+5871OPcKSRmm6oewRJBIiJ0zqq90CL1pXN21doPwyl4M4ib5SPKK7rn5up5uIYDyN5p2tnNf1QhNJPaNT1EcCX3GZJQfkCAx6CK40MkYkc35kW2nfyrv3fviSvUnyWSKrxg2iuSLgHSCu6oNo8K7iwwPNoUVa3CC4wi8yQ3UMpCC5qzDPxHdWgvIuU4CfNKKY43XZ7S0mZn4CPjRNzvJvmuPZDmeen6vme0QQi6YEcSS1imrrmiPEMT3xCZFPkineExfcDd+KArd5mjrStclt1YZITTVN75GMMXfrj0W/jt42A0YzoMb6b1VWx1nlFObXPj40Fx9qAvqG7bElpnIrbZGafAXnJELV6T2GfLPhmYh4dPm/Y2BrOZXGvYORBHbJE= vmohammad@DESKTOP-5AQM705"
    ];
  };

  services.openssh = {
    enable = true;
    settings = {
      PermitRootLogin = "no";
      PasswordAuthentication = false;
    };
  };

  environment.systemPackages = with pkgs; [
    epic-games-launcher
    vesktop
    feishin
    thunar
    hyprpicker
    pavucontrol
    btop
    udiskie
    wl-clipboard
    grim
    slurp
    playerctl
    pamixer
    git
    vim
    wget
    curl
    unzip
    inputs.wl-mouse.packages.${pkgs.stdenv.hostPlatform.system}.default
  ];
}
