{
  description = "NixOS configurations for main-desktop and server";

  inputs = {
    nixpkgs.url = "nixpkgs/nixos-unstable";
    blender = {
      url = "file+https://download.blender.org/release/Blender5.3/blender-5.3.1.sha256";
      flake = false;
    };
    flake-parts.url = "github:hercules-ci/flake-parts";
    systems.url = "github:nix-systems/default";
    flake-utils = {
      url = "github:numtide/flake-utils";
      inputs.systems.follows = "systems";
    };
    home-manager = {
      url = "github:nix-community/home-manager";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    albedo = {
      url = "git+https://tangled.org/okami.mom/albedo";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.home-manager.follows = "home-manager";
    };
    stylix = {
      url = "github:nix-community/stylix";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.flake-parts.follows = "flake-parts";
      inputs.systems.follows = "systems";
    };
    nix-index-database = {
      url = "github:nix-community/nix-index-database";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    wl-mouse = {
      url = "git+https://heliopolis.live/vmohammad/wl-mouse.git?ref=feat/updates";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    mangowm = {
      url = "github:mangowm/mango";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.flake-parts.follows = "flake-parts";
    };
    moonshine = {
      url = "github:hgaiser/moonshine";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    tss = {
      url = "github:vMohammad24/TidalSubSonic";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.flake-utils.follows = "flake-utils";
    };
    agenix = {
      url = "github:ryantm/agenix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    waybar = {
      url = "github:Alexays/Waybar";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    nix-cachyos-kernel.url = "github:xddxdd/nix-cachyos-kernel";
    nix-amd-ai.url = "github:noamsto/nix-amd-ai";
    hagezi-pro = {
      url = "file+https://raw.githubusercontent.com/hagezi/dns-blocklists/57f5edb70f49746f065497b90abd49f6275350a2/adblock/pro.txt";
      flake = false;
    };
    hagezi-tif = {
      url = "file+https://raw.githubusercontent.com/hagezi/dns-blocklists/57f5edb70f49746f065497b90abd49f6275350a2/adblock/tif.txt";
      flake = false;
    };
    hagezi-whitelist-referral = {
      url = "file+https://raw.githubusercontent.com/hagezi/dns-blocklists/57f5edb70f49746f065497b90abd49f6275350a2/adblock/whitelist-referral.txt";
      flake = false;
    };
    windows-spy-blocker-hosts = {
      url = "file+https://raw.githubusercontent.com/crazy-max/WindowsSpyBlocker/87266541e57a5f4332d8fd939f2a03675566e17c/data/hosts/spy.txt";
      flake = false;
    };
    speedtest-exporter = {
      url = "github:heathcliff26/speedtest-exporter/v1.6.3";
      flake = false;
    };
    framr = {
      url = "github:vMohammad24/framr";
      inputs.flake-utils.follows = "flake-utils";
    };
    vicinae = {
      url = "github:vicinaehq/vicinae";
      inputs.systems.follows = "systems";
    };

    vicinae-extensions = {
      url = "github:vicinaehq/extensions";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.vicinae.follows = "vicinae";
    };

    nixarr = {
      url = "github:nix-media-server/nixarr";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    rffmpeg = {
      url = "github:joshuaboniface/rffmpeg";
      flake = false;
    };
    hyprland = {
      url = "github:hyprwm/Hyprland";
      inputs.pre-commit-hooks.follows = "";
    };
    niri = {
      url = "git+https://codeberg.org/BANanaD3V/niri-nix.git";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    disko = {
      url = "github:nix-community/disko";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    tangled = {
      url = "git+https://tangled.org/@tangled.org/core";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    piper = {
      url = "github:teal-fm/piper";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    nixcord = {
      url = "github:4evy/nixcord";
      inputs = {
        nixpkgs.follows = "nixpkgs";
        nixpkgs-packages.follows = "nixpkgs";
        nixpkgs-ci.follows = "nixpkgs";
        home-manager.follows = "home-manager";
      };
    };
    codex-desktop-linux = {
      url = "github:ilysenko/codex-desktop-linux";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.flake-utils.follows = "flake-utils";
    };
  };

  outputs = {
    self,
    nixpkgs,
    home-manager,
    ...
  } @ inputs: {
    devShells.x86_64-linux = let
      pkgs = nixpkgs.legacyPackages.x86_64-linux;
    in {
      default = pkgs.mkShellNoCC {
        packages = with pkgs; [alejandra nixd shellcheck jq nvd prometheus.cli];
      };
      rust = pkgs.mkShell {
        packages = with pkgs; [cargo rustc rustfmt clippy rust-analyzer pkg-config openssl sqlite];
        RUST_SRC_PATH = "${pkgs.rustPlatform.rustLibSrc}";
      };
    };

    apps.x86_64-linux = let
      pkgs = nixpkgs.legacyPackages.x86_64-linux;
      maintenance = import ./packages/maintenance {inherit pkgs;};
      app = package: description: {
        type = "app";
        program = pkgs.lib.getExe package;
        meta = {inherit description;};
      };
    in {
      update = app maintenance.update "Apply updates after both hosts pass validation";
      deploy = app maintenance.deploy "Switch server with timed rollback";
    };

    checks.x86_64-linux.sqlite-backups = let
      pkgs = nixpkgs.legacyPackages.x86_64-linux;
    in
      pkgs.runCommand "sqlite-backups-check" {} ''
        ${pkgs.python3}/bin/python3 ${./hosts/server/test-backup-sqlite.py} ${./hosts/server/backup-sqlite.py}
        touch $out
      '';

    checks.x86_64-linux.server-deployment = let
      pkgs = nixpkgs.legacyPackages.x86_64-linux;
    in
      pkgs.runCommand "server-deployment-check" {} ''
        ${pkgs.python3}/bin/python3 -B ${./hosts/server/test-deployment.py} ${./hosts/server/deployment-state.py} ${./hosts/server/backup-sqlite.py}
        ${pkgs.bash}/bin/bash ${./hosts/server/test-deploy.sh} ${./packages/maintenance/deploy.sh}
        touch $out
      '';

    checks.x86_64-linux.monitoring-configs = let
      pkgs = nixpkgs.legacyPackages.x86_64-linux;
      alertmanagerConfig = pkgs.writeText "alertmanager-unchecked.json" (
        builtins.toJSON self.nixosConfigurations.server.config.services.prometheus.alertmanager.configuration
      );
    in
      pkgs.runCommand "monitoring-configs-check" {
        nativeBuildInputs = [
          pkgs.grafana-alloy
          pkgs.grafana-loki
          pkgs.envsubst
          pkgs.jq
          pkgs.prometheus-alertmanager
          pkgs.prometheus.cli
        ];
      } ''
        cp ${./hosts/server/selfhost/alerts.yml} alerts.yml
        cp ${./hosts/server/selfhost/test-alerts.yml} test-alerts.yml
        promtool check rules alerts.yml
        promtool test rules test-alerts.yml
        lokitool rules lint --dry-run ${./hosts/server/selfhost/loki-rules/fake/server.yml}
        alloy fmt --test ${./hosts/server/selfhost/loki.alloy}
        alloy validate ${./hosts/server/selfhost/loki.alloy}
        export DISCORD_WEBHOOK_URL=https://discord.com/api/webhooks/0/placeholder
        envsubst -i ${alertmanagerConfig} -o alertmanager.yml
        amtool check-config alertmanager.yml
        jq empty ${./hosts/server/selfhost/dashboards}/*.json

        grep -F 'transport="kernel"' ${./hosts/server/selfhost/loki-rules/fake/server.yml}
        grep -F '| __error__=""' ${./hosts/server/selfhost/loki-rules/fake/server.yml}
        touch $out
      '';

    formatter.x86_64-linux = let
      pkgs = nixpkgs.legacyPackages.x86_64-linux;
    in
      pkgs.writeShellScriptBin "alejandra" ''
        exec ${pkgs.alejandra}/bin/alejandra "''${@:-.}"
      '';

    overlays.default = import ./packages;

    nixosConfigurations.main-desktop = nixpkgs.lib.nixosSystem {
      specialArgs = {inherit inputs;};
      modules = [
        ./hosts/main-desktop/default.nix
        inputs.disko.nixosModules.disko
        ./modules/system
        home-manager.nixosModules.home-manager
        {
          home-manager = {
            useGlobalPkgs = true;
            useUserPackages = true;
            extraSpecialArgs = {inherit inputs;};
            users.vmohammad = ./users/vmohammad/default.nix;
            backupFileExtension = "backup";
          };
        }
        inputs.agenix.nixosModules.default
        inputs.vicinae.nixosModules.default
        ./modules/stylix.nix
        {
          nixpkgs.config.allowUnfree = true;
          nixpkgs.overlays = [
            inputs.waybar.overlays.default
            (final: prev: {
              blender = final.callPackage ./packages/blender {checksums = inputs.blender;};
            })
          ];
        }
        ./modules/desktops/hyprland.nix
        ./modules/desktops/mango.nix
        inputs.niri.nixosModules.niri-nix
        ./modules/desktops/niri.nix
      ];
    };
    nixosConfigurations.main-desktop-eac = nixpkgs.lib.nixosSystem {
      specialArgs = {inherit inputs;};
      modules = [
        ./hosts/main-desktop-eac/default.nix
        ./modules/system/isDesktop.nix
        ./modules/system/core.nix
        ./modules/system/fortnite-eac.nix
        ./modules/system/desktop.nix
        home-manager.nixosModules.home-manager
        {
          home-manager = {
            useGlobalPkgs = true;
            useUserPackages = true;
            extraSpecialArgs = {inherit inputs;};
            backupFileExtension = "backup";
            users.vmohammad = {
              imports = [
                inputs.framr.homeManagerModules.default
                inputs.vicinae.homeManagerModules.default
                ./modules/home/shell
                ./modules/home/theme
                ./modules/home/services/mako.nix
                ./modules/home/services/vicinae.nix
                ./modules/home/services/hyprpaper.nix
                ./modules/home/services/hypridle.nix
                ./modules/home/services/hyprlock.nix
                ./modules/home/services/voice-chain.nix
                ./modules/home/terminal/kitty.nix
                ./modules/home/programs/bars/waybar.nix
                ./modules/home/programs/framr.nix
              ];
              home = {
                username = "vmohammad";
                homeDirectory = "/home/vmohammad";
                stateVersion = "25.11";
              };
            };
          };
        }
        inputs.agenix.nixosModules.default
        inputs.vicinae.nixosModules.default
        ./modules/stylix.nix
        {
          nixpkgs.config.allowUnfree = true;
          nixpkgs.overlays = [
            (import ./packages)
            inputs.waybar.overlays.default
          ];
        }
        ./modules/desktops/hyprland.nix
      ];
    };
    nixosConfigurations.server = nixpkgs.lib.nixosSystem {
      specialArgs = {inherit inputs;};
      modules = [
        ./hosts/server/default.nix
        ./modules/system
        ./modules/stylix.nix
        home-manager.nixosModules.home-manager
        {
          home-manager = {
            useGlobalPkgs = true;
            useUserPackages = true;
            extraSpecialArgs = {inherit inputs;};
            users.vmohammad = ./users/vmohammad/default.nix;
            backupFileExtension = "backup";
          };
        }
        inputs.agenix.nixosModules.default
        {
          nixpkgs.config.allowUnfree = true;
        }
      ];
    };
  };
}
