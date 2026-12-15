{
  config,
  lib,
  inputs,
  pkgs,
  ...
}: let
  c = config.lib.stylix.colors;
in {
  imports = [
    ./monitors.nix
    ./env.nix
    ./startup.nix
    ./binds.nix
    ./animations.nix
    ./rules.nix
  ];

  wayland.windowManager.hyprland = {
    enable = true;
    systemd.enable = false; # for uwsm
    package = inputs.hyprland.packages.${pkgs.stdenv.hostPlatform.system}.hyprland;
    configType = "lua";
    settings = {
      config = {
        general = {
          gaps_in = 4;
          gaps_out = 8;
          border_size = 2;
          "col.active_border" = lib.mkForce "rgba(${c.base0A}ff)";
          "col.inactive_border" = lib.mkForce "rgba(${c.base02}ff)";
          layout = "dwindle";
          allow_tearing = true;
        };

        decoration = {
          rounding = 6;
          blur = {
            enabled = true;
            size = 8;
            passes = 2;
          };
          shadow = {
            enabled = true;
            range = 10;
            render_power = 3;
            color = lib.mkForce "rgba(00000055)";
          };
        };

        input = {
          sensitivity = -0.5;
          accel_profile = "flat";

          touchpad = {
            natural_scroll = true;
            clickfinger_behavior = true;
          };
        };

        gestures = {
          workspace_swipe_invert = false;
          workspace_swipe_forever = true;
        };

        misc = {
          focus_on_activate = true;
        };

        render = {
          direct_scanout = 2;
          cm_auto_hdr = 2;
        };
      };

      device = [
        {
          name = "apple-inc.-magic-trackpad";
          sensitivity = 1;
        }
        {
          name = "linux-trackpad-driver";
          sensitivity = 1;
        }
      ];
    };
  };
}
