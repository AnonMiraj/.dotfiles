{
  config,
  pkgs,
  ...
}: {
  # Terraria's Host & Play listens locally on TCP 7777. The VPS proxy
  # exposes it at 152.53.81.54:7777 without router port forwarding.
  systemd.user.services.terraria-tunnel = {
    Unit = {
      Description = "Terraria reverse SSH tunnel to almiraj";
      After = ["network-online.target"];
      Wants = ["network-online.target"];
    };
    Install.WantedBy = ["default.target"];
    Service = {
      ExecStart = "${pkgs.openssh}/bin/ssh -F /dev/null -NT -i ${config.home.homeDirectory}/.ssh/id_ed25519 -o BatchMode=yes -o StrictHostKeyChecking=yes -o ExitOnForwardFailure=yes -o ServerAliveInterval=30 -o ServerAliveCountMax=3 -o ConnectTimeout=10 -R 127.0.0.1:17777:127.0.0.1:7777 admin@152.53.81.54";
      Restart = "always";
      RestartSec = 5;
    };
  };
}
