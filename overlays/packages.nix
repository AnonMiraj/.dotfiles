# Package overrides for this host.
final: prev: {
  # These test suites fail in the sandbox (no network); the packages themselves
  # are fine.
  fish = prev.fish.overrideAttrs (_: {doCheck = false;});
  kitty = prev.kitty.overrideAttrs (_: {
    doCheck = false;
    doInstallCheck = false;
  });

  # New cargo setup hook forces system libraries; hyprwhspr-rs's onig_sys
  # dependency needs oniguruma or its build script aborts.
  hyprwhspr-rs = prev.hyprwhspr-rs.overrideAttrs (old: {
    buildInputs = (old.buildInputs or []) ++ [prev.oniguruma];
  });

  # umu-run/Proton's pressure-vessel drops LD_LIBRARY_PATH, so gamemodeauto
  # cannot dlopen its sibling libgamemode.so even though gamemoderun set it.
  # Bake the lib output directory into gamemodeauto's RUNPATH.
  #
  # 1.8.2 also aborts in its destructor when the session-bus fd is gone:
  # dbus_connection_send_with_reply() can return TRUE with a NULL pending
  # call, then dbus_pending_call_block(NULL) asserts. Backport the guard.
  gamemode = prev.gamemode.overrideAttrs (old: {
    patches = (old.patches or []) ++ [./gamemode-dbus-null.patch];
    postFixup =
      (old.postFixup or "")
      + ''
        patchelf --set-rpath "$lib/lib:$(patchelf --print-rpath "$lib/lib/libgamemodeauto.so.0.0.0")" \
          "$lib/lib/libgamemodeauto.so.0.0.0"
      '';
  });
}
