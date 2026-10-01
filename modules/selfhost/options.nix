{lib, ...}: let
  inherit (lib) types mkOption;
in {
  options.my = {
    services = mkOption {
      description = "Self-hosted service metadata for generating Caddy and Homepage";
      type = types.attrsOf (types.submodule ({...}: {
        options = {
          port = mkOption {
            type = types.port;
            description = "Local port the service runs on";
          };
          domain = mkOption {
            type = types.str;
            description = "Subdomain under the lan.domain zone";
          };
          proxyTarget = mkOption {
            type = types.nullOr types.str;
            default = null;
            description = "Override proxy target (default: localhost:<port>)";
          };
          homepage = {
            enable = mkOption {
              type = types.bool;
              default = true;
            };
            group = mkOption {
              type = types.nullOr types.str;
              default = null;
              description = "Homepage group (Media / Dev / System)";
            };
            name = mkOption {
              type = types.nullOr types.str;
              default = null;
            };
            description = mkOption {
              type = types.nullOr types.str;
              default = null;
            };
            icon = mkOption {
              type = types.nullOr types.str;
              default = null;
            };
          };
        };
      }));
    };

    caddy = {
      extraVhosts = mkOption {
        description = "Extra Caddy vhosts not tied to a service (e.g. lab.almiraj.xyz -> homepage)";
        type = types.attrsOf (types.submodule {
          options = {
            proxyTarget = mkOption {
              type = types.str;
              description = "Reverse proxy target (e.g. localhost:8082)";
            };
          };
        });
        default = {
          # Glance (modules/selfhost/glance.nix) is the dashboard now; Homepage
          # stays reachable on home.lab.almiraj.xyz / port 8082.
          "lab.almiraj.xyz".proxyTarget = "localhost:8085";
          "home.lab.almiraj.xyz".proxyTarget = "localhost:8082";
          "paseo.lab.almiraj.xyz".proxyTarget = "custom";
        };
      };
    };

    vps = {
      address = mkOption {
        type = types.str;
        default = "152.53.81.54";
        description = "Public IPv4 of the almiraj VPS (backup target).";
      };
    };
  };
}
