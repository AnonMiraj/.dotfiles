{
  config,
  pkgs,
  lib,
  inputs,
  ...
}: {
  home.username = "nir";
  home.homeDirectory = "/home/nir";
  home.stateVersion = "25.11";

  programs.home-manager.enable = true;

  home.packages = [pkgs.codex];

  programs.zen-browser = {
    enable = true;
    setAsDefaultBrowser = true;
  };

  programs.noctalia = {
    enable = true;
    systemd.enable = true;
    settings = {
      theme = {
        mode = "dark";
        source = "builtin";
        builtin = "Catppuccin";
      };

      # Clipboard panel: `auto` makes selecting a history entry paste it into
      # the previously focused window (text via Ctrl+Shift+V, images via
      # Ctrl+V). That path needs `wtype` on PATH - see modules/packages/desktop.nix.
      shell = {
        clipboard_enabled = true;
        clipboard_auto_paste = "auto";
        clipboard_keep_from_closed_apps = true;
      };
    };
  };

  # Lock once per graphical session start. Noctalia's `started` hook would
  # lock again whenever the shell itself restarts.
  systemd.user.services.noctalia-startup-lock = {
    Unit = {
      Description = "Lock Noctalia session on graphical session start";
      PartOf = ["graphical-session.target"];
      After = ["noctalia.service"];
    };
    Service = {
      Type = "oneshot";
      RemainAfterExit = true;
      ExecStart = "${lib.getExe config.programs.noctalia.package} msg session lock";
    };
    Install.WantedBy = ["graphical-session.target"];
  };

  # Regenerate age key from SSH: ssh-to-age -private-key -i ~/.ssh/id_ed25519 > ~/.age/key.txt
  home.sessionVariables = {
    GTK_USE_PORTAL = "1";
    GDK_DEBUG = "portals";
    SOPS_AGE_KEY_FILE = "$HOME/.age/key.txt";
    EDITOR = "nvim";
    VISUAL = "nvim";
    TERMINAL = "kitty";
    LANG = "en_US.UTF-8";
  };

  xdg.mimeApps = {
    enable = true;
    defaultApplications = {
      "image/png" = ["nsxiv.desktop"];
      "image/jpeg" = ["nsxiv.desktop"];
      "image/gif" = ["nsxiv.desktop"];
      "image/webp" = ["nsxiv.desktop"];
      "image/bmp" = ["nsxiv.desktop"];
      "image/tiff" = ["nsxiv.desktop"];
      "image/svg+xml" = ["nsxiv.desktop"];
      "image/x-icon" = ["nsxiv.desktop"];
      "application/pdf" = ["org.pwmt.zathura-pdf-mupdf.desktop" "org.pwmt.zathura.desktop"];
      "application/epub+zip" = ["org.pwmt.zathura.desktop" "readest.desktop"];
      "video/mp4" = ["mpv.desktop"];
      "video/mkv" = ["mpv.desktop"];
      "video/webm" = ["mpv.desktop"];
      "video/x-matroska" = ["mpv.desktop"];
      "audio/mpeg" = ["mpv.desktop"];
      "audio/flac" = ["mpv.desktop"];
      "audio/ogg" = ["mpv.desktop"];
      "audio/wav" = ["mpv.desktop"];
    };
  };

  xdg.configFile."xdg-desktop-portal-termfilechooser/config".text = let
    wrapper =
      pkgs.runCommand "yazi-wrapper.sh"
      {
        nativeBuildInputs = [pkgs.makeWrapper];
        script = "${pkgs.xdg-desktop-portal-termfilechooser}/share/xdg-desktop-portal-termfilechooser/yazi-wrapper.sh";
      } ''
        makeWrapper $script $out/wrapper \
          --prefix PATH : ${pkgs.lib.makeBinPath [pkgs.kitty pkgs.yazi pkgs.coreutils pkgs.gnused pkgs.bash]} \
          --set TERMCMD "${pkgs.kitty}/bin/kitty --class=file_chooser"
      '';
  in ''
    [filechooser]
    cmd=${wrapper}/wrapper
    default_dir=$HOME
    open_mode = suggested
    save_mode = last
  '';

  imports = [
    inputs.zen-browser.homeModules.beta
    inputs.nvf.homeManagerModules.default
    (inputs.import-tree.filterNot (
        path: let
          p = toString path;
        in
          lib.hasSuffix "home.nix" p
          || lib.hasInfix "/hyprland/" p
      )
      ./.)
    ./hyprland
  ];

  # Jellyfin MPV Shim
  services.jellyfin-mpv-shim = {
    enable = true;
    settings = {
      auto_play = true;
    };
  };
}
