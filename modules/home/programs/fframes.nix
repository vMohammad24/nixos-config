{pkgs, ...}: {
  home.packages = with pkgs; [
    cargo-fframes
    fframes
    cargo-watch
    just
    pnpm
    wasm-bindgen-cli
    wasm-pack
    vulkan-tools
    libva-utils
  ];
}
