{
  config,
  lib,
  pkgs,
  ...
}: let
  isDesktop = config.myConfig.isDesktop;
in {
  imports = [./pipewire.nix];

  services.openssh = lib.mkIf isDesktop {
    enable = true;
    settings = {
      PermitRootLogin = "no";
      PasswordAuthentication = false;
    };
  };
  virtualisation.waydroid.enable = isDesktop;
  virtualisation.libvirtd = lib.mkIf isDesktop {
    enable = true;
    qemu = {
      package = pkgs.qemu_kvm;
      vhostUserPackages = [pkgs.virtiofsd];
    };
  };
  virtualisation.podman = lib.mkIf isDesktop {
    enable = true;
    dockerCompat = true;
    dockerSocket.enable = true;
  };

  services.wivrn = lib.mkIf isDesktop {
    enable = true;
    openFirewall = true;
    autoStart = true;
  };

  services.gnome.gnome-keyring.enable = isDesktop;
  services.gvfs.enable = isDesktop;
  services.gnome.tinysparql.enable = isDesktop;
  services.gnome.localsearch.enable = isDesktop;
  services.udisks2.enable = isDesktop;
  services.devmon.enable = isDesktop;
  services.mullvad-vpn.enable = isDesktop;
}
