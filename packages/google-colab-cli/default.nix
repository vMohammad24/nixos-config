{
  lib,
  fetchFromGitHub,
  fetchPypi,
  git,
  openssh,
  python3Packages,
}: let
  jupyter-mimetypes = python3Packages.buildPythonPackage rec {
    pname = "jupyter-mimetypes";
    version = "0.2.0";
    format = "wheel";

    src = fetchPypi {
      pname = "jupyter_mimetypes";
      inherit version;
      format = "wheel";
      dist = "py3";
      python = "py3";
      hash = "sha256-5tzZiSWOP8lENltlbZFzGRUX4OOTvYeOl85QDls4hSc=";
    };

    dependencies = with python3Packages; [
      pyarrow
      typing-extensions
    ];

    pythonImportsCheck = ["jupyter_mimetypes"];

    meta = {
      description = "Jupyter mimetypes serialization and deserialization";
      homepage = "https://github.com/datalayer/jupyter-mimetypes";
      license = lib.licenses.bsd3;
    };
  };

  jupyter-kernel-client = python3Packages.buildPythonPackage rec {
    pname = "jupyter-kernel-client";
    version = "0.9.0";
    format = "wheel";

    src = fetchPypi {
      pname = "jupyter_kernel_client";
      inherit version;
      format = "wheel";
      dist = "py3";
      python = "py3";
      hash = "sha256-d6y48vc42XYl1r0B7ozyHE1ZeQt7pGQQhxLbOHBBbyA=";
    };

    dependencies = with python3Packages; [
      jupyter-client
      jupyter-core
      jupyter-mimetypes
      requests
      traitlets
      typing-extensions
      websocket-client
    ];

    pythonImportsCheck = ["jupyter_kernel_client"];

    meta = {
      description = "Jupyter Kernel Client through HTTP and WebSocket";
      homepage = "https://github.com/datalayer/jupyter-kernel-client";
      license = lib.licenses.bsd3;
    };
  };
in
  python3Packages.buildPythonApplication {
    pname = "google-colab-cli";
    version = "0.8.1-unstable-2026-12-15";
    pyproject = true;

    src = fetchFromGitHub {
      owner = "googlecolab";
      repo = "google-colab-cli";
      rev = "8ba63ff1702dc15a7ac47bf68d187ca826f1d9b7";
      hash = "sha256-ejDeQCjzcoPrxXhxbDidU6JYhjmGvry9LaZ7L0hxqzM=";
    };

    env.SETUPTOOLS_SCM_PRETEND_VERSION = "0.8.2.dev10+g8ba63ff";

    postPatch = ''
      # Re-invoke the wrapped `colab` entrypoint instead of `sys.executable -m colab_cli.cli`,
      # because Nixpkgs injects dependencies via site.addsitedir inside `.colab-wrapped`.
      substituteInPlace src/colab_cli/commands/ssh.py \
        --replace-fail \
          'argv = [path_arg(sys.executable), "-m", "colab_cli.cli"]' \
          'argv = [path_arg("${placeholder "out"}/bin/colab")]'

      substituteInPlace tests/test_ssh.py \
        --replace-fail \
          '*[sys.executable, "-m", "colab_cli.cli", *global_args, "ssh"],' \
          '*["${placeholder "out"}/bin/colab", *global_args, "ssh"],' \
        --replace-fail 'assert argv[:7] == [' 'assert argv[:5] == [' \
        --replace-fail 'sys.executable,' '"${placeholder "out"}/bin/colab",' \
        --replace-fail '"-m",' "" \
        --replace-fail '"colab_cli.cli",' "" \
        --replace-fail 'assert argv[7:] ==' 'assert argv[5:] =='

      substituteInPlace tests/test_ssh_cmd.py \
        --replace-fail \
          'proxy = [sys.executable, "-m", "colab_cli.cli", "ssh", "--proxy-mode"]' \
          'proxy = ["${placeholder "out"}/bin/colab", "ssh", "--proxy-mode"]'
    '';

    build-system = with python3Packages; [
      hatchling
      hatch-vcs
    ];

    dependencies = with python3Packages;
      [
        click
        filelock
        google-auth
        google-auth-oauthlib
        html2text
        jupyter-kernel-client
        keyring
        nbformat
        packaging
        prompt-toolkit
        pydantic
        pygments
        requests
        rich
        typer
        typing-extensions
        websocket-client
      ]
      ++ requests.optional-dependencies.socks;

    makeWrapperArgs = [
      "--suffix"
      "PATH"
      ":"
      (lib.makeBinPath [openssh])
    ];

    nativeCheckInputs =
      [git]
      ++ (with python3Packages; [
        pytestCheckHook
        pytest-mock
      ]);

    preCheck = ''
      export HOME=$TMPDIR
    '';

    pythonImportsCheck = ["colab_cli"];

    meta = {
      description = "CLI for interacting with Google Colab";
      homepage = "https://github.com/googlecolab/google-colab-cli";
      license = lib.licenses.asl20;
      mainProgram = "colab";
      platforms = lib.platforms.unix;
    };
  }
