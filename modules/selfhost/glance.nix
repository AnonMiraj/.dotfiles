# Glance dashboard (https://github.com/glanceapp/glance), trialled as an
# alternative to the Homepage dashboard.
#
# Entries are generated from `my.services` plus `my.publicDashboard`, so a new
# service only needs one metadata block. Reachable at glance.<my.lan.domain>;
# the Caddy vhost and the DNS-only A record are generated from the my.services
# block, so nothing else has to be wired up.
{
  config,
  lib,
  ...
}: let
  h = import ../../lib/selfhost.nix {inherit lib config;};
  inherit (h) displayName domain domainOf hrefOf iconOf;

  svcOf = name: config.my.services.${name};

  jellyfinBase = "http://127.0.0.1:${toString config.my.services.jellyfin.port}";

  enabledNames =
    builtins.attrNames
    (lib.filterAttrs (_: svc: svc.dashboard.enable) config.my.services);

  # VPS board. These checks run from the desktop (rion), and every Cloudflare-proxied
  # *.almiraj.xyz name is blackholed on this ISP path, so only the DNS-only
  # records reach the VPS directly. Proxied names keep their public link but
  # check the hub instead, so the dot reflects "is the VPS up", never a false
  # red for a healthy service.
  vpsDirectNames = ["aldebaran-moe" "status" "beszel" "vpn" "headscale"];

  vpsDirectOverrides = {
    # tinyauth answers 401 for an authenticated name that is up.
    status."alt-status-codes" = [401];
    beszel."alt-status-codes" = [401];
    # 3x-ui's root is a 404; the panel path is the real readiness check.
    vpn."check-url" = "https://vpn.almiraj.xyz/xui_oV36PZWw/";
  };

  vpsMonitorSites =
    lib.mapAttrsToList (key: svc:
      {
        title =
          if svc.name != null
          then svc.name
          else key;
        url =
          if svc.href != null
          then svc.href
          else "https://${svc.domain}";
        icon =
          if svc.icon != null
          then svc.icon
          else "mdi:web";
      }
      // (vpsDirectOverrides.${key} or {})
      // (
        if lib.elem key vpsDirectNames
        then {}
        else {"check-url" = "https://hub.almiraj.xyz/";}
      ))
    config.my.publicDashboard;

  # Some services need more than the default `GET /`: Kokoro's FastAPI root is
  # a 404 (so the check URL moves to /health) and Sunshine's config UI answers
  # 401 even when healthy. Both are keyed by metadata name; the link stays the
  # hrefOf/Caddy name either way.
  siteOverrides = {
    kokoro = {
      "check-url" = "http://127.0.0.1:${toString config.my.services.kokoro.port}/health";
    };
    sunshine = {
      "alt-status-codes" = [401];
    };
  };

  # Every row gets an image from the same place the rest of the dashboard does:
  # the metadata dashboard-icons entry, with a plain library icon as fallback.
  monitorSites =
    map (name: let
      svc = svcOf name;
      icon =
        if iconOf svc != ""
        then iconOf svc
        else "mdi:web";
    in
      {
        title = displayName name svc;
        url = hrefOf svc;
        inherit icon;
      }
      // (siteOverrides.${name} or {}))
    enabledNames;

  # VPS names are deliberately not monitored from here: the Cloudflare-proxied
  # ones are blackholed on this ISP path, so a check would report timeouts for a
  # healthy host. The Beszel widget reports the hub's own view of both instead.

  # Upstream community widget (community-widgets/widgets/beszel-server-stats),
  # vendored under modules/selfhost/widgets/. It logs in with the hub user from
  # the VPS secret file on every render, so nothing expires here. No main `url`:
  # the template issues all requests itself.
  beszelWidget = {
    type = "custom-api";
    title = "Server stats";
    cache = "1m";
    options = {
      base-url = "https://hub.almiraj.xyz";
      email = "\${BESZEL_EMAIL}";
      password = "\${BESZEL_PASSWORD}";
    };
    template = builtins.readFile ./widgets/beszel-server-stats.html;
  };

  # Both are upstream community widgets, vendored under
  # modules/selfhost/widgets/ so they can be updated by replacing one file.
  jellyfinLatestWidget = {
    type = "custom-api";
    title = "Recently added";
    cache = "10m";
    options = {
      base-url = jellyfinBase;
      # Links and posters have to be browser-reachable, so they use the Caddy
      # name while the data requests stay on loopback.
      web-url = "https://fin.${domain}";
      api-key = "\${JELLYFIN_API_KEY}";
      user-name = "nir";
      library-name = "Shows";
      mode = "latest";
      item-count = 8;
      show-thumbnail = true;
      thumbnail-aspect-ratio = "portrait";
    };
    template = builtins.readFile ./widgets/jellyfin-latest.html;
  };

  jellyfinNextUpWidget = {
    type = "custom-api";
    title = "Continue watching";
    cache = "1m";
    options = {
      base-url = jellyfinBase;
      web-url = "https://fin.${domain}";
      api-key = "\${JELLYFIN_API_KEY}";
      user-name = "nir";
      mode = "nextup";
      item-count = 6;
      show-thumbnail = true;
      thumbnail-aspect-ratio = "landscape";
    };
    template = builtins.readFile ./widgets/jellyfin-latest.html;
  };

  # What has actually been played lately, straight out of Jellyfin's history.
  jellyfinHistoryWidget = {
    type = "custom-api";
    title = "Play history";
    cache = "5m";
    options = {
      media-server = "jellyfin";
      base-url = jellyfinBase;
      web-url = "https://fin.${domain}";
      api-key = "\${JELLYFIN_API_KEY}";
      user-name = "nir";
      history-length = 8;
      compact = true;
      show-thumbnail = true;
      thumbnail-aspect-ratio = "portrait";
    };
    template = builtins.readFile ./widgets/media-server-history.html;
  };

  # Glances is already running on this host; this adds what the builtin
  # server-stats strip does not show (temperatures, network throughput).
  glancesWidget = {
    type = "custom-api";
    title = "Glances";
    cache = "30s";
    options = {
      glances-url = "http://127.0.0.1:${toString config.my.services.glances.port}";
      server-name = config.networking.hostName;
      show-temperature = "true";
      show-disk-bar = "true";
      show-network = "true";
      network-interface = "enp9s0";
    };
    template = builtins.readFile ./widgets/glances-stats.html;
  };

  sonarrWidget = {
    type = "custom-api";
    title = "Upcoming";
    "title-url" = "https://${domainOf (svcOf "sonarr")}";
    cache = "30m";
    options = {
      service = "sonarr";
      type = "upcoming";
      size = "medium";
      "collapse-after" = 3;
      # Sonarr's calendar needs a rolling window; the widget builds it from
      # offsetNow, so there is no snapshot service for this.
      interval = 45;
      api-base-url = "http://127.0.0.1:8989";
      # Posters are loaded by the browser, so they come from the public name
      # (the API key travels in the query string).
      cover-base-url = "https://${domainOf (svcOf "sonarr")}";
      key = "\${SONARR_KEY}";
      url = "https://${domainOf (svcOf "sonarr")}";
    };
    template = builtins.readFile ./widgets/arr-releases.html;
  };

  dockerWidget = {
    type = "docker-containers";
    title = "Containers";
    format-container-names = true;
  };

  # No token: GitHub allows 60 requests per hour per source and the 12h cache
  # keeps this well inside that. Add a read-only token here if red dots start
  # appearing.
  releasesWidget = {
    type = "releases";
    title = "Updates";
    "show-source-icon" = true;
    limit = 8;
    "collapse-after" = 5;
    cache = "12h";
    repositories = [
      "glanceapp/glance"
      "jellyfin/jellyfin"
      "juanfont/headscale"
      "henrygd/beszel"
      "Gang-of-Beads/pi-web"
    ];
  };

  serverStatsWidget = {
    type = "server-stats";
    title = config.networking.hostName;
    servers = [
      {
        type = "local";
        name = config.networking.hostName;
        mountpoints = {
          "/" = {};
          "/mnt/media" = {name = "Media";};
        };
      }
    ];
  };

  clockWidget = {
    type = "clock";
    "hour-format" = "24h";
    timezones = [
      {
        timezone = "Africa/Cairo";
        label = "Cairo";
      }
    ];
  };

  calendarWidget = {
    type = "calendar";
    "first-day-of-week" = "monday";
  };

  todoWidget = {
    type = "to-do";
    id = config.networking.hostName;
  };

  monitorWidget = {
    type = "monitor";
    title = "Status";
    cache = "1m";
    sites = monitorSites;
  };

  # Bangs keep the startpage useful without leaving it. Jellyfin's is its own
  # web search, the rest are the usual web searches.
  searchWidget = {
    type = "search";
    autofocus = true;
    "search-engine" = "duckduckgo";
    bangs = [
      {
        title = "Jellyfin";
        shortcut = "!jf";
        url = "https://fin.${domain}/web/index.html#/search.html?query={QUERY}";
      }
      {
        title = "NixOS packages";
        shortcut = "!nix";
        url = "https://search.nixos.org/packages?query={QUERY}";
      }
      {
        title = "Arch Wiki";
        shortcut = "!aw";
        url = "https://wiki.archlinux.org/index.php?search={QUERY}";
      }
      {
        title = "GitHub";
        shortcut = "!gh";
        url = "https://github.com/search?q={QUERY}";
      }
      {
        title = "YouTube";
        shortcut = "!yt";
        url = "https://www.youtube.com/results?search_query={QUERY}";
      }
    ];
  };
in {
  services.glance = {
    enable = true;
    environmentFile = config.sops.templates."glance-env".path;
    settings = {
      server = {
        host = "127.0.0.1";
        port = config.my.services.glance.port;
        # Caddy terminates TLS in front of Glance.
        proxied = true;
      };

      branding = {
        "app-name" = config.networking.hostName;
        "logo-text" = "N";
      };

      pages = [
        # Startpage layout (docs/preconfigured-pages.md): search plus the status
        # board, which already links every service — bookmarks here duplicated
        # it. Desktop navigation stays visible on purpose: with it hidden there
        # is no way back to Media/System/VPS on desktop.
        {
          name = "Home";
          width = "slim";
          "center-vertically" = true;
          columns = [
            {
              size = "small";
              widgets = [clockWidget calendarWidget todoWidget];
            }
            {
              size = "full";
              widgets = [
                searchWidget
                monitorWidget
              ];
            }
          ];
        }

        # Jellyfin and Sonarr, both through upstream community widgets.
        {
          name = "Media";
          columns = [
            {
              size = "small";
              widgets = [sonarrWidget jellyfinHistoryWidget];
            }
            {
              size = "full";
              widgets = [jellyfinLatestWidget];
            }
            {
              size = "full";
              widgets = [jellyfinNextUpWidget];
            }
          ];
        }

        # Host resources and what is running where.
        {
          name = "System";
          "head-widgets" = [serverStatsWidget];
          columns = [
            {
              size = "full";
              widgets = [dockerWidget];
            }
            {
              size = "small";
              widgets = [releasesWidget glancesWidget];
            }
          ];
        }

        # Hub-reported metrics for both hosts plus a status board over the
        # public names (see vpsMonitorSites).
        {
          name = "VPS";
          columns = [
            {
              size = "full";
              widgets = [
                beszelWidget
                {
                  type = "monitor";
                  title = "Status";
                  cache = "1m";
                  sites = vpsMonitorSites;
                }
              ];
            }
          ];
        }
      ];
    };
  };

  # The Beszel widget logs in to the hub user that lives in the VPS secret file.
  # It arrives through the environment so it stays out of
  # /run/glance/glance.yaml, which anyone reading the store can see.
  sops.secrets."beszel-user-email".sopsFile = ../../secrets/vps.yaml;
  sops.secrets."beszel-user-password".sopsFile = ../../secrets/vps.yaml;
  # The Jellyfin key comes from its web UI (Dashboard -> API Keys); the Sonarr
  # key is read from Sonarr's own config.xml.
  sops.secrets."jellyfin-api-key" = {};
  sops.secrets."sonarr-api-key" = {};

  sops.templates."glance-env" = {
    content = ''
      BESZEL_EMAIL=${config.sops.placeholder."beszel-user-email"}
      BESZEL_PASSWORD=${config.sops.placeholder."beszel-user-password"}
      JELLYFIN_API_KEY=${config.sops.placeholder."jellyfin-api-key"}
      SONARR_KEY=${config.sops.placeholder."sonarr-api-key"}
    '';
    owner = "root";
    mode = "0400";
  };

  # The docker-containers widget reads /var/run/docker.sock, which is
  # root:docker 0660. PrivateUsers has to go: the socket's group is not mapped
  # inside the private user namespace, so group access is denied even with
  # SupplementaryGroups.
  systemd.services.glance.serviceConfig = {
    SupplementaryGroups = ["docker"];
    PrivateUsers = lib.mkForce false;
  };

  # /var/lib/glance-assets held the snapshot service's JSON, which is gone and
  # root-owned, so drop it on the next activation.
  systemd.tmpfiles.rules = [
    "R /var/lib/glance-assets - - - -"
  ];

  # The Jellyfin key arrives via EnvironmentFile, so rotating it has to restart
  # the unit; Glance only watches its YAML, not its environment.
  systemd.services.glance.restartTriggers = [config.sops.templates."glance-env".path];
}
