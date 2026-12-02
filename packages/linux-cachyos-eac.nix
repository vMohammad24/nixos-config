{
  lib,
  stdenv,
  fetchurl,
  libarchive,
  zstd,
  python3,
  kmod,
  pkgs,
}: let
  version = "7.3.5";
  pkgver = "7.3.5-2";
  modDirVersion = "7.3.5-2-cachyos-eac";

  kernel = lib.makeOverridable ({...}:
    stdenv.mkDerivation {
      pname = "linux-cachyos-eac";
      inherit version;

      src = fetchurl {
        url = "https://mirror.cachyos.org/repo/x86_64/cachyos/linux-cachyos-eac-${pkgver}-x86_64.pkg.tar.zst";
        hash = "sha256-i5PoJSXsbmdX1rHY+yLGG0cJ+7YjmuqZEX6d+ZIHi/k=";
      };

      nativeBuildInputs = [
        libarchive
        zstd
        python3
        kmod
      ];

      outputs = [
        "out"
        "modules"
      ];

      dontUnpack = true;
      dontConfigure = true;
      dontBuild = true;
      dontStrip = true;
      dontPatchELF = true;
      dontFixup = true;

      installPhase = ''
        runHook preInstall

        mkdir -p unpacked "$out" "$modules/lib/modules"
        bsdtar -xpf "$src" -C unpacked

        cp -p "unpacked/usr/lib/modules/${modDirVersion}/vmlinuz" "$out/bzImage"
        cp -a "unpacked/usr/lib/modules/${modDirVersion}" "$modules/lib/modules/${modDirVersion}"
        chmod -R u+w "$modules/lib/modules/${modDirVersion}"
        depmod -b "$modules" "${modDirVersion}"

        python3 - "$out/bzImage" "$out/config" <<'EOF'
        import gzip
        import subprocess
        import sys

        vmlinuz = open(sys.argv[1], "rb").read()
        idx = vmlinuz.find(b"\x28\xb5\x2f\xfd", 0x4000)
        if idx == -1:
          raise RuntimeError("zstd payload not found in vmlinuz")
        proc = subprocess.run(["zstd", "-dc"], input=vmlinuz[idx:], capture_output=True)
        raw = proc.stdout
        start = raw.find(b"IKCFG_ST")
        end = raw.find(b"IKCFG_ED")
        if start == -1 or end == -1:
          raise RuntimeError("IKCONFIG not found in kernel payload")
        cfg = gzip.decompress(raw[start + 8 : end])
        open(sys.argv[2], "wb").write(cfg)
        EOF

        runHook postInstall
      '';

      passthru = {
        inherit version modDirVersion;
        target = "bzImage";
        buildDTBs = false;
        features = {
          efiBootStub = true;
          ia32Emulation = true;
        };
        config = {
          isSet = opt: opt == "MODULES";
          isYes = opt: opt == "MODULES";
          isNo = _: false;
          isModule = _: false;
          isEnabled = opt: opt == "MODULES";
        };
        configfile = "${kernel}/config";
        kernelOlder = lib.versionOlder version;
        kernelAtLeast = lib.versionAtLeast version;
      };
    }) {};
in
  lib.makeExtensible (self: {
    inherit kernel stdenv;
    inherit (kernel) kernelOlder kernelAtLeast;
    cpupower = pkgs.linuxPackages.cpupower;
    callPackage = pkgs.newScope self;
  })
