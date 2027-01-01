{
  pkgs,
  lib,
  writeShellApplication,
}: let
  bindings = pkgs.stdenvNoCC.mkDerivation {
    pname = "ffmpeg-sys-fframes";
    version = "9.0.0";
    src = pkgs.fetchurl {
      url = "https://static.crates.io/crates/ffmpeg-sys-fframes/ffmpeg-sys-fframes-9.0.0.crate";
      name = "ffmpeg-sys-fframes-9.0.0.tar.gz";
      hash = "sha256-z8gSMkDqk19NdmMjl5hDZQr9bQC0dcVh07uKWaLm4x8=";
    };
    installPhase = ''
      substituteInPlace build.rs \
        --replace-fail 'env::var("CARGO_FEATURE_STATIC").is_ok()' false \
        --replace-fail 'env::var("CARGO_FEATURE_BUILD").is_ok()' false
      substituteInPlace hwcontext_wrapper.h \
        --replace-fail '#if __has_include(<libavutil/hwcontext_cuda.h>)' '#if 0'
      cp -r . "$out"
    '';
  };
  cargoConfig = pkgs.writeText "fframes.toml" ''
    [patch.crates-io]
    ffmpeg-sys-fframes = { path = "${bindings}" }
  '';
  libraries = with pkgs; [
    ffmpeg
    x264
    x265
    libopus
    libvpx
    lame
    alsa-lib
    freetype
    fontconfig
    expat
    zlib
    libpng
    vulkan-loader
    vulkan-headers
    libva
    libdrm
    wayland
    libxkbcommon
    libX11
    libXcursor
    libXi
    libXrandr
    stdenv.cc.cc.lib
  ];
in
  writeShellApplication {
    name = "fframes";
    runtimeInputs = with pkgs; [
      cargo-fframes
      cargo
      rustc
      gcc
      gnumake
      cmake
      ninja
      pkg-config
      yasm
      nasm
      clang
      python3
      git
      curl
      perl
      ffmpeg
    ];
    text = ''
      export VK_LOADER_DRIVERS_DISABLE="''${VK_LOADER_DRIVERS_DISABLE-*lvp*}"
      export LIBCLANG_PATH="${pkgs.libclang.lib}/lib"
      export PKG_CONFIG_PATH="${pkgs.xorgproto}/share/pkgconfig:${lib.makeSearchPathOutput "dev" "lib/pkgconfig" libraries}''${PKG_CONFIG_PATH:+:$PKG_CONFIG_PATH}"
      export LD_LIBRARY_PATH="${lib.makeLibraryPath libraries}''${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
      export LIBRARY_PATH="${lib.makeLibraryPath libraries}''${LIBRARY_PATH:+:$LIBRARY_PATH}"
      case "''${1:-}" in
        ""|-h|--help)
          echo "Usage: fframes new NAME --yes | build | preview | frame TIME | render"
          echo "       fframes cargo ARGS... | exec COMMAND... | -- --help (project options)"
          ;;
        --) shift; exec cargo --config ${cargoConfig} run --release -- "$@" ;;
        new) exec cargo fframes "$@" ;;
        exec) shift; exec "$@" ;;
        cargo) shift; exec cargo --config ${cargoConfig} "$@" ;;
        build) shift; exec cargo --config ${cargoConfig} build --release "$@" ;;
        *) exec cargo --config ${cargoConfig} run --release -- "$@" ;;
      esac
    '';
  }
