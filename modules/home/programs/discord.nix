# home.nix
{
  inputs,
  lib,
  osConfig,
  ...
}: let
  h = import ../windowManager/hyprland/helpers.nix {inherit lib;};
in {
  imports = [inputs.nixcord.homeModules.nixcord];

  # discord takes ctrl+` but never uses it, this repalces it.
  wayland.windowManager.hyprland.settings.bind = lib.mkIf osConfig.myConfig.desktops.hyprland.enable [
    (h.bindFlags "\"CTRL + grave\"" "function() end" {non_consuming = true;})
  ];

  programs.nixcord = {
    enable = true;
    discord.phoenix = {
      enable = true;
      clientMod = "sunbird";
    };
    config.plugins.sunbird = {
      message-logger.enable = true;
      clear-urls.enable = true;
      fakenitro = {
        enable = true;
        renderFakeEmojis = false;
        renderFakeGifs = false;
        renderFakeStickers = false;
        renderOwnMessages = false;
        useHyperLinks = false;
      };
      platform-indicators.enable = true;
      relationship-notifier.enable = true;
      view-raw.enable = true;
      no-ads.enable = true;
      no-telemetry.enable = true;
    };
  };
}
