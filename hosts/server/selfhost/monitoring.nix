{
  config,
  inputs,
  lib,
  pkgs,
  ...
}: let
  inherit (import ./constants.nix) internalDomain desktopIp;

  grafanaPort = 3001;
  promPort = 9090;
  alertmanagerPort = 9093;
  lokiPort = 3100;
  tidalSubsonicMetricsPort = 9464;
  unboundMetricsPort = 9167;
  speedtestExporterPort = 9516;

  speedtestExporter = pkgs.buildGoModule {
    pname = "speedtest-exporter";
    version = "1.6.3";
    src = inputs.speedtest-exporter;
    vendorHash = null;
    subPackages = ["cmd"];
    postInstall = ''
      mv $out/bin/cmd $out/bin/speedtest-exporter
    '';
  };

  speedtestExporterConfig = (pkgs.formats.yaml {}).generate "speedtest-exporter.yaml" {
    logLevel = "info";
    port = speedtestExporterPort;
    instance = "server";
    cache = "15m";
    persistCache = false;
  };

  scrape = job: port: {
    job_name = job;
    static_configs = [{targets = ["127.0.0.1:${toString port}"];}];
  };
in {
  config = lib.mkIf config.myConfig.monitoring.enable {
    services.prometheus.exporters.node.extraFlags = ["--collector.systemd.enable-restarts-metrics"];
    services.prometheus.exporters.systemd = {
      enable = true;
      listenAddress = "127.0.0.1";
    };
    services.prometheus.exporters.wireguard = {
      enable = true;
      listenAddress = lib.mkForce (
        if config.myConfig.rr.enable
        then "0.0.0.0"
        else "127.0.0.1"
      );
    };
    services.prometheus.exporters.smartctl = {
      enable = true;
      listenAddress = "127.0.0.1";
    };
    services.prometheus.exporters.unbound = {
      enable = true;
      listenAddress = "127.0.0.1";
      port = unboundMetricsPort;
      unbound = {
        host = "unix:///run/unbound/unbound.ctl";
        ca = null;
        certificate = null;
        key = null;
      };
    };

    services.unbound = {
      localControlSocketPath = "/run/unbound/unbound.ctl";
      settings.server.extended-statistics = true;
    };

    services.smartd = {
      enable = true;
      autodetect = true;
    };

    systemd.services.speedtest-exporter = {
      description = "internet speed test exporter";
      wantedBy = ["multi-user.target"];
      wants = ["network-online.target"];
      after = ["network-online.target"];
      serviceConfig = {
        DynamicUser = true;
        ExecStart = "${speedtestExporter}/bin/speedtest-exporter -config ${speedtestExporterConfig}";
        Restart = "on-failure";
        RestartSec = "5s";
        NoNewPrivileges = true;
        PrivateTmp = true;
        ProtectHome = true;
        ProtectSystem = "strict";
      };
    };

    services.loki = {
      enable = true;
      configuration = {
        auth_enabled = false;
        server = {
          http_listen_address = "127.0.0.1";
          http_listen_port = lokiPort;
          grpc_listen_address = "127.0.0.1";
        };
        common = {
          instance_addr = "127.0.0.1";
          path_prefix = "/var/lib/loki";
          replication_factor = 1;
          ring.kvstore.store = "inmemory";
          storage.filesystem = {
            chunks_directory = "/var/lib/loki/chunks";
            rules_directory = "/var/lib/loki/rules";
          };
        };
        schema_config.configs = [
          {
            from = "2024-01-01";
            store = "tsdb";
            object_store = "filesystem";
            schema = "v13";
            index = {
              prefix = "index_";
              period = "24h";
            };
          }
        ];
        compactor = {
          working_directory = "/var/lib/loki/compactor";
          retention_enabled = true;
          delete_request_store = "filesystem";
        };
        limits_config.retention_period = "720h";
        analytics.reporting_enabled = false;
        ruler = {
          storage = {
            type = "local";
            local.directory = ./loki-rules;
          };
          rule_path = "/var/lib/loki/ruler-tmp";
          alertmanager_url = "http://127.0.0.1:${toString alertmanagerPort}";
          enable_api = true;
          ring.kvstore.store = "inmemory";
        };
      };
    };

    services.alloy = {
      enable = true;
      configPath = ./loki.alloy;
      extraFlags = [
        "--server.http.listen-addr=127.0.0.1:12345"
        "--disable-reporting"
      ];
    };
    systemd.services.alloy = {
      requires = ["loki.service"];
      after = ["loki.service"];
    };

    services.prometheus = {
      enable = true;
      listenAddress = "127.0.0.1";
      port = promPort;
      retentionTime = "30d";
      ruleFiles = [./alerts.yml];
      alertmanagers = [
        {
          static_configs = [{targets = ["127.0.0.1:${toString alertmanagerPort}"];}];
        }
      ];

      scrapeConfigs =
        [
          (scrape "node" 9100)
          {
            job_name = "cloudflared";
            scrape_interval = "15s";
            static_configs = lib.mapAttrsToList (id: port: {
              targets = ["127.0.0.1:${toString port}"];
              labels.unit = "cloudflared-tunnel-${id}.service";
            }) (import ../tunnels.nix);
          }
          {
            job_name = "main-desktop";
            scrape_interval = "15s";
            static_configs = [{targets = ["${desktopIp}:9100"];}];
          }
          (scrape "systemd" 9558)
          (scrape "wireguard" 9586)
          (scrape "smartctl" 9633)
          (scrape "unbound" unboundMetricsPort)
          (scrape "prometheus" promPort)
          (scrape "alertmanager" alertmanagerPort)
          (scrape "loki" lokiPort)
          ((scrape "speedtest-exporter" speedtestExporterPort)
            // {
              scrape_interval = "1m";
              scrape_timeout = "1m";
            })
        ]
        ++ lib.optionals config.myConfig.rr.enable [
          (scrape "sonarr" 9707)
          (scrape "radarr" 9708)
          (scrape "prowlarr" 9711)
          (scrape "qbittorrent" 9713)
        ]
        ++ lib.optionals config.services.tss.enable [
          (scrape "tidal-subsonic" tidalSubsonicMetricsPort)
        ]
        ++ lib.optionals config.myConfig.honcho.enable [
          (scrape "honcho" 8000)
        ];
    };

    services.prometheus.alertmanager = {
      enable = true;
      listenAddress = "127.0.0.1";
      port = alertmanagerPort;
      environmentFile = config.age.secrets.alertmanager-discord-env.path;
      checkConfig = false;
      configuration = {
        route = {
          receiver = "discord";
          group_by = ["alertname" "unit" "name"];
          routes = [
            {
              receiver = "discord";
              matchers = ["alertname=~\"Deployment.*|DatabaseMigrationIncompatible|ServiceRestartLoop|CloudflareTunnelDisconnected\""];
              group_wait = "5s";
              group_interval = "1m";
            }
          ];
          group_wait = "30s";
          group_interval = "5m";
          repeat_interval = "4h";
        };
        receivers = [
          {
            name = "discord";
            discord_configs = [
              {
                webhook_url = "$DISCORD_WEBHOOK_URL";
                send_resolved = true;
                title = "{{ .Status | toUpper }}: {{ .CommonLabels.alertname }}";
                message = "{{ range .Alerts }}**{{ .Annotations.summary }}**\n{{ .Annotations.description }}\n{{ if .Labels.generation }}Generation `{{ .Labels.generation }}` · {{ end }}Started {{ .StartsAt.UTC.Format \"15:04:05 UTC\" }}\n{{ end }}";
              }
            ];
          }
        ];
      };
    };

    services.grafana = {
      enable = true;
      settings = {
        server = {
          http_addr = "127.0.0.1";
          http_port = grafanaPort;
          domain = "grafana.${internalDomain}";
          root_url = "https://grafana.${internalDomain}/";
        };
        security.secret_key = "$__file{/run/agenix/grafana-secret-key}";
      };
      provision = {
        enable = true;
        datasources.settings.datasources = [
          {
            name = "Prometheus";
            type = "prometheus";
            url = "http://127.0.0.1:${toString promPort}";
            isDefault = true;
            jsonData.timeInterval = "1m";
          }
          {
            name = "Loki";
            uid = "loki";
            type = "loki";
            url = "http://127.0.0.1:${toString lokiPort}";
            access = "proxy";
            jsonData.maxLines = 1000;
          }
        ];
        dashboards.settings.providers = [
          {
            name = "nixarr";
            options.path = ./dashboards;
          }
        ];
      };
    };
  };
}
