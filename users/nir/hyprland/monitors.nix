# Monitor layout. Desktop: Asus DP-3 left, Samsung HDMI-A-1 right.
{...}: {
  wayland.windowManager.hyprland.settings = {
    monitor = [
      {
        output = "eDP-1";
        mode = "1920x1080@144";
        scale = 1;
        position = "0x0";
      }
      {
        output = "DP-3";
        mode = "preferred";
        scale = 1;
        position = "0x0";
      }
      {
        output = "HDMI-A-1";
        mode = "2560x1440@144";
        scale = 1;
        position = "auto-right";
      }
    ];

    # No workspace_rule entries here any more: workspace-to-monitor assignment
    # belongs to hyprsplit (see hyprsplit.nix). It reserves underlying ids 1-10
    # for eDP-1 and 11-20 for HDMI-A-1, so the old named browser/chat
    # workspaces became plain 1 and 2 on eDP-1.
  };
}
