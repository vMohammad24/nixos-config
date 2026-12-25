let
  internalDomain = "lan.vmohammad.dev";

  lan = {
    home.port = 8081;
    media = {
      port = 8096;
      check = "/health";
      site = {
        title = "Jellyfin";
        url = "https://media.creations.works/";
        icon = "si:jellyfin";
      };
    };
    sonarr = {
      port = 8989;
      check = "/ping";
    };
    radarr = {
      port = 7878;
      check = "/ping";
    };
    prowlarr = {
      port = 9696;
      check = "/ping";
    };
    bazarr.port = 6767;
    seerr = {
      port = 5055;
      check = "/api/v1/status";
      site = {
        title = "Seer";
        url = "https://jellyseerr.creations.works/";
        icon = "sh:jellyseerr";
      };
    };
    qui.port = 5252;
    grafana = {
      port = 3001;
      check = "/api/health";
    };
    prometheus = {
      port = 9090;
      check = "/-/ready";
    };
    search = {
      port = 8888;
      check = "/healthz";
    };
    ntfy = {
      port = 2586;
      check = "/v1/health";
    };
    honcho = {
      port = 8000;
      check = "/health";
    };
  };
  services =
    lan
    // {
      vaultwarden = {
        port = 8222;
        check = "/alive";
        site = {
          title = "Vaultwarden";
          url = "https://vw.vmohammad.dev";
          icon = "si:bitwarden";
        };
      };
      tss = {
        port = 3000;
        site = {
          title = "TidalSubSonic";
          url = "https://tidal.vmohammad.dev";
          icon = "si:tidal";
        };
      };
      piper.port = 8080;
      pds = {
        port = 2583;
        check = "/xrpc/_health";
      };
      knot.port = 2584;
    };
  servicePorts = builtins.mapAttrs (_: service: service.port) services;
in {
  desktopIp = "192.168.1.30";
  serverIp = "192.168.1.31";
  virtualIp = "192.168.1.200";
  interface = "eno2";

  inherit internalDomain servicePorts;

  sites = map (name: services.${name}.site) (
    builtins.filter (name: services.${name} ? site) (builtins.attrNames services)
  );

  healthUrls = builtins.mapAttrs (_: service: "http://127.0.0.1:${toString service.port}${service.check or "/"}") services;

  myServices = builtins.listToAttrs (
    map (name: {
      name = "${name}.${internalDomain}";
      value = servicePorts.${name};
    }) (builtins.attrNames lan)
  );

  proxiedDevices = []; #["192.168.1.53"];

  proxiedDomains = [
    "tiktok.com"
    "tiktokv.com"
    "tiktokcdn.com"
    "tiktokcdn-eu.com"
    "tiktokw.eu"
    "byteoversea.com"
    "ibyteimg.com"
    "ibytedtos.com"
    "musical.ly"
    "mullvad.net"
  ];
}
