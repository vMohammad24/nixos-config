{
  stdenv,
  fetchurl,
  libarchive,
  zstd,
}:
stdenv.mkDerivation {
  pname = "systemd-boot-cachyos-signed";
  version = "262.2_1-1";

  src = fetchurl {
    url = "https://mirror.cachyos.org/repo/x86_64/cachyos/systemd-boot-cachyos-signed-262.2_1-1-x86_64.pkg.tar.zst";
    hash = "sha256-VVOov5qZydkkFEFOmRT7A1YIrr8AnDea8NNnJXqt/KY=";
  };

  nativeBuildInputs = [
    libarchive
    zstd
  ];

  dontUnpack = true;
  dontConfigure = true;
  dontBuild = true;
  dontStrip = true;
  dontPatchELF = true;
  dontFixup = true;

  installPhase = ''
    runHook preInstall

    mkdir -p unpacked "$out/lib/systemd/boot/efi"
    bsdtar -xpf "$src" -C unpacked
    cp -p unpacked/usr/lib/systemd/boot/efi/systemd-bootx64.efi.signed "$out/lib/systemd/boot/efi/"

    runHook postInstall
  '';
}
