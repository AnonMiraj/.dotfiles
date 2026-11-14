{pkgs, ...}: {
  environment.systemPackages = with pkgs; [
    faugus-launcher
    lutris
    mangohud
    umu-launcher
    protonup-rs
    wine
    steam
  ];
}
