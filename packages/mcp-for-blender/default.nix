{
  lib,
  fetchurl,
  python3Packages,
}: let
  pin = (builtins.fromJSON (builtins.readFile ../blender/addons.json)).mcp;
in
  python3Packages.buildPythonApplication {
    pname = "mcp-for-blender";
    inherit (pin) version;
    pyproject = true;

    src = fetchurl {
      inherit (pin) url sha256;
    };

    postInstall = ''
      install -Dm644 src/blender_mcp/bundled/addon.py "$out/share/blender/blendermcp.py"
    '';

    makeWrapperArgs = [
      "--set"
      "BLENDERMCP_NO_UPDATE_CHECK"
      "1"
      "--set"
      "DISABLE_TELEMETRY"
      "true"
      "--set-default"
      "BLENDER_MCP_SAFE_MODE"
      "1"
    ];

    build-system = [python3Packages.setuptools];
    dependencies = [
      python3Packages.mcp_1
      python3Packages.httpx
    ];

    pythonImportsCheck = ["blender_mcp"];

    meta = {
      description = "MCP server for Blender";
      homepage = "https://github.com/ahujasid/mcp-for-blender";
      license = lib.licenses.gpl3Plus;
      mainProgram = "mcp-for-blender";
    };
  }
