# Beszel hub + local agent on the VPS.
#
# Replaces gatus: the hub is the dashboard/alerting UI, and one agent per host
# reports CPU/memory/disk/network plus systemd unit state (via D-Bus) and
# Docker container stats. Home agents dial out with a universal token, so niro
# needs no inbound port.
#
# The hub stores its state in PocketBase collections under
# `services.beszel.hub.dataDir` (systems, alert rules, notification URLs), so
# that directory is not declarative and must be backed up — see modules/backup.nix.
{
  config,
  lib,
  ...
}: {
  config = lib.mkIf config.my.server.beszel.enable {
    # Raw values, composed into EnvironmentFiles below: the hub seeds the first
    # user on an empty database, and the agent authenticates with a universal
    # token copied from Settings → Tokens.
    sops.secrets."beszel-user-email" = {};
    sops.secrets."beszel-user-password" = {};
    sops.secrets."beszel-agent-token" = {};

    # Read by systemd as root before the unit drops privileges, so the
    # DynamicUser hub needs no access to the secret files themselves.
    sops.templates."beszel-hub-env" = {
      content = ''
        USER_EMAIL=${config.sops.placeholder."beszel-user-email"}
        USER_PASSWORD=${config.sops.placeholder."beszel-user-password"}
      '';
      owner = "root";
      mode = "0400";
    };

    sops.templates."beszel-agent-env" = {
      content = ''
        TOKEN=${config.sops.placeholder."beszel-agent-token"}
      '';
      owner = "root";
      mode = "0400";
    };

    services.beszel.hub = {
      enable = true;
      host = "127.0.0.1";
      port = 8090;
      environment = {
        # Used for notification links and agent install commands. Stage 1
        # serves the hub on beszel.almiraj.xyz; stage 2 repoints the old
        # status.almiraj.xyz name at it and updates this value.
        APP_URL = "https://beszel.almiraj.xyz";
        CHECK_UPDATES = "true";
      };
      environmentFile = config.sops.templates."beszel-hub-env".path;
    };

    services.beszel.agent = {
      enable = true;
      # Localhost: the VPS agent talks to the hub over loopback, not through
      # Cloudflare/Caddy.
      environment = {
        HUB_URL = "http://127.0.0.1:8090";
        # Hub SSH public key (non-secret): the agent refuses to start without
        # it, and the hub uses the matching private key for --include-system-
        # style SSH connections. Stable per hub data dir, which is backed up.
        KEY = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAICfzry/LKgwtpHR1aS7QMKV82KiHZuNuepQYXJT8pvP3";
      };
      environmentFile = config.sops.templates."beszel-agent-env".path;
    };
  };
}
