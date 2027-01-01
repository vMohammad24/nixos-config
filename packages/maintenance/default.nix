{pkgs}: let
  inherit (pkgs) writeShellApplication;
in {
  update = writeShellApplication {
    name = "nixos-update";
    runtimeInputs = with pkgs; [git python3 nodejs alejandra nvd libnotify curl];
    text = ''exec python3 ${./update.py} "$@"'';
  };
  deploy = writeShellApplication {
    name = "nrbs";
    runtimeInputs = with pkgs; [coreutils openssh nh];
    text = builtins.readFile ./deploy.sh;
  };
  rebuild = writeShellApplication {
    name = "nrb";
    runtimeInputs = with pkgs; [nh nvd libnotify coreutils];
    text = builtins.readFile ./rebuild.sh;
  };
}
