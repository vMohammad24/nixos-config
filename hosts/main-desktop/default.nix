{
  config,
  pkgs,
  lib,
  ...
}: {
  imports = [
    ./hardware-configuration.nix
    ./disko.nix
    ./secrets.nix
    ../../modules/system/desktop.nix
    ../../modules/system/linux-trackpad-driver.nix
    ../../modules/system/kinect.nix
  ];

  networking.hostName = "main-desktop";

  boot.bcachefs.modulePackage = let
    inherit (config.boot.bcachefs) package;
    module = config.boot.kernelPackages.callPackage package.kernelModule {
      inherit (pkgs) rustPlatform cargo;
    };
  in
    lib.mkIf (package.version == "1.40.2") (module.overrideAttrs (old: {
      nativeBuildInputs = old.nativeBuildInputs ++ [pkgs.rustc pkgs.rust-bindgen];
    }));

  myConfig.ai.enable = true;
  myConfig.monitoring.enable = true;
  myConfig.desktops.hyprland.enable = true;
  myConfig.desktops.mango.enable = false;
  myConfig.desktops.niri.enable = false;
  services.moonshine.settings.compositor.gpu = "/dev/dri/by-path/pci-0000:03:00.0-render";
  myConfig.rffmpeg = {
    enable = true;
    role = "worker";
    interface = "enp5s0";
    vaapiVendorId = "0x1002";
  };
}
