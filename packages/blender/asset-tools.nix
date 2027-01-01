{
  autoPatchelfHook,
  importNpmLock,
  ktx-tools,
  lib,
  makeWrapper,
  nodejs,
  stdenv,
  symlinkJoin,
  writeShellScript,
}: let
  packageLock = builtins.fromJSON (builtins.readFile ./gltf-transform-lock.json);
  package = packageLock.packages."";
  version = package.dependencies."@gltf-transform/cli";
  modules = importNpmLock.buildNodeModules {
    inherit nodejs package packageLock;
    derivationArgs = {
      inherit version;
      nativeBuildInputs = [autoPatchelfHook];
      buildInputs = [stdenv.cc.cc.lib];
    };
  };
  ktx = writeShellScript "ktx" ''
    if [[ $# == 1 && $1 == --version ]]; then
      echo "ktx version: ${ktx-tools.version}"
      exit 0
    fi
    exec ${ktx-tools}/bin/ktx "$@"
  '';
in
  symlinkJoin {
    name = "blender-asset-tools-${version}";
    paths = [ktx-tools];
    nativeBuildInputs = [makeWrapper];
    postBuild = ''
      ln -sfn ${ktx} "$out/bin/ktx"
      makeWrapper ${lib.getExe nodejs} "$out/bin/gltf-transform" \
        --add-flags "${modules}/node_modules/@gltf-transform/cli/bin/cli.js" \
        --prefix PATH : "$out/bin"
      export HOME=$TMPDIR
      "$out/bin/gltf-transform" --version | grep -F '${version}'
      "$out/bin/ktx" --version | grep -F '${ktx-tools.version}'
      "$out/bin/ktx" create --help >/dev/null
    '';
  }
