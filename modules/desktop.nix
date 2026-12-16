{
  config,
  pkgs,
  ...
}: {
  # X11
  services.xserver.enable = true;
  services.xserver.xkb = {
    layout = "us";
    variant = "";
  };

  # Sound (PipeWire)
  services.pulseaudio.enable = false;
  security.rtkit.enable = true;
  services.pipewire = {
    enable = true;
    alsa.enable = true;
    alsa.support32Bit = true;
    pulse.enable = true;
  };

  programs.hyprland = {
    enable = true;
    # No UWSM: Hyprland >= 0.5x starts hyprland-session.target and
    # graphical-session.target natively, and the wiki now says to drop
    # manual systemctl target juggling. noctalia (WantedBy=
    # graphical-session.target) therefore starts on its own.
  };

  # Dictation is configured in users/nir/hyprwhspr.nix.

  # Graphics
  hardware.graphics = {
    enable = true;
    enable32Bit = true;
  };

  # Portals
  # Hyprland ships its own portal, so xdg-desktop-portal-wlr is not needed
  # (the NixOS module also sets enableWlrPortal = false).
  xdg.portal = {
    enable = true;
    extraPortals = with pkgs; [
      xdg-desktop-portal-gnome
      xdg-desktop-portal-gtk
      xdg-desktop-portal-termfilechooser
    ];
    config.hyprland = {
      default = pkgs.lib.mkForce ["gtk" "hyprland" "*"];
      "org.freedesktop.impl.portal.ScreenCast" = pkgs.lib.mkForce ["hyprland"];
      "org.freedesktop.impl.portal.Screenshot" = pkgs.lib.mkForce ["hyprland"];
      "org.freedesktop.impl.portal.FileChooser" = pkgs.lib.mkForce ["termfilechooser"];
    };
    config.common = {
      default = ["*"];
      "org.freedesktop.impl.portal.FileChooser" = ["termfilechooser"];
    };
  };
}
