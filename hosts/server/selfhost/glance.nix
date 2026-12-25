let
  inherit (import ./constants.nix) sites servicePorts;

  leftColumn = {
    size = "small";
    widgets = [
      {type = "clock";}
      {type = "calendar";}
      {
        type = "weather";
        location = "Amman, Jordan";
      }
      {
        type = "server-stats";
        servers = [
          {
            type = "local";
            name = "NixOS Server";
          }
        ];
      }
    ];
  };

  centerColumn = {
    size = "full";
    widgets = [
      {
        type = "search";
        search-engine = "duckduckgo";
        autofocus = true;
      }
      {
        type = "monitor";
        title = "Infrastructure";
        inherit sites;
      }
      {
        type = "rss";
        title = "News & Releases";
        style = "detailed-list";
        feeds = [
          {
            url = "http://feeds.bbci.co.uk/news/world/rss.xml";
            title = "BBC News";
          }
          {
            url = "https://nixos.org/blog/announcements-rss.xml";
            title = "NixOS Announcements";
          }
        ];
      }
    ];
  };

  rightColumn = {
    size = "small";
    widgets = [
      {
        type = "bookmarks";
        title = "Quick Links";
        groups = [
          {
            title = "Development";
            links = [
              {
                title = "GitHub";
                url = "https://github.com/";
                icon = "si:github";
              }
              {
                title = "NixOS Search";
                url = "https://search.nixos.org";
                icon = "si:nixos";
              }
            ];
          }
        ];
      }
      {
        type = "reddit";
        subreddit = "selfhosted";
        show-thumbsnail = true;
        sort-by = "top";
        top-period = "day";
      }
    ];
  };
in {
  services.glance = {
    enable = true;
    settings = {
      server = {
        host = "127.0.0.1";
        port = servicePorts.home;
      };
      pages = [
        {
          name = "Home";
          columns = [leftColumn centerColumn rightColumn];
        }
      ];
    };
  };
}
