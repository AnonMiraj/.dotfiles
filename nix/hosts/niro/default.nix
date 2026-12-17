{
  inputs,
  self,
  ...
}: {
  flake.nixosConfigurations.niro = self.lib.configs.nixos "x86_64-linux" "niro";

  flake.aspects = {aspects, ...}: {
    niro = {
      nixos = {
        config,
        lib,
        pkgs,
        inputs',
        self',
        ...
      }: let
        # pi-web-access resolves its config directory from PI_CODING_AGENT_DIR
        # when set, else XDG_CONFIG_HOME/pi, else ~/.pi. PI WEB's sessiond
        # always exports PI_CODING_AGENT_DIR (the agent dir), and tmux panes
        # started under it inherit that, so a PI WEB session looks in
        # ~/.pi/agent while a plain terminal session looks in ~/.pi. Render the
        # same file at both paths so every resolution order finds it.
        piWebSearchConfig = builtins.toJSON {
          braveApiKey = config.sops.placeholder."brave-api-key";
          workflow = "none";
          autoOpenBrowser = false;
          summaryModel = "opencode-go/mimo-v2.6-flash";
        };
      in {
        imports = [
          ./hardware-configuration.nix
          ../../../cachix.nix
          (inputs.import-tree.filterNot (
              path:
                lib.hasSuffix "default.nix" path
                || lib.hasInfix "server/" (toString path)
            )
            ../../../modules)

          inputs.paseo.nixosModules.paseo
          inputs.sops-nix.nixosModules.sops

          inputs.home-manager.nixosModules.home-manager
          {
            home-manager.useGlobalPkgs = true;
            home-manager.backupFileExtension = "HMBackup";
            home-manager.useUserPackages = true;
            home-manager.users.nir.imports = [
              inputs.vicinae.homeManagerModules.default
              ../../../users/nir/home.nix
            ];
            home-manager.extraSpecialArgs = {
              inherit inputs inputs' self';
            };
          }
        ];

        fileSystems."/mnt/media" = {
          device = "/dev/disk/by-uuid/1baa8f80-394b-42ac-ae3d-8afea4740ae4";
          fsType = "ext4";
          options = ["nofail"];
        };

        # Wi-Fi is the LAN uplink (ethernet being removed); both NICs are
        # still allowed so a rebuild during the transition keeps working.
        networking.hostName = "niro";

        swapDevices = [
          {
            device = "/var/lib/swapfile";
            size = 16 * 1024;
          }
        ];

        my.lan = {
          address = "192.168.1.6";
          interfaces = ["enp43s0" "wlp0s20f3"];
        };

        system.stateVersion = "25.11";

        sops = {
          gnupg.sshKeyPaths = [];
          defaultSopsFile = ../../../secrets/secrets.yaml;
          age.sshKeyPaths = ["${config.users.users.nir.home}/.ssh/id_ed25519"];
          secrets = {
            brave-api-key = {
              owner = "nir";
            };
            rclone-vless-uuid = {};
          };
          templates.rclone-sing-box = {
            owner = "nir";
            mode = "0400";
            content = builtins.toJSON {
              log.level = "warn";
              inbounds = [
                {
                  type = "socks";
                  listen = "127.0.0.1";
                  listen_port = 12345;
                }
              ];
              outbounds = [
                {
                  type = "vless";
                  tag = "proxy";
                  server = "152.53.81.54";
                  server_port = 80;
                  uuid = config.sops.placeholder.rclone-vless-uuid;
                  packet_encoding = "xudp";
                  transport = {
                    type = "ws";
                    path = "/vless";
                    headers.Host = "playstation.net";
                    early_data_header_name = "Sec-WebSocket-Protocol";
                  };
                }
              ];
              route.final = "proxy";
            };
          };
          # Only the Brave key stays encrypted. The rest of the
          # pi-web-access config is declared here: never open the curator
          # browser for a search, and use a cheap model if a summary is
          # actually requested.
          templates.pi-web-search = {
            path = "${config.users.users.nir.home}/.pi/web-search.json";
            owner = "nir";
            content = piWebSearchConfig;
          };
          templates.pi-web-search-agent-dir = {
            path = "${config.users.users.nir.home}/.pi/agent/web-search.json";
            owner = "nir";
            content = piWebSearchConfig;
          };
        };
      };
      homeManager = {};
    };
  };
}
