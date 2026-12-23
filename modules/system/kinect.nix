{
  config,
  lib,
  pkgs,
  ...
}: {
  config = lib.mkIf config.myConfig.isDesktop {
    boot.kernelParams = ["usbcore.usbfs_memory_mb=64"];

    boot.kernelModules = ["v4l2loopback"];

    boot.extraModulePackages = [config.boot.kernelPackages.v4l2loopback];

    boot.extraModprobeConfig = ''
      options v4l2loopback devices=4 video_nr=10,11,12,13 card_label="Kinect RGB,Kinect Depth,Kinect Cloud,Kinect IR" exclusive_caps=1,1,1,1
    '';

    environment.systemPackages = [
      pkgs.libfreenect2
      pkgs.kinect2v4l2
    ];

    services.udev.extraRules = ''
      SUBSYSTEM=="usb", ATTR{idVendor}=="045e", ATTR{idProduct}=="02c4", MODE="0666", TEST=="power/control", ATTR{power/control}="on", TAG+="systemd", ENV{SYSTEMD_WANTS}+="kinect2v4l2.service"
      SUBSYSTEM=="usb", ATTR{idVendor}=="045e", ATTR{idProduct}=="02d8", MODE="0666", TEST=="power/control", ATTR{power/control}="on", TAG+="systemd", ENV{SYSTEMD_WANTS}+="kinect2v4l2.service"
      SUBSYSTEM=="usb", ATTR{idVendor}=="045e", ATTR{idProduct}=="02d9", MODE="0666", TEST=="power/control", ATTR{power/control}="on", TAG+="systemd", ENV{SYSTEMD_WANTS}+="kinect2v4l2.service"
      SUBSYSTEM=="video4linux", ATTR{name}=="Kinect*", GROUP="video", MODE="0660"
    '';

    systemd.services.kinect2v4l2 = {
      description = "Kinect v2 V4L2 streamer";
      wantedBy = ["multi-user.target"];
      after = ["systemd-modules-load.service"];
      serviceConfig = {
        ExecCondition = pkgs.writeShellScript "kinect2v4l2-condition" ''
          for d in /sys/bus/usb/devices/*; do
            if [ "$(cat "$d/idVendor" 2>/dev/null)" = "045e" ]; then
              case "$(cat "$d/idProduct" 2>/dev/null)" in
                02c4 | 02d8 | 02d9) exit 0 ;;
              esac
            fi
          done
          exit 1
        '';
        ExecStart = "${pkgs.kinect2v4l2}/bin/kinect2v4l2_multi /dev/video10 /dev/video11 /dev/video12 /dev/video13";
        User = "vmohammad";
        Restart = "on-failure";
        RestartSec = 5;
      };
    };
  };
}
