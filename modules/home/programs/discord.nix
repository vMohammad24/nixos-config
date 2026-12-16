# home.nix
{inputs, ...}: {
  imports = [inputs.nixcord.homeModules.nixcord];
  programs.nixcord = {
    enable = true;

    discord.enable = false;
    discord.phoenix = {
      enable = true;
      sunbird = {
        enable = true;
        config.plugins = {
          message-logger.enable = true;
          clear-urls.enable = true;
          fakenitro.enable = true;
          platform-indicators.enable = true;
          relationship-notifier.enable = true;
          view-raw.enable = true;
          no-ads.enable = true;
          no-telemetry.enable = true;
        };
      };
    };
  };
}
