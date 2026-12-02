{
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.myConfig.eac;
  isDesktop = config.myConfig.isDesktop;
  esp = config.boot.loader.efi.efiSysMountPoint;
  eacCaDer = "${pkgs.cachyos-eac-signing-key}/share/cachyos-eac/cachyos-eac-ca.der";
  eacCaCrt = "${pkgs.cachyos-eac-signing-key}/share/cachyos-eac/cachyos-eac-ca.crt";
  signedBootEfi = "${pkgs.systemd-boot-cachyos-signed}/lib/systemd/boot/efi/systemd-bootx64.efi.signed";
in {
  options.myConfig.eac.enable = lib.mkEnableOption "Easy Anti-Cheat v2 kernel and boot configuration";

  config = lib.mkMerge [
    (lib.mkIf isDesktop {
      environment.systemPackages = with pkgs; [
        sbctl
        sbsigntool
        tpm2-tools
        mokutil
        efibootmgr
        cachyos-eac-signing-key
      ];

      environment.etc = {
        "cachyos-eac/cachyos-eac-ca.der".source = eacCaDer;
        "cachyos-eac/cachyos-eac-ca.crt".source = eacCaCrt;
      };

      system.activationScripts.sbctlEacKeys = ''
        if [ ! -f /var/lib/sbctl/keys/db/db.key ]; then
          ${pkgs.sbctl}/bin/sbctl create-keys || true
        fi
        install -Dm644 "${eacCaDer}" /var/lib/sbctl/keys/custom/db/cachyos-eac-ca.der
      '';

      systemd.services.sbctl-eac-enroll = {
        description = "Enroll Secure Boot keys with CachyOS EAC CA when in Setup Mode";
        wantedBy = ["multi-user.target"];
        unitConfig.ConditionPathExists = "/sys/firmware/efi/efivars";
        serviceConfig = {
          Type = "oneshot";
          RemainAfterExit = true;
        };
        script = ''
          setup_mode_file=$(ls /sys/firmware/efi/efivars/SetupMode-* 2>/dev/null | head -n1 || true)
          if [ -n "$setup_mode_file" ] && [ "$(od -An -tu1 -j4 -N1 "$setup_mode_file" | tr -d ' ')" = "1" ]; then
            ${pkgs.sbctl}/bin/sbctl enroll-keys --microsoft --firmware-builtin --custom
          fi
        '';
      };

      boot.loader.limine.secureBoot = lib.mkIf (!cfg.enable) {
        enable = true;
        autoGenerateKeys = true;
        autoEnrollKeys.enable = false;
      };
    })

    (lib.mkIf cfg.enable {
      boot.kernelPackages = lib.mkForce pkgs.linux-cachyos-eac;
      boot.extraModulePackages = lib.mkForce [];
      hardware.openrazer.enable = lib.mkForce false;

      security.tpm2 = {
        enable = true;
        abrmd.enable = true;
        tctiEnvironment.enable = true;
      };

      systemd.tmpfiles.rules = [
        "d /usr/lib/systemd/system 0755 root root -"
        "d /usr/local/bin 0755 root root -"
      ];

      security.lsm = lib.mkForce [
        "landlock"
        "lockdown"
        "yama"
        "integrity"
        "bpf"
      ];

      boot.kernelParams = [
        "lockdown=integrity"
        "iommu.passthrough=0"
        "intel_iommu=on"
        "module.sig_enforce=1"
        "sysctl.kernel.kexec_load_disabled=1"
      ];

      boot.loader.limine.enable = lib.mkForce false;
      boot.loader.systemd-boot = {
        enable = true;
        extraInstallCommands = ''
          install -Dm644 "${signedBootEfi}" "${esp}/EFI/systemd/systemd-bootx64.efi"
          install -Dm644 "${signedBootEfi}" "${esp}/EFI/BOOT/BOOTX64.EFI"
          install -Dm644 "${signedBootEfi}" "${esp}/EFI/cachyos-eac/systemd-bootx64.efi"
        '';
      };
    })
  ];
}
