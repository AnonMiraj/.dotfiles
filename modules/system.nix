# Desktop system-level configuration: host identity, users, networking, hardware
# and base services. This module is desktop-only — `nix/hosts/rion/default.nix`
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
  # hostname is set per host under nix/hosts/
  # networking.wireless.enable = true; # Enables wireless support via wpa_supplicant.

  # Enable networking
  networking.networkmanager.enable = true;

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
  virtualisation.docker.daemon.settings = {
    features.cdi = true;
    # Large ROCm layers from ghcr.io hit unexpected EOF on this link. Download
    # one layer at a time and retry more than Docker's default 5 attempts.
    max-concurrent-downloads = 1;
    max-download-attempts = 20;
  };
  hardware.i2c.enable = true;
  hardware.enableRedistributableFirmware = true;
  hardware.bluetooth.enable = true;
  hardware.xone.enable = true;

  # SSH plus the explicitly requested direct service port.
  networking.firewall.allowedTCPPorts = [22 5555];

  nix.settings = {
    trusted-users = ["root" "nir"];
  };

  # Keep boot history across reboots for diagnostics.
  services.journald.settings.Journal.Storage = "persistent";
}
