{
  config,
  lib,
  ...
}: let
  inherit (config) services;
in {
  config = lib.mkIf config.myConfig.backups.enable {
    myConfig.backups.state = {
      grafana = lib.mkIf services.grafana.enable ["/var/lib/grafana"];
      knot = lib.mkIf services.tangled.knot-rs.enable ["/var/lib/knot"];
      pds = lib.mkIf services.tranquil-pds.enable ["/var/lib/tranquil-pds"];
      piper = lib.mkIf services.tealfm-piper.enable ["/var/lib/tealfm-piper"];
      netbird = ["/var/lib/netbird-server"];
      tss = lib.mkIf services.tss.enable ["/var/lib/private/tss"];
      nixarr = lib.mkIf config.myConfig.rr.enable [config.nixarr.stateDir];
    };
  };
}
