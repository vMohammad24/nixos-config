{
  inputs,
  lib,
  osConfig,
  ...
}: {
  imports =
    [
      inputs.nix-index-database.homeModules.default
      inputs.framr.homeManagerModules.default
      ../../modules/home/core.nix
      ../../modules/home/shell
    ]
    ++ lib.optionals osConfig.myConfig.isDesktop [
      inputs.vicinae.homeManagerModules.default
      ../../modules/home/theme
      ../../modules/home/programs/dev.nix
      ../../modules/home/programs/fframes.nix
      ../../modules/home/programs/jellyfin.nix
      ../../modules/home/services/mako.nix
      ../../modules/home/services/vicinae.nix
      ../../modules/home/services/hyprpaper.nix
      ../../modules/home/services/hypridle.nix
      ../../modules/home/services/hyprlock.nix
      ../../modules/home/services/voice-chain.nix
      ../../modules/home/terminal/kitty.nix
      ../../modules/home/programs/bars/waybar.nix
      ../../modules/home/programs/albedo.nix
      ../../modules/home/programs/discord.nix
    ];

  programs.nix-index.enable = true;
  programs.nix-index-database.comma.enable = true;
}
