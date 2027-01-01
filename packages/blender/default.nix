{
  checksums,
  cmake,
  alembic,
  imath,
  lib,
  stdenvNoCC,
  fetchurl,
  ffmpeg,
  mcp-for-blender,
  python3,
  makeWrapper,
  patchelf,
  stdenv,
  libx11,
  libxi,
  libxfixes,
  libxxf86vm,
  libxrender,
  libsm,
  libice,
  libxkbcommon,
  wayland,
  libdecor,
  libglvnd,
  libGLU,
  libdrm,
  vulkan-loader,
  alsa-lib,
  libpulseaudio,
  pipewire,
  numactl,
  zlib,
}: let
  manifest = builtins.fromJSON (builtins.readFile ./addons.json);
  pins = manifest.extensions;
  flipFluids = stdenv.mkDerivation {
    pname = "blender-flip-fluids";
    version = builtins.substring 0 12 manifest.flip_fluids.rev;
    src = fetchurl {
      name = "flip-fluids.tar.gz";
      url = "https://codeload.github.com/rlguy/Blender-FLIP-Fluids/tar.gz/${manifest.flip_fluids.rev}";
      inherit (manifest.flip_fluids) sha256;
    };
    nativeBuildInputs = [cmake];
    buildInputs = [alembic imath];
    cmakeFlags = ["-DDISTRIBUTE_SOURCE=OFF" "-DWITH_ALEMBIC=ON"];
    installPhase = ''
      runHook preInstall
      cp -r bl_flip_fluids/flip_fluids_addon "$out"
      mkdir -p "$out/resources/installation_data"
      echo 1 > "$out/resources/installation_data/installation_complete"
      test -s "$out/ffengine/lib/libffengine.so"
      test -s "$out/ffengine/lib/libffalembicengine.so"
      runHook postInstall
    '';
  };
  installExtensions = lib.concatStringsSep "\n" (lib.mapAttrsToList (name: pin: let
      archive = fetchurl {inherit (pin) url sha256;};
    in ''
      stage=$(mktemp -d)
      python3 -m zipfile -e ${archive} "$stage"
      if test -f "$stage/${name}/blender_manifest.toml"; then
        stage="$stage/${name}"
      fi
      test -f "$stage/__init__.py"
      test -f "$stage/blender_manifest.toml"
      mv "$stage" "$base/${series}/extensions/system/${name}"
    '')
    pins);
  matches = builtins.filter (m: m != null) (map
    (builtins.match "([0-9a-f]{64}) +blender-([0-9]+[.][0-9]+[.][0-9]+)-linux-x64[.]tar[.]xz")
    (lib.splitString "\n" (builtins.readFile checksums)));
  release = assert builtins.length matches == 1; builtins.head matches;
  version = builtins.elemAt release 1;
  series = lib.versions.majorMinor version;
  libraries = lib.makeLibraryPath [
    stdenv.cc.cc.lib
    libx11
    libxi
    libxfixes
    libxxf86vm
    libxrender
    libsm
    libice
    libxkbcommon
    wayland
    libdecor
    libglvnd
    libGLU
    libdrm
    vulkan-loader
    alsa-lib
    libpulseaudio
    pipewire
    numactl
    zlib
  ];
