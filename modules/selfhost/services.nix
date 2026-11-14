{
  config,
  pkgs,
  ...
}: let
  domain = config.my.lan.domain;

  # nixpkgs still pins Suwayomi 2.1.1867, which predates the protobuf
  # extension-repo format Keiyoushi now publishes (read `repo/index.pb`, not
  # `index.min.json`). Only the jar and its hash change here.
  suwayomi = pkgs.suwayomi-server.overrideAttrs (_: rec {
    version = "2.4.2366";
    src = pkgs.fetchurl {
      url = "https://github.com/Suwayomi/Suwayomi-Server/releases/download/v${version}/Suwayomi-Server-v${version}.jar";
      hash = "sha256-r5/rIK+dfr6eMHaebG68f8erHERziNQuAoCx2l/ge/0=";
    };
  });
in {
  systemd.services.glances = {
    description = "Glances system monitor";
    after = ["network.target"];
    wantedBy = ["multi-user.target"];
    serviceConfig = {
      User = "nir";
      Group = "users";
      # Glances 4.5.7 depends on python-jose, which nixpkgs now marks insecure
      # (CVE-2026-120459). JWT auth is optional and this instance runs without
      # --password, so drop the dependency; glances falls back cleanly.
      ExecStart = "${pkgs.glances.overridePythonAttrs (oldAttrs: {
        doCheck = false;
        dependencies = builtins.filter (p: p.pname != "python-jose") oldAttrs.dependencies;
      })}/bin/glances -w --port 3001 --bind 127.0.0.1";
      Restart = "on-failure";
      RestartSec = "5s";
    };
  };

  services.paseo = {
    enable = true;
    user = "nir";
    group = "users";
    hostnames = ["paseo.${domain}" "paseo.almiraj.xyz"];
    listenAddress = "0.0.0.0";
    port = 6767;
    openFirewall = true;
    environment = {
      PASEO_CORS_ORIGINS = "https://paseo.${domain},http://localhost:6767,http://127.0.0.1:6767,http://paseo.almiraj.xyz";
    };
  };
  systemd.services.paseo.serviceConfig.ExecStartPre = [
    "${pkgs.coreutils}/bin/rm -f ${config.users.users.nir.home}/.paseo/paseo.pid"
  ];

  systemd.services.dufs = let
    dufs-nochecks = pkgs.dufs.overrideAttrs (_: {doCheck = false;});
  in {
    description = "Dufs file server";
    after = ["network.target" "mnt-media.mount"];
    wantedBy = ["multi-user.target"];
    serviceConfig = {
      User = "nir";
      Group = "users";
      ExecStart = "${dufs-nochecks}/bin/dufs /mnt/media --port 3930 --bind 127.0.0.1";
      Restart = "on-failure";
      RestartSec = "5s";
    };
  };

  services.sonarr = {
    enable = true;
    openFirewall = true;
    group = "users";
  };

  services.prowlarr = {
    enable = true;
    openFirewall = true;
  };

  # TEMPORARY password recovery — delete this block once the new password is
  # set. Prowlarr has no reset command, and the official recovery procedure
  # (Servarr wiki, "Help I have locked myself out") is to remove the
  # AuthenticationMethod line from config.xml: on the next start Prowlarr
  # serves the UI unauthenticated and asks for a new password and method.
  #
  # It must be removed again afterwards: left in place it would strip the
  # authentication setting on every restart, permanently disabling login.
  systemd.services.prowlarr.preStart = ''
    ${pkgs.gnused}/bin/sed -i -E 's#\s*<AuthenticationMethod>[^<]*</AuthenticationMethod>##' \
      /var/lib/prowlarr/config.xml
  '';

  services.bazarr = {
    enable = true;
    listenPort = 6768;
    openFirewall = true;
    group = "users";
  };

  systemd.services.fix-media-perms = {
    description = "Set ACLs on /mnt/media for shared service access";
    after = ["mnt-media.mount"];
    before = ["transmission-daemon.service" "sonarr.service" "bazarr.service" "aria2.service"];
    wantedBy = ["multi-user.target"];
    serviceConfig = {
      Type = "oneshot";
      ExecStart = "${pkgs.acl}/bin/setfacl -R -m g:users:rwx /mnt/media";
      ExecStartPost = "${pkgs.acl}/bin/setfacl -R -m d:g:users:rwx /mnt/media";
      RemainAfterExit = true;
    };
  };
  services.transmission = {
    enable = true;
    package = pkgs.transmission_4;
    user = "nir";
    group = "users";
    home = "/var/lib/transmission";
    openFirewall = true;
    openRPCPort = true;
    settings = {
      download-dir = "/mnt/media";
      incomplete-dir = "/mnt/media/.incomplete";
      incomplete-dir-enabled = true;
      watch-dir = "/mnt/media/.watch";
      watch-dir-enabled = true;
      rpc-port = 9091;
      rpc-bind-address = "0.0.0.0";
      rpc-host-whitelist = "torr.${domain}";
      rpc-whitelist = "127.0.0.1,${config.my.lan.subnet}";
      peer-port = 51413;
      umask = 2;
    };
  };
  systemd.services.transmission.after = ["mnt-media.mount"];
  systemd.services.transmission.wants = ["mnt-media.mount"];

  # Jellyfin
  services.jellyfin = {
    enable = true;
    openFirewall = true;
    user = "nir";
  };
  systemd.services.jellyfin.after = ["mnt-media.mount"];
  systemd.services.jellyfin.wants = ["mnt-media.mount"];

  # Audiobookshelf — audiobooks and podcasts. Library lives on the media
  # disk (/mnt/media/audiobooks), so it runs as nir:users to read it.
  # 13378 (the upstream Docker port) because 8000 is taken on this host.
  services.audiobookshelf = {
    enable = true;
    host = "127.0.0.1";
    port = 13378;
    user = "nir";
    group = "users";
  };
  systemd.services.audiobookshelf.after = ["mnt-media.mount"];
  systemd.services.audiobookshelf.wants = ["mnt-media.mount"];

  # Sunshine (game streaming)
  services.sunshine = {
    enable = true;
    autoStart = true;
    capSysAdmin = true;
    openFirewall = true;
  };

  sops.secrets."aria2-rpc-secret" = {};

  # Aria2 Daemon
  services.aria2 = {
    enable = true;
    openPorts = true;
    rpcSecretFile = config.sops.secrets."aria2-rpc-secret".path;
    downloadDirPermission = "0775";
    serviceUMask = "0002";
    settings = {
      dir = "/mnt/media/downloads";
      max-connection-per-server = 16;
      min-split-size = "10M";
      split = 16;
      max-concurrent-downloads = 5;
      continue = true;
      enable-dht = true;
      rpc-allow-origin-all = true;
    };
  };
  systemd.services.aria2.after = ["mnt-media.mount"];
  systemd.services.aria2.wants = ["mnt-media.mount"];
  users.users.aria2.extraGroups = ["users"];

  # Local vision model for Arabic-aware meme descriptions. The bundled
  # Florence-2 captioners are English-only and cannot read text at all: an
  # Arabic meme comes back as "there is text at the top of the image".
  #
  # gemma3 is multimodal and multilingual, Arabic included. qwen2.5vl was
  # tried first and emits literal question marks on real memes, so it is
  # deliberately not declared here even though it is installed.
  #
  # Bound to 0.0.0.0 so the meme-search containers reach it through
  # host.docker.internal; the port is not opened in the firewall, so this is
  # reachable from the docker bridge and loopback only.
  services.ollama = {
    enable = true;
    package = pkgs.ollama-cuda;
    host = "0.0.0.0";
    port = 11434;
    loadModels = ["gemma3:4b"];
    environmentVariables = {
      # Descriptions are generated in long batches; the default 5m unload
      # would reload several GB between batches.
      OLLAMA_KEEP_ALIVE = "30m";
      OLLAMA_CONTEXT_LENGTH = "8192";
    };
  };

  # Suwayomi — runs the Mihon/Tachiyomi extension APKs server-side, so the
  # library downloads while the phone sleeps and every device reads the same
  # chapters. Also serves the local library: Local source accepts exactly one
  # root (multi-root is upstream feature request #877), and that root is
  # Manga/Eng — the Japanese tree stays out of Suwayomi.
  services.suwayomi-server = {
    enable = true;
    package = suwayomi;
    # The service reads /mnt/media and writes downloads there, so it runs as
    # nir:users like jellyfin and audiobookshelf do.
    user = "nir";
    group = "users";
    settings.server = {
      ip = "127.0.0.1";
      port = 4567;
      # Keiyoushi only publishes the new protobuf index now; the old
      # index.min.json is a two-entry stub. 2.4 calls these "stores"
      # (server.extensionRepos is the deprecated spelling).
      extensionStores = ["https://raw.githubusercontent.com/keiyoushi/extensions/repo/index.pb"];
      localSourcePath = "/mnt/media/Manga/Eng";
      downloadsPath = "/mnt/media/Manga/Downloads";
      downloadAsCbz = true;
      # No desktop here: kcef drags in a 243 MB Chromium download, and the
      # tray icon is pointless in a service.
      kcefEnabled = false;
      systemTrayEnabled = false;
    };
  };

  systemd.services.suwayomi-server.after = ["mnt-media.mount"];
  systemd.services.suwayomi-server.wants = ["mnt-media.mount"];
  # The upstream jar resolves its data dir through AppDirs, i.e. from
  # XDG_DATA_HOME (the -Dsuwayomi.tachidesk.config.server.rootDir the module
  # passes lands after `-jar`, so the JVM never sees it). Pointing
  # XDG_DATA_HOME at the module's dataDir keeps the state where the module
  # already creates it, instead of under the service user's home.
  systemd.services.suwayomi-server.environment.XDG_DATA_HOME = "/var/lib/suwayomi-server/.local/share";

  # Suwayomi refuses a downloadsPath that does not exist yet, so create it.
  systemd.tmpfiles.rules = ["d /mnt/media/Manga/Downloads 2775 nir users -"];

  # Vaultwarden moved to modules/selfhost/vaultwarden.nix.
}
