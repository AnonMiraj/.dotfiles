{pkgs, ...}: {
  # Japanese input via fcitx5 + Mozc. fcitx5 does not touch XKB layouts: the
  # per-window layout daemon in users/nir/user-services.nix owns us/ara, and
  # Mozc is typed in romaji on the plain `us` layout.
  i18n.inputMethod = {
    enable = true;
    type = "fcitx5";
    fcitx5 = {
      addons = with pkgs; [
        fcitx5-mozc
        fcitx5-gtk
      ];
      # Seeded profile: `us` keyboard plus Mozc in one group. Written to
      # /etc/xdg/fcitx5/profile, so a profile saved from fcitx5-configtool in
      # ~/.config/fcitx5 still overrides it per user.
      settings.inputMethod = {
        GroupOrder."0" = "Default";
        "Groups/0" = {
          Name = "Default";
          "Default Layout" = "us";
          DefaultIM = "keyboard-us";
        };
        "Groups/0/Items/0".Name = "keyboard-us";
        "Groups/0/Items/1".Name = "mozc";
      };
    };
  };

  # fcitx5 ships SVG themes and the add-on list is rendered with librsvg.
  programs.gdk-pixbuf.modulePackages = [pkgs.librsvg];
}
