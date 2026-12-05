{osConfig, ...}: {
  services.rescrobbled = {
    enable = true;
    settings = {
      player-whitelist = ["Feishin"];
      listenbrainz-token-file = osConfig.age.secrets.listenbrainz-token.path;
    };
  };
}
