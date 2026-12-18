# Monitor fallback layout. Address by description so GPU port renumbering
# (DP-3 vs DP-2 after reboot/cable moves) does not drop the rules.
{...}: {
  wayland.windowManager.hyprland.settings = {
    monitor = [
      {
        output = "desc:ASUSTek COMPUTER INC VG27AQL5A W7LMQS064468";
        mode = "preferred";
        scale = 1;
        position = "0x0";
      }
      {
        output = "desc:Samsung Electric Company LC27G5xT HK2W300032";
        mode = "2560x1440@144";
        scale = 1;
        position = "auto-right";
      }
    ];

    # No workspace_rule entries here any more: workspace-to-monitor assignment
    # belongs to hyprsplit (see hyprsplit.nix). It reserves underlying ids 1-10
    # for Asus and 11-20 for Samsung, so the old named browser/chat workspaces
    # became plain 1 and 2 on Asus.
  };

  # nwg-displays saves to ~/.config/hypr/monitors.lua and triggers a reload.
  # Load it AFTER the fallback monitor rules above so the GUI's layout wins.
  # pcall keeps the declarative rules working until that file exists.
  wayland.windowManager.hyprland.extraConfig = ''
    package.loaded["monitors"] = nil
    pcall(require, "monitors")
  '';
}
