{
  lib,
  appimageTools,
  fetchurl,
}: let
  pname = "epic-games-launcher";
  version = "0.123.0+gee1223b";

  src = fetchurl {
    url = "https://content-download-egs.distro.on.epicgames.com/Builds/EGLv2/0.123.0%2Bgee1223b/Linux/EpicGamesLauncher-x86_64.AppImage";
    hash = "sha256-sEXRZttejTLeUgABfOr5prMCsjiuP3oW74x+asnbynY=";
  };

  appimageContents = appimageTools.extract {
    inherit pname version src;
  };
in
  appimageTools.wrapType2 {
    inherit pname version src;

    extraPkgs = pkgs: [
      pkgs.gamemode
      pkgs.mangohud
      pkgs.python3
      pkgs.gnutls
      pkgs.p11-kit
      pkgs.cacert
      pkgs.openssl
      pkgs.libnghttp2
      pkgs.pkgsi686Linux.gnutls
      pkgs.pkgsi686Linux.p11-kit
    ];

    profile = ''
      export SSL_CERT_FILE=/etc/ssl/certs/ca-certificates.crt
      export NIX_SSL_CERT_FILE=/etc/ssl/certs/ca-certificates.crt
    '';

    extraInstallCommands = ''
      for f in ${appimageContents}/*.desktop; do
        if [ -f "$f" ]; then
          install -Dm444 "$f" "$out/share/applications/$(basename "$f")"
          substituteInPlace "$out/share/applications/$(basename "$f")" \
            --replace-quiet 'Exec=EpicGamesLauncher' "Exec=$out/bin/${pname}" \
            --replace-quiet 'Exec=AppRun' "Exec=$out/bin/${pname}"
        fi
      done
      if [ -d "${appimageContents}/usr/share/icons" ]; then
        mkdir -p "$out/share"
        cp -r "${appimageContents}/usr/share/icons" "$out/share/"
      fi
    '';

    meta = {
      description = "Epic Games Launcher";
      homepage = "https://www.epicgames.com/";
      license = lib.licenses.unfree;
      platforms = ["x86_64-linux"];
      mainProgram = pname;
    };
  }
