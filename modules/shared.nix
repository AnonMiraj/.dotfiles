{
  config,
  lib,
  pkgs,
  ...
}: {
  imports = [./shared-lan.nix];

  # Shared NixOS base — imported by every host (desktop `rion`/legacy `niro` + VPS `almiraj`).
  #
  # Everything else under modules/ is desktop-only: `nix/hosts/rion/default.nix`
  # imports the whole tree except modules/server/, while `almiraj` imports this
  # file plus modules/server/ only. Keep only genuinely cross-host settings here.
  time.timeZone = "Africa/Cairo";

  # Select internationalisation properties.
  i18n.defaultLocale = "en_US.UTF-8";

  i18n.extraLocaleSettings = {
    LC_ADDRESS = "en_US.UTF-8";
    LC_IDENTIFICATION = "en_US.UTF-8";
    LC_MEASUREMENT = "en_US.UTF-8";
    LC_MONETARY = "en_US.UTF-8";
    LC_NAME = "en_US.UTF-8";
    LC_NUMERIC = "en_US.UTF-8";
    LC_PAPER = "en_US.UTF-8";
    LC_TELEPHONE = "en_US.UTF-8";
    LC_TIME = "en_US.UTF-8";
  };

  # Common nix settings. Per-host substituters / trusted-users / sandbox live in
  # each host's own `nix.settings` block (they merge in).
  nix.settings = {
    experimental-features = ["nix-command" "flakes"];
  };

  nix.gc = {
    automatic = true;
    dates = "weekly";
    options = "--delete-older-than 30d";
  };
  nix.optimise.automatic = true;

  # Docker engine — desktop and VPS both run containers.
  virtualisation.docker.enable = true;

  # OpenSSH server on every host. Keys-only / account policy is per-host.
  services.openssh.enable = true;

  # Mosh — roaming-friendly SSH alternative. Adds client+server and opens
  # UDP 60000-61000 on both hosts (openFirewall defaults to true).
  programs.mosh.enable = true;

  # ── GLOBAL packages — useful on every host (desktop rion + VPS almiraj) ──
  #
  # Ownership rule: anything here is present on both hosts, so it must not
  # be repeated in modules/packages/* (desktop-only) or modules/server/pkgs.nix
  # (VPS-only). Cosmetic desktop extras belong in modules/packages/shell.nix.
  nixpkgs.config.allowUnfree = true;
  environment.systemPackages = with pkgs; [
    curl
    wget
    jq
    git
    git-lfs
    ripgrep
    fd
    fzf
    eza
    bat
    htop
    btop
    tmux
    tree
    unzip
    zip
    xz
    openssl
    socat
    netcat-openbsd
    dnsutils
    traceroute
    mtr
    rsync
    neovim
    python3
    age
    sops
    ssh-to-age
    direnv
    tldr
    strace
    sysstat
  ];
}
