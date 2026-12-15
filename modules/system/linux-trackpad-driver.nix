{pkgs, ...}: let
  pkg = pkgs.linux-trackpad-driver;
in {
  services.udev.packages = [pkg];
  systemd.packages = [pkg];

  environment.etc."linux-trackpad-driver/config.toml".text = ''
    schema_version = 1
    log_level = "info"
    enhanced_clicks = true

    [device]
    polling_rate = 110

    [pointer]
    speed = 100

    [click]
    sensitivity = 30
    margin = 5
    click_1 = "left"
    click_2 = "right"
    click_3 = "middle"
    click_4 = { action = "super+space", stagger_ms = 0 }
    click_5 = "super+l"

    [haptics]
    haptic = 2
    quiet_click = true
    force_haptic = 4
    force_quiet_click = false

    [force]
    force_offset = 130
    force_1 = "middle"
    force_2 = { action = "super+f", stagger_ms = 50 }
    force_3 = "none"
    force_4 = "none"
    force_5 = "none"
    transition_mode = "cut"
    combo_stagger_ms = 50

    [slide]
    slide_1 = "none"
    slide_2 = "none"
    slide_3 = "none"
    slide_4 = "none"
    slide_5 = { action = "super+left", stagger_ms = 50 }

    [spoof]
    actions_follow_spoof = false
  '';

  systemd.services.linux-trackpad-driver = {
    wantedBy = ["multi-user.target"];
    serviceConfig.ExecStart = [
      ""
      "${pkg}/bin/ltd run"
    ];
  };
  systemd.services."linux-trackpad-driver-reconnect@" = {
    serviceConfig.ExecStart = [
      ""
      "${pkg}/bin/ltd reconnect /dev/%I"
    ];
  };
}
