{
  stdenv,
  fetchurl,
  libarchive,
  zstd,
}:
stdenv.mkDerivation {
  pname = "cachyos-eac-signing-key";
  version = "1-2";

  src = fetchurl {
    url = "https://mirror.cachyos.org/repo/x86_64/cachyos/cachyos-eac-signing-key-1-2-any.pkg.tar.zst";
    hash = "sha256-qnr47+0KwggYoPxCMiFQckI3arqzJJusQVJN3ztLxI0=";
  };

  nativeBuildInputs = [
    libarchive
    zstd
  ];

  dontUnpack = true;
  dontConfigure = true;
  dontBuild = true;
  dontFixup = true;

  installPhase = ''
    runHook preInstall

    mkdir -p unpacked "$out/share/cachyos-eac"
    bsdtar -xpf "$src" -C unpacked
    cp -p unpacked/usr/share/cachyos-eac/cachyos-eac-ca.crt "$out/share/cachyos-eac/"
    cp -p unpacked/usr/share/cachyos-eac/cachyos-eac-ca.der "$out/share/cachyos-eac/"

    runHook postInstall
  '';
}
