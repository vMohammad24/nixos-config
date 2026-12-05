{
  config,
  inputs,
  ...
}: {
  imports = [inputs.piper.nixosModules.default];

  services.tealfm-piper = {
    enable = true;
    environmentFiles = [config.age.secrets.piper-env.path];
    settings = {
      SERVER_PORT = 8080;
      SERVER_HOST = "127.0.0.1";
      SERVER_ROOT_URL = "https://piper.vmohammad.dev";
      ENABLE_SPOTIFY = false;
      ENABLE_LASTFM = false;
      ENABLE_LISTENBRAINZ = true;
      LISTENBRAINZ_INTERVAL_SECONDS = 10;
      ENABLE_APPLEMUSIC = false;
      ALLOWED_DIDS = ["did:plc:yqnztm6mvqzv4nsjfv42kfri"];
    };
  };
}
