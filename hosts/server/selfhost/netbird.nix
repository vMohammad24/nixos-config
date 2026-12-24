{config, ...}: let
  inherit (import ./constants.nix) interface;
  client = config.services.netbird.clients.server;
  managementHost = "netbird.creations.works:443";
  managementUrl = "https://${managementHost}";
in {
  services.netbird.useRoutingFeatures = "server";

  services.netbird.clients.server = {
    port = 51820;
    interface = "netbird0";
    environment.NB_MANAGEMENT_URL = managementUrl;
    config.ManagementURL = {
      Scheme = "https";
      Host = managementHost;
      Path = "/";
    };
    config.DisableDNS = true;
    config.ServerSSHAllowed = false;
    login = {
      enable = true;
      setupKeyFile = "/run/agenix/netbird-setup-key";
    };
  };

  users.users.vmohammad.extraGroups = [client.user.group];

  networking.firewall.interfaces.netbird0.allowedTCPPorts = [
    2583
    2584
    2222
  ];

  networking.nftables.tables.netbird-exit = {
    family = "inet";
    content = ''
      chain postrouting {
        type filter hook postrouting priority filter; policy accept;
        iifname "netbird0" ct direction reply return
        iifname "netbird0" jump internet
      }

      chain internet {
        oifname != "${interface}" drop
        ip daddr { 0.0.0.0/8, 10.0.0.0/8, 100.64.0.0/10, 127.0.0.0/8, 169.254.0.0/16, 172.16.0.0/12, 192.0.0.0/24, 192.168.0.0/16, 198.18.0.0/15, 224.0.0.0/3 } drop
        rt ip nexthop ${config.networking.defaultGateway.address} return
        ip6 daddr 2000::/3 rt ip6 nexthop fe80::/10 return
        counter drop
      }
    '';
  };
  networking.firewall.extraForwardRules = ''
    iifname "netbird0" oifname "${interface}" ct direction original accept
  '';

  systemd.services.netbird-server-login.serviceConfig.TimeoutStartSec = "90s";
}
