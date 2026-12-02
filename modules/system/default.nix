{...}: {
  nixpkgs.overlays = [(import ../../packages)];

  imports = [
    ./isDesktop.nix
    ./ai.nix
    ./core.nix
    ./fortnite-eac.nix
    ./hardware.nix
    ./moonshine.nix
    ./rffmpeg.nix
    ./services.nix
    ./users.nix
  ];
}
