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
}
