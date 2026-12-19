{
  pkgs,
  inputs,
  ...
}: {
  environment.systemPackages = with pkgs; [
    # Graphics / GPU
    vulkan-tools
    libva-utils
    lm_sensors
    nvtopPackages.amd
    # nixpkgs rocm-smi does not put libdrm_amdgpu on LD_LIBRARY_PATH, so
    # ctypes cannot load it and card names fail even though sysfs data works.
    (runCommand "rocm-smi-wrapped" {nativeBuildInputs = [makeWrapper];} ''
      mkdir -p $out/bin
      makeWrapper ${rocmPackages.rocm-smi}/bin/rocm-smi $out/bin/rocm-smi \
        --prefix LD_LIBRARY_PATH : ${lib.makeLibraryPath [libdrm]}
    '')
    mesa-demos
    xrandr
    xdotool
    xwininfo

    # Session integration
    libnotify
    xdg-desktop-portal-termfilechooser
    zenity
    trash-cli
    presenterm
    xxhash
    # Clipboard. wl-clipboard provides wl-copy/wl-paste, which nvim uses for
    # the `+` register on Wayland and which scripts (nsxiv, noctalia's
    # clipboardWatchTextCommand) shell out to; wtype is what noctalia uses to
    # synthesise the paste chord for clipboard auto-paste. Neither was
    # installed, which is why copying from a terminal worked but pasting the
    # entry back out of the clipboard panel did not.
    wl-clipboard
    wtype
    # Shells / bars / wallpaper
    inputs.awww.packages.${pkgs.stdenv.hostPlatform.system}.default
    vicinae
    # Monitor layout GUI.
    nwg-displays

    # Dictation
    voxtype
    whisper-cpp

    # Hardware control
    i2c-tools
    ddcutil

    # Cursors
    bibata-cursors-translucent
    bibata-cursors
  ];
}
