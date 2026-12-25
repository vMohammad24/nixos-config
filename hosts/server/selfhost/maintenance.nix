{
  config,
  lib,
  pkgs,
  ...
}: let
  inherit (import ./constants.nix) healthUrls servicePorts;
  disabled =
    lib.optionals (!config.myConfig.rr.enable) ["media" "sonarr" "radarr" "bazarr" "prowlarr" "seerr" "qui"]
    ++ lib.optionals (!config.myConfig.monitoring.enable) ["grafana" "prometheus"]
    ++ lib.optional (!config.myConfig.honcho.enable) "honcho";
  endpoints = removeAttrs healthUrls disabled;
  report = pkgs.writeShellApplication {
    name = "server-report";
    runtimeInputs = [pkgs.curl pkgs.coreutils pkgs.systemd];
    text = ''
      declare -A checks=(
        ${lib.concatStringsSep "\n" (lib.mapAttrsToList (name: url: "[${name}]=${lib.escapeShellArg url}") endpoints)}
      )
      topic=http://127.0.0.1:${toString servicePorts.ntfy}/server-maintenance
      ${builtins.readFile ./server-report.sh}
    '';
  };
in {
  environment.systemPackages = [report];

  systemd.services.server-report = {
    description = "Send the weekly maintenance report to ntfy";
    after = ["ntfy-sh.service" "network-online.target"];
    wants = ["ntfy-sh.service" "network-online.target"];
    serviceConfig =
      import ./sandbox.nix
      // {
        Type = "oneshot";
        DynamicUser = true;
        IPAddressDeny = "any";
        IPAddressAllow = "localhost";
        ExecStart = "${lib.getExe report} --publish";
        TimeoutStartSec = "1min";
      };
  };
  systemd.timers.server-report = {
    wantedBy = ["timers.target"];
    timerConfig = {
      OnCalendar = "Mon *-*-* 09:00:00";
      Persistent = true;
      RandomizedDelaySec = "10min";
    };
  };
}
