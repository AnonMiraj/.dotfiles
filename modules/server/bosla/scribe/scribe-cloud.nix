{
  config,
  lib,
  ...
}: let
  root = "/var/lib/scribe-cloud";
  port = 8790;
  domain = "cloud.scribe.mko.software";
  # dev owns the data dir, so the container runs as dev. The id is hardcoded
  # because dev's uid is allocated at activation (accounts.nix leaves it
  # unset), so it is not readable from the config; the assertion below fails
  # the build if that box ever stops being 1001:100.
  runAs = "1001:100";
in {
  # cloud.scribe.mko.software — Scribe Cloud (github.com/Mookhaled04/meet-scribe, cloud/):
  # Google sign-in, credits, Ask and the post-call notes job, with the provider gateway
  # beside it on the container's own localhost. Node standard library only.
  #
  # ${root}/app   code, copied by `python cloud/deploy.py` (as dev)
  # ${root}/data  SQLite, runtime.json, prompts/ — backed up by modules/backup.nix
  # ${root}/env   secrets the owner fills in: GOOGLE_CLIENT_ID, GOOGLE_CLIENT_SECRET,
  #               GATEWAY_TOKEN, KEY_SERVICE_TOKEN (same value) and provider keys
  #               (GEMINI_API_KEY, OPENAI_API_KEY, ...). Until GOOGLE_CLIENT_ID is set
  #               the container idles instead of crash-looping.
  #
  # The env file is plain text, readable only by dev. Moving these into sops
  # (secrets/vps.yaml + a sops.templates entry) would fit the rest of the box, but
  # it would also mean only `admin` can rotate the provider keys.
  config = lib.mkIf config.my.server.scribe.enable {
    # The host runs docker elsewhere (bosla, 3x-ui); pin it so the container and
    # dev's `docker` group access never fall back to the podman default.
    virtualisation.oci-containers.backend = "docker";

    assertions = [
      {
        assertion = config.users.users.dev.uid == null || config.users.users.dev.uid == 1001;
        message = "scribe-cloud: dev's uid has to stay 1001 (the container runs as ${runAs})";
      }
    ];

    systemd.tmpfiles.rules = [
      "d ${root} 0755 dev users -"
      "d ${root}/app 0755 dev users -"
      "d ${root}/data 0700 dev users -"
      # f (not f+): create if missing and fix the mode, never truncate, so a
      # filled-in env file survives every activation.
      "f ${root}/env 0600 dev users -"
    ];

    virtualisation.oci-containers.containers.scribe-cloud = {
      image = "node:22-alpine";
      ports = ["127.0.0.1:${toString port}:${toString port}"];
      volumes = [
        "${root}/app:/app:ro"
        "${root}/data:/data"
      ];
      environmentFiles = ["${root}/env"];
      environment = {
        HOST = "0.0.0.0";
        PORT = toString port;
        PUBLIC_URL = "https://${domain}";
        DB_PATH = "/data/scribe-cloud.sqlite";
        RUNTIME_FILE = "/data/runtime.json";
        PROMPTS_DIR = "/data/prompts";
        KEY_SERVICE_URL = "http://127.0.0.1:9000";
        GATEWAY_PORT = "9000";
      };
      user = runAs;
      cmd = [
        "sh"
        "-c"
        ''
          if [ ! -f /app/src/index.js ] || [ -z "$GOOGLE_CLIENT_ID" ]; then
            echo "scribe-cloud: waiting for code in /app and secrets in ${root}/env"; exec sleep infinity
          fi
          node /app/gateway/index.js & exec node /app/src/index.js
        ''
      ];
    };

    # `python cloud/deploy.py` stops the container to swap in new code; always
    # (not the module's on-failure) brings it back even on a clean exit.
    systemd.services.docker-scribe-cloud.serviceConfig.Restart = lib.mkForce "always";
    # Restart=always plus the default start limit once turned a deploy stop into
    # `start-limit-hit`, which left the unit dead until an admin reset it. 0 drops
    # the limit: the container needs no restart budget to be healthy.
    systemd.services.docker-scribe-cloud.startLimitIntervalSec = 0;

    services.caddy.virtualHosts.${domain} = {
      extraConfig = ''
        encode zstd gzip
        # Ask streams SSE and the meeting job streams NDJSON: pass bytes through as they come
        reverse_proxy 127.0.0.1:${toString port} {
          flush_interval -1
        }
      '';
    };
  };
}
