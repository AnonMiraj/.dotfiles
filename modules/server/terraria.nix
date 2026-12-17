{
  config,
  lib,
  pkgs,
  ...
}: {
  options.my.server.terraria.enable = lib.mkEnableOption "Terraria TCP proxy to home desktop over reverse SSH";

  config = lib.mkIf config.my.server.terraria.enable {
    networking.firewall.allowedTCPPorts = [7777];

    # The SSH tunnel binds only loopback; expose only Terraria publicly.
    systemd.sockets.terraria-proxy = {
      description = "Public Terraria TCP listener";
      wantedBy = ["sockets.target"];
      listenStreams = ["0.0.0.0:7777"];
    };
    systemd.services.terraria-proxy = {
      description = "Forward Terraria connections to rion's SSH tunnel";
      requires = ["terraria-proxy.socket"];
      after = ["terraria-proxy.socket"];
      serviceConfig = {
        ExecStart = "${pkgs.systemd}/lib/systemd/systemd-socket-proxyd 127.0.0.1:17777";
        DynamicUser = true;
        NoNewPrivileges = true;
        PrivateTmp = true;
        ProtectHome = true;
        ProtectSystem = "strict";
      };
    };
  };
}
