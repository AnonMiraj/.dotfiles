{
  config,
  lib,
  ...
}: let
  root = "/var/lib/scribe-site";
  port = 8096;
  # dev owns the data dir, so the container runs as dev. The id is hardcoded
  # because dev's uid is allocated at activation (accounts.nix leaves it
  # unset), so it is not readable from the config; the assertion below fails
  # the build if that box ever stops being 1001:100.
  runAs = "1001:100";
in {
  # scribe.mko.software — Scribe's waitlist page (github.com/Mookhaled04/meet-scribe,
  # site/waitlist). A stock python image runs the repo's server.py, which serves the
  # page and keeps sign-ups in ${root}/data/scribe-site.sqlite3.
  #
  # Deploys need no rebuild: `python site/waitlist/deploy.py` (as dev) copies
  # index.html + server.py into ${root}/www, then restarts the container. The
  # unit restarts on any exit (see Restart below), so a plain `docker stop
  # scribe-site` also brings it back on the new code.
  config = lib.mkIf config.my.server.scribe.enable {
    # The host runs docker elsewhere (bosla, 3x-ui); pin it so the container and
    # dev's `docker` group access never fall back to the podman default.
    virtualisation.oci-containers.backend = "docker";

    assertions = [
      {
        assertion = config.users.users.dev.uid == null || config.users.users.dev.uid == 1001;
        message = "scribe-site: dev's uid has to stay 1001 (the container runs as ${runAs})";
      }
    ];

    systemd.tmpfiles.rules = [
      "d ${root} 0755 dev users -"
      "d ${root}/www 0755 dev users -"
      "d ${root}/data 0700 dev users -"
    ];

    virtualisation.oci-containers.containers.scribe-site = {
      image = "python:3.12-alpine";
      ports = ["127.0.0.1:${toString port}:8080"];
      volumes = [
        "${root}/www:/srv:ro"
        "${root}/data:/data"
      ];
      environment = {
        PORT = "8080";
        SCRIBE_SITE_DATA = "/data";
        PYTHONUNBUFFERED = "1";
      };
      user = runAs;
      # Until the first deploy lands there is nothing to serve. Idle instead of
      # falling back to `python -m http.server`, which would publish a directory
      # listing on a public domain. Caddy then answers 502.
      cmd = [
        "sh"
        "-c"
        ''
          if [ -f /srv/server.py ]; then exec python3 /srv/server.py; fi
          echo "scribe-site: no code in ${root}/www yet, idling"
          exec sleep infinity
        ''
      ];
    };

    # The deploy stops the container so `docker run` picks up the new server.py.
    # on-failure only restarts on a non-zero exit, which depends on the signal
    # handling of whatever server.py turns out to be; always is deterministic.
    systemd.services.docker-scribe-site.serviceConfig.Restart = lib.mkForce "always";
    # Same start limit problem as scribe-cloud: a deploy stop that turns into a
    # restart loop would brick the unit until an admin reset it.
    systemd.services.docker-scribe-site.startLimitIntervalSec = 0;

    services.caddy.virtualHosts."scribe.mko.software" = {
      extraConfig = ''
        encode zstd gzip
        reverse_proxy 127.0.0.1:${toString port}
      '';
    };
  };
}
