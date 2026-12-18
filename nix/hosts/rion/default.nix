{
  inputs,
  self,
  ...
}: {
  flake.nixosConfigurations.rion = self.lib.configs.nixos "x86_64-linux" "rion";

  flake.aspects = {aspects, ...}: {
    rion = {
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
              path: let
                p = toString path;
              in
                lib.hasSuffix "default.nix" p
                || lib.hasInfix "server/" p
                # The laptop's Intel PRIME + Nvidia stack assumes i915/iGPU
                # bus IDs and an Nvidia dGPU. The AMD desktop has neither.
                || lib.hasSuffix "nvidia.nix" p
                # Intel AX1650i-specific reload watchdog.
                || lib.hasSuffix "iwlwifi-recovery.nix" p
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

        # Same logical host, new mainboard: keep the existing NVMe layout and
        # the service identity (LAN IP, media disk, secrets, home config).
        # Use the existing 16.9G swap partition from the old install instead of
        # the 16G swapfile the laptop still uses.
        swapDevices = [
          {
            device = "/dev/disk/by-uuid/9a24cce1-3265-43e6-9799-12c9ba9748bc";
          }
        ];
        fileSystems."/mnt/media" = {
          device = "/dev/disk/by-uuid/1baa8f80-394b-42ac-ae3d-8afea4740ae4";
          fsType = "ext4";
          options = ["nofail"];
        };

        # Integrated AMD RDNA2 graphics drive the display (and a discrete
        # AMD GPU once installed). `hardware.graphics` in modules/desktop.nix
        # supplies Mesa/Vulkan and `hardware.enableRedistributableFirmware` in
        # modules/system.nix supplies amdgpu firmware. The Nvidia/i915 module
        # is filtered out above, so Xorg/Wayland use amdgpu/modesetting here.
        services.xserver.videoDrivers = ["amdgpu"];

        networking.hostName = "rion";

        # Wired RTL8125 NIC is the LAN uplink. Adding the discrete GPU moved
        # its PCI bus from 06 to 09 (enp6s0 -> enp9s0), so pin the existing
        # name to the NIC MAC and keep the Headscale/split-DNS contract.
        systemd.network.links."10-lan" = {
          matchConfig.MACAddress = "30:56:0f:02:66:4b";
          linkConfig.Name = "enp9s0";
        };

        my.lan = {
          address = "192.168.1.6";
          interfaces = ["enp9s0"];
        };

        # Desktop: no battery, no AC-loss suspend logic.
        my.batterySuspend.enable = false;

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
