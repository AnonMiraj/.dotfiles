# Scrollable workspace overview for Hyprland, "just like niri".
#
# Not in nixpkgs, so it is built from source here. The important property:
# `mkHyprlandPlugin` is handed this repo's `pkgs.hyprland`, i.e. the exact
# Hyprland the session runs (0.57). Plugins declare
# `PLUGIN_API_VERSION() { return HYPRLAND_API_VERSION; }` and Hyprland verifies it
# on load, so building against a mismatched Hyprland is a build failure rather
# than a compositor crash. Upstream's own hyprpm pins (v0.55.4 and earlier) are
# older than Hyprland 0.57, so this build is the real compatibility check.
#
# Upstream flake.nix is the reference for these phases; the Makefile does not use
# CMake and does not install anything itself, hence the hand-written installPhase.
{
  lib,
  fetchFromGitHub,
  lua5_4,
  mkHyprlandPlugin,
}: let
  version = "unstable-2026-11-05";
in
  mkHyprlandPlugin {
    pluginName = "scrolloverview";
    inherit version;

    src = fetchFromGitHub {
      owner = "yayuuu";
      repo = "hyprland-scroll-overview";
      rev = "3eb62e3e0093d54cbdcf4f58c831b5b53b3b1ff2";
      hash = "sha256-0mBYt+dkLeXonsVLKs8mfsNbMQ1Zqvzf0r8VOteXni4=";
    };

    # The plugin links against Lua 5.4 to register hl.plugin.scrolloverview.*
    buildInputs = [lua5_4];

    # TEMPORARY: Hyprland 0.57.2 crashes in ScrollOverview's renderTexture hook.
    # Re-test after the next system/Hyprland update; remove patch if no longer needed.
    patches = [./hyprland-0.57-render-texture-crash.patch];
    enableParallelBuilding = true;
    dontUseCmakeConfigure = true;

    buildPhase = ''
      runHook preBuild
      export SCROLLOVERVIEW_BUILD_VERSION="${version}"
      make all
      runHook postBuild
    '';

    installPhase = ''
      runHook preInstall
      mkdir -p "$out/lib"
      mv scrolloverview.so "$out/lib/libscrolloverview.so"
      runHook postInstall
    '';

    meta = {
      description = "Scrollable workspace overview plugin for Hyprland";
      homepage = "https://github.com/yayuuu/hyprland-scroll-overview";
      license = lib.licenses.bsd3;
      platforms = lib.platforms.linux;
    };
  }
