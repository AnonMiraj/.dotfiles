# Beszel agent for the home host.
#
# Replaces push-status: the agent reports host metrics, Docker container stats
# and systemd unit state (active/failed/restart counts, via D-Bus) straight to
# the hub on the VPS. Nothing is probed from the outside and no timer pushes
# anything, so a dead VPS cannot stall a rebuild here.
#
# The agent dials out with a universal token, so no inbound port is opened and
# Cloudflare/Caddy only ever sees the outbound WebSocket. The hub still runs on
# the VPS because the tailnet is not always up on this host.
{
  config,
  lib,
  ...
}: {
  sops.secrets."beszel-agent-token" = {};

  # systemd reads EnvironmentFile as root, so the secret stays 0400 root:root
  # and the agent (DynamicUser) never needs access to the file itself.
  sops.templates."beszel-agent-env" = {
    content = ''
      TOKEN=${config.sops.placeholder."beszel-agent-token"}
    '';
    owner = "root";
    mode = "0400";
  };

  services.beszel.agent = {
    enable = true;
    # NVMe health for nvme0 (root) and nvme1 (media), surfaced in the hub's
    # SMART tab. mainline has no SMART, so this is home-only.
    #
    # Trade-off: the module drops the agent's sandbox for this — it sets
    # PrivateDevices=false, NoNewPrivileges=false and adds CAP_SYS_RAWIO +
    # CAP_SYS_ADMIN, which is more privilege than the rest of the agent needs.
    smartmon.enable = true;
    environment = {
      # DNS-only record that resolves straight to the VPS: the Cloudflare-
      # proxied beszel/status names resolve to CF edges this ISP path drops.
      HUB_URL = "https://hub.almiraj.xyz";
      # Pin the name shown in the hub; otherwise it follows the hostname.
      SYSTEM_NAME = config.networking.hostName;
      # Hub SSH public key (non-secret). The agent exits without it even when
      # it registers over the WebSocket. Stable per hub data dir (backed up).
      KEY = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAICfzry/LKgwtpHR1aS7QMKV82KiHZuNuepQYXJT8pvP3";
    };
    environmentFile = config.sops.templates."beszel-agent-env".path;
  };
}
