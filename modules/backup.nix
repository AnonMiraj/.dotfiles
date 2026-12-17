{
  config,
  lib,
  pkgs,
  ...
}: let
  vps = "admin@${config.my.vps.address}";
  dest = "/mnt/media/backups/almiraj";
  sshOpts = [
    "-o"
    "BatchMode=yes"
    "-o"
    "StrictHostKeyChecking=accept-new"
    "-o"
    "UserKnownHostsFile=/etc/ssh/ssh_known_hosts"
    "-o"
    "GlobalKnownHostsFile=/dev/null"
    "-i"
    "/home/nir/.ssh/id_ed25519"
  ];

  script = pkgs.writeShellScriptBin "almiraj-vps-backup" ''
    set -euo pipefail

    # (dest src) pairs — trailing source slash copies contents not the dir
    # Beszel hub state (PocketBase: systems, alert rules, notification URLs) is
    # not declarative — losing it means re-adding every system by hand.
    # Scribe sites: the waitlist sign-ups and Scribe Cloud's SQLite/runtime
    # state are written by the containers, so only here can they be recovered.
    targets="nixos:/etc/nixos 3x-ui:/var/lib/3x-ui caddy:/var/lib/caddy headscale:/var/lib/headscale beszel:/var/lib/beszel-hub scribe:/var/lib/scribe-site scribe-cloud:/var/lib/scribe-cloud"

    for t in $targets; do
      name="''${t%%:*}"
      src="''${t#*:}"
      mkdir -p "${dest}/$name"
      echo "== backing up $name ($src)"
      rsync \
        -az --delete --timeout=300 \
        --rsync-path='sudo rsync' \
        -e "ssh ${builtins.concatStringsSep " " sshOpts}" \
        "${vps}:$src/" "${dest}/$name/"
    done
  '';
in {
  # Pin the VPS host key declaratively so a rotated host key on the box
  # cannot leave the backup service failing root's stale known_hosts.
  programs.ssh.knownHosts.almiraj = {
    hostNames = ["152.53.81.54"];
    publicKey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIFsFucXWaoprZgVs0ACu12SlmrUzsaJXpLFZg8BgYIfH";
  };
  # Off-box backup: pull critical almiraj VPS data to rion /mnt/media.
  # This module is imported by the desktop host only (VPS imports just
  # shared.nix + modules/server/*), so it runs on the desktop pulling FROM the box.

  systemd.services.almiraj-vps-backup = {
    description = "Off-box rsync backup of almiraj VPS to /mnt/media";
    requires = ["network-online.target"];
    after = ["network-online.target"];
    unitConfig.RequiresMountsFor = "/mnt/media";
    path = [pkgs.rsync pkgs.openssh];
    serviceConfig = {
      Type = "oneshot";
      ConditionPathIsMountPoint = "/mnt/media";
      ExecStart = "${script}/bin/almiraj-vps-backup";
    };
  };

  systemd.timers.almiraj-vps-backup = {
    description = "Daily almiraj VPS backup";
    wantedBy = ["timers.target"];
    timerConfig = {
      OnCalendar = "daily";
      Persistent = true; # catch up after downtime (desktop sleeps/off)
    };
  };
}