in
  stdenvNoCC.mkDerivation {
    pname = "blender-official";
    inherit version;
    src = fetchurl {
      url = "https://download.blender.org/release/Blender${series}/blender-${version}-linux-x64.tar.xz";
      sha256 = builtins.head release;
    };
    nativeBuildInputs = [makeWrapper patchelf python3];
    postPatch = ''
      patch -d ${series}/scripts -p1 < ${./animation.patch}
    '';
    dontStrip = true;
    dontPatchELF = true;
    installPhase = ''
      runHook preInstall
      base=$out/libexec/blender
      mkdir -p "$base"
      cp -a . "$base/"
      for exe in "$base"/{blender,blender-launcher,blender-thumbnailer,${series}/python/bin/python3*}; do
        if [[ -f $exe && ! -L $exe ]] && patchelf --print-interpreter "$exe" >/dev/null 2>&1; then
          patchelf --set-interpreter ${stdenv.cc.bintools.dynamicLinker} "$exe"
        fi
      done
      install -Dm644 ${./gpu.py} "$base/${series}/scripts/startup/nixos_gpu.py"
      substitute ${./export.py} "$base/${series}/scripts/startup/nixos_export.py" --replace-fail "@ffmpeg@" "${lib.getExe ffmpeg}"
      mkdir -p "$base/${series}/extensions/system" "$out/bin"
      ${installExtensions}
      cp -r ${flipFluids} "$base/${series}/extensions/system/flip_fluids_addon"
      test -f "$base/${series}/scripts/addons_core/rigify/__init__.py"
      python3 - "$base/${series}/extensions/system" <<'PY'
      from pathlib import Path
      import sys
      root = Path(sys.argv[1])
      for extension in ("animall", "bake_shape_keys"):
          for path in (root / extension).rglob("*.py"):
              text = path.read_text()
              if ".action.fcurves" not in text:
                  continue
              for owner in ("mesh.animation_data", "obj.data.shape_keys.animation_data", "anim_data"):
                  text = text.replace(owner + ".action.fcurves", "assigned_curves(" + owner + ")")
              if ".action.fcurves" in text:
                  raise RuntimeError(f"Unrecognized legacy animation access in {path}")
              text = text.replace("action_group=original_fcurve_group", "group_name=original_fcurve_group")
              path.write_text("""from bpy_extras.anim_utils import animdata_get_channelbag_for_assigned_slot

      def assigned_curves(data):
          bag = animdata_get_channelbag_for_assigned_slot(data)
          return bag.fcurves if bag else ()

      """ + text)
      PY
      substituteInPlace "$base/${series}/extensions/system/bake_to_single_material/utils.py" \
        --replace-fail 'if device.type == "CPU":' 'if device.type != backend:'
      substituteInPlace "$base/${series}/extensions/system/retarget/preset_handler.py" \
        --replace-fail 'shutil.copy2(os.path.join(bundled_dir, f), retarget_dir)' 'if not os.path.exists(os.path.join(retarget_dir, f)): shutil.copyfile(os.path.join(bundled_dir, f), os.path.join(retarget_dir, f))'
      install -Dm644 ${mcp-for-blender}/share/blender/blendermcp.py "$base/${series}/scripts/addons_core/blendermcp.py"
      ln -s ${lib.getExe mcp-for-blender} "$out/bin/mcp-for-blender"
      substitute ${./addons.py} "$base/${series}/scripts/startup/nixos_addons.py" --replace-fail "@extensions@" '${builtins.toJSON (builtins.attrNames pins ++ ["flip_fluids_addon"])}'
      makeWrapper "$base/blender" "$out/bin/blender" \
        --prefix LD_LIBRARY_PATH : "/run/opengl-driver/lib:${libraries}" \
        --set BLENDERMCP_NO_UPDATE_CHECK 1 \
        --set DISABLE_TELEMETRY true \
        --add-flags "--gpu-backend vulkan --gpu-device 1002/7550/0"
      install -Dm644 blender.desktop "$out/share/applications/blender.desktop"
      substituteInPlace "$out/share/applications/blender.desktop" --replace-fail 'Exec=blender ' "Exec=$out/bin/blender "
      install -Dm644 blender.svg "$out/share/icons/hicolor/scalable/apps/blender.svg"
      install -Dm644 blender-symbolic.svg "$out/share/icons/hicolor/symbolic/apps/blender-symbolic.svg"
      runHook postInstall
    '';
    doInstallCheck = true;
    installCheckPhase = ''
      HOME=$TMPDIR "$out/bin/blender" --background --factory-startup --python-exit-code 1 \
        --python-expr 'import bpy, addon_utils, nixos_addons, nixos_gpu, nixos_export; assert all(addon_utils.check(name)[1] for name in nixos_addons.modules); assert bpy.app.version_string.startswith("${version}")' \
        --python-expr 'import bpy, ctypes, pathlib, bl_ext.system.flip_fluids_addon as ff; bpy.ops.pose.rigify_generate.get_rna_type(); bpy.ops.flip_fluid_operators.bake_fluid_simulation_cmd.get_rna_type(); libs = pathlib.Path(ff.__file__).parent / "ffengine/lib"; ctypes.CDLL(str(libs / "libffengine.so")); ctypes.CDLL(str(libs / "libffalembicengine.so"))'
    '';
    meta = {
      mainProgram = "blender";
      platforms = ["x86_64-linux"];
      license = lib.licenses.gpl3Plus;
    };
  }
