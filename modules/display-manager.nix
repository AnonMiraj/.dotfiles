{
  config,
  lib,
  pkgs,
  ...
}: let
  # Hyprland needs these in the environment; with a direct greetd session
  # there is no greeter to pass `--env` flags on our behalf.
  sessionEnv = {
    XDG_SESSION_TYPE = "wayland";
    XDG_CURRENT_DESKTOP = "Hyprland";
    XDG_SESSION_DESKTOP = "Hyprland";
    DESKTOP_SESSION = "Hyprland";
  };
  sessionCommand = lib.concatStringsSep " " (
    [(lib.getExe' pkgs.coreutils "env")]
    ++ lib.mapAttrsToList (name: value: "${name}=${value}") sessionEnv
    ++ [(lib.getExe' config.programs.hyprland.package "start-hyprland")]
  );
  session = {
    user = "nir";
    command = sessionCommand;
  };
in {
  # Display manager: greetd autologin straight into Hyprland. No greeter:
  # Noctalia's startup-lock service locks the session once IPC is ready, so
  # unlock happens through Noctalia's lock screen instead of a password prompt.
  services.greetd = {
    enable = true;
    settings = {
      initial_session = session;
      default_session = session;
    };
  };
}
