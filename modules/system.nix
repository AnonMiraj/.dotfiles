# Niro system-level configuration: host identity, users, networking, hardware
# and base services. This module is desktop-only — `nix/hosts/niro/default.nix`
# imports the whole modules/ tree, while almiraj imports only modules/shared.nix
# and modules/server/.
{
  config,
  pkgs,
  lib,
  ...
}: {
  security.sudo.extraRules = [
    {
      users = ["nir"];
      commands = [
        {
          command = "/run/current-system/sw/bin/nixos-rebuild";
          options = ["NOPASSWD" "SETENV"];
        }
        {
          command = "/run/current-system/sw/bin/nix";
          options = ["NOPASSWD"];
        }
      ];
    }
  ];
  networking.hostName = "niro"; # Define your hostname.
  # networking.wireless.enable = true; # Enables wireless support via wpa_supplicant.

  # Enable networking
  networking.networkmanager.enable = true;
  # Intel AX1650i (iwlwifi, so-a0-hr-b0-89.ucode): firmware asserts when it
  # joins the 5 GHz BSSID of SSID Sigma and dies until the driver is
  # reloaded. The Sigma profile is therefore pinned to 2.4 GHz, and
  # modules/iwlwifi-recovery.nix reloads the driver when it wedges anyway.
  networking.networkmanager.wifi.macAddress = "preserve";
  networking.networkmanager.wifi.scanRandMacAddress = false;
  networking.networkmanager.wifi.powersave = false;

  swapDevices = [
    {
      device = "/var/lib/swapfile";
      size = 16 * 1024;
    }
  ];

  # Kill worst process before RAM thrash freezes box.
  services.earlyoom.enable = true;

  # Define a user account. Don't forget to set a password with ‘passwd’.
  users.users.nir = {
    isNormalUser = true;
    description = "nir";
    extraGroups = ["networkmanager" "wheel" "docker" "i2c" "input" "audio" "gamemode"];
    shell = pkgs.fish;
    packages = with pkgs; [
    ];
    # PI WEB runs as systemd *user* services; linger starts nir's user manager
    # at boot so the session daemon is up before the first login.
    linger = true;
  };

  # Let the gamemode group drive the privileged CPU governor/procsys helpers
  # without a pkexec prompt. The module creates the group but does not install
  # this rule.
  environment.etc."polkit-1/rules.d/49-gamemode.rules".source = "${pkgs.gamemode}/share/polkit-1/rules.d/gamemode.rules";
  programs.nix-ld.enable = true;
  virtualisation.docker.daemon.settings.features.cdi = true;
  hardware.nvidia-container-toolkit.enable = true;
  hardware.i2c.enable = true;
  hardware.enableRedistributableFirmware = true;
  hardware.bluetooth.enable = true;
  hardware.xone.enable = true;

  # SSH plus the explicitly requested direct service port.
  networking.firewall.allowedTCPPorts = [22 5555];

  nix.settings = {
    trusted-users = ["root" "nir"];
  };

  # Journal was volatile, so iwlwifi crash history died on reboot.
  services.journald.settings.Journal.Storage = "persistent";
}
