{pkgs}: let
  inherit (pkgs) lib;
  release = name: version: hash: let
    pname = lib.toLower name;
    packaged = pkgs.${pname};
  in
    if lib.versionAtLeast packaged.version version
    then packaged
    else
      pkgs.stdenvNoCC.mkDerivation {
        inherit pname version;
        src = pkgs.fetchurl {
          url = "https://github.com/${name}/${name}/releases/download/v${version}/${name}.master.${version}.linux-core-x64.tar.gz";
          inherit hash;
        };
        nativeBuildInputs = [pkgs.autoPatchelfHook pkgs.makeWrapper];
        buildInputs = [pkgs.stdenv.cc.cc.lib pkgs.zlib];
        dontStrip = true;
        postUnpack = ''
          rm -r "$sourceRoot/${name}.Update" "$sourceRoot/libcoreclrtraceptprovider.so"
        '';
        installPhase = ''
          mkdir -p "$out/lib/${pname}" "$out/bin"
          cp -a . "$out/lib/${pname}/bin"
          printf '%s\n' 'PackageVersion=${version}' 'PackageAuthor=NixOS' 'UpdateMethod=External' 'UpdateMethodMessage=Managed by NixOS' > "$out/lib/${pname}/package_info"
          makeWrapper "$out/lib/${pname}/bin/${name}" "$out/bin/${name}" \
            --prefix LD_LIBRARY_PATH : ${lib.makeLibraryPath [pkgs.icu pkgs.openssl pkgs.krb5 pkgs.sqlite pkgs.zlib]}
        '';
        meta = {
          mainProgram = name;
          platforms = ["x86_64-linux"];
          inherit (packaged.meta) license;
        };
      };
in {
  radarr = release "Radarr" "7.1.2.11103" "sha256-CYvlXh+lGiP7WqP4RQ32x+GCuTabAu/fIUVTNJ1Clnc=";
  prowlarr = release "Prowlarr" "3.2.1.5871" "sha256-cJl7cXhzI2h5yZcUHVLTD3Z6rY9cC9sjBVkmKnxnVZM=";
}
