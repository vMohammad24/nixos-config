final: prev: {
  mcp-for-blender = final.callPackage ./mcp-for-blender {};
  linux-trackpad-driver = final.callPackage ./linux-trackpad-driver.nix {};
  linux-cachyos-eac = final.callPackage ./linux-cachyos-eac.nix {};
  cachyos-eac-signing-key = final.callPackage ./cachyos-eac-signing-key.nix {};
  systemd-boot-cachyos-signed = final.callPackage ./systemd-boot-cachyos-signed.nix {};
  epic-games-launcher = final.callPackage ./epic-games-launcher.nix {};
  netbird = prev.netbird.overrideAttrs (old: {
    version = "0.83.0";
    src = prev.fetchFromGitHub {
      owner = "netbirdio";
      repo = "netbird";
      tag = "v0.83.0";
      hash = "sha256-IvJOA+JGfWi2RK4zf4k8gw+pinYzFnfafNHfZmybdzU=";
    };
    vendorHash = "sha256-iIbATQiIfazszBSi4jl5Ys/27uYwfweEMo+4BLSnRms=";
  });
}
