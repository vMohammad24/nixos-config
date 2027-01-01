final: prev: {
  cargo-fframes = final.callPackage ./cargo-fframes.nix {};
  fframes = final.callPackage ./fframes.nix {};
  google-colab-cli = final.callPackage ./google-colab-cli {};
  mcp-for-blender = final.callPackage ./mcp-for-blender {};
  blender-asset-tools = final.callPackage ./blender/asset-tools.nix {};
  linux-trackpad-driver = final.callPackage ./linux-trackpad-driver.nix {};
  libfreenect2 = final.callPackage ./libfreenect2.nix {};
  kinect2v4l2 = final.callPackage ./kinect2v4l2.nix {};
  linux-cachyos-eac = final.callPackage ./linux-cachyos-eac.nix {};
  cachyos-eac-signing-key = final.callPackage ./cachyos-eac-signing-key.nix {};
  systemd-boot-cachyos-signed = final.callPackage ./systemd-boot-cachyos-signed.nix {};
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
