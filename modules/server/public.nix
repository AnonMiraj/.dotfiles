{
  config,
  lib,
  pkgs,
  ...
}: let
  inherit (lib) mkIf filterAttrsToList nameValuePair attrNames;

  # Cloudflare edge ranges (cloudflare.com/ips-v4 + ips-v6). Requests from
  # these get the real client IP parsed from the CF headers, so access logs
  # (and anything else IP-based) see visitors instead of CF edge IPs.
  cloudflareRanges = [
    "173.245.48.0/20"
    "103.21.244.0/22"
    "103.22.200.0/22"
    "103.31.4.0/22"
    "141.101.64.0/18"
    "108.162.192.0/18"
    "190.93.240.0/20"
    "188.114.96.0/20"
    "197.234.240.0/22"
    "198.41.128.0/17"
    "162.158.0.0/15"
    "104.16.0.0/13"
    "104.24.0.0/14"
    "172.64.0.0/13"
    "131.0.72.0/22"
    "2400:cb00::/32"
    "2606:4700::/32"
    "2803:f800::/32"
    "2405:b500::/32"
    "2405:8100::/32"
    "2a06:98c0::/29"
    "2c0f:f248::/32"
  ];
  targetOf = svc:
    if svc.proxyTarget != null
    then svc.proxyTarget
    else "localhost:${toString svc.port}";

  enabled = name: config.my.server.${config.my.publicServices.${name}.stack}.enable;
in
  mkIf config.my.server.public {
    services.caddy = {
      enable = true;
      globalConfig = lib.mkAfter ''
        servers {
          trusted_proxies static ${lib.concatStringsSep " " cloudflareRanges}
          trusted_proxies_strict
        }
      '';
      # vpn.almiraj.xyz is custom (panel + VLESS ws split), so it's added
      # explicitly below and excluded from the generic generator.
      virtualHosts = let
        others = attrNames (lib.filterAttrs (
            name: svc:
              enabled name
              && name != "3xui-panel"
              # Beszel vhosts need WebSocket-friendly proxy config; they are
              # generated explicitly below.
              && config.my.publicServices.${name}.stack != "beszel"
          )
          config.my.publicServices);
      in
        (builtins.listToAttrs
          (map (name:
              nameValuePair config.my.publicServices.${name}.domain {
                extraConfig = let
                  svc = config.my.publicServices.${name};
                in ''
                  ${lib.optionalString svc.auth ''
                    # tinyauth login (see modules/server/tinyauth.nix for the
                    # per-app path exceptions).
                    forward_auth 127.0.0.1:${toString config.my.server.tinyauth.port} {
                      uri /api/auth/caddy
                    }
                  ''}
                  reverse_proxy ${targetOf svc}
                '';
              })
            others))
        // {
          # 3x-ui: WebSocket VLESS (/vless) → loopback inbound :10001; rest → panel :2053
          "vpn.almiraj.xyz" = {
            extraConfig = ''
              handle /vless* {
                reverse_proxy 127.0.0.1:10001
              }
              handle {
                reverse_proxy 127.0.0.1:2053
              }
            '';
          };

          "http://playstation.net, http://*.playstation.net, http://playstation.com, http://*.playstation.com, http://sony.com, http://*.sony.com, http://152.53.81.54, http://ssh.almiraj.xyz" = {
            extraConfig = ''
              handle /vless* {
                reverse_proxy 127.0.0.1:10001
              }
              handle {
                respond "OK" 200
              }
            '';
          };
        }
        // lib.optionalAttrs config.my.server.beszel.enable (
          # Beszel hub: the generic proxy config is not enough here. The hub
          # accepts container/log uploads (10MB) and agents keep a WebSocket
          # open, so the upstream read timeout has to be raised.
          #
          # `hub.almiraj.xyz` is a DNS-only record pointing at this box: agents
          # reach the hub without Cloudflare in the path, because the proxied
          # `*.almiraj.xyz` names resolve to CF edges that some ISP paths
          # blackhole.
          let
            beszelSvcs = lib.filterAttrs (_: svc: svc.stack == "beszel") config.my.publicServices;
            # Only the browser-facing names get tinyauth; `hub.almiraj.xyz`
            # must stay open for the agents' WebSocket.
            gated = map (svc: svc.domain) (lib.attrValues (lib.filterAttrs (_: svc: svc.auth) beszelSvcs));
          in
            lib.genAttrs (map (svc: svc.domain) (lib.attrValues beszelSvcs) ++ ["hub.almiraj.xyz"]) (name: {
              extraConfig = ''
                ${lib.optionalString (lib.elem name gated) ''
                  forward_auth 127.0.0.1:${toString config.my.server.tinyauth.port} {
                    uri /api/auth/caddy
                  }
                ''}
                request_body {
                  max_size 10MB
                }
                reverse_proxy 127.0.0.1:${toString config.my.publicServices."beszel-hub".port} {
                  transport http {
                    read_timeout 360s
                  }
                }
              '';
            })
        );
    };

    networking.firewall.allowedTCPPorts = [80 443];
  }
