{
  config,
  lib,
  ...
}: let
  isDesktop = config.myConfig.isDesktop;
in {
  services.pipewire = lib.mkIf isDesktop {
    enable = true;
    pulse.enable = true;
    alsa.enable = true;
    alsa.support32Bit = true;

    extraConfig.pipewire = {
      "99-schiit-rates" = {
        "context.properties" = {
          "default.clock.rate" = 48000;
          "default.clock.allowed-rates" = [
            44100
            48000
            88200
            96000
            176400
            192000
          ];
          "default.clock.min-quantum" = 512;
          "default.clock.max-quantum" = 2048;
          "resample.quality" = 10;
        };
      };
    };

    wireplumber.extraConfig."51-schiit-driver" = {
      "monitor.alsa.rules" = [
        {
          matches = [{"node.name" = "~alsa_output.usb-Schiit.*";}];
          actions.update-props = {
            "priority.driver" = 3000;
            "node.pause-on-idle" = true;
          };
        }
        {
          matches = [{"node.name" = "~alsa_input.usb-HP__Inc_HyperX.*";}];
          actions.update-props."node.pause-on-idle" = true;
        }
      ];
    };
  };

  security.rtkit.enable = isDesktop;
}
