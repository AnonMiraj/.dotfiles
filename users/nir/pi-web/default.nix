# PI WEB — pi sessions in a browser, kept alive by its own session daemon.
#
# The upstream flake (`Gang-of-Beads/pi-web`, the actively maintained fork of
# jmfederico/pi-web) ships a Home Manager module, so the two services are
# declarative: `pi-web-sessiond` owns the long-lived `pi --mode rpc` sessions,
# `pi-web` serves the UI/API, and its package also puts `pi-web`,
# `pi-web-server` and `pi-web-sessiond` on PATH.
#
# The session daemon reads pi's own session directory (`~/.pi/agent/sessions`),
# so sessions started in a terminal show up in the browser and vice versa —
# there is no second session store. Caddy fronts it on
# `sessions.<my.lan.domain>` via the `pi-web` block in
# modules/selfhost/metadata.nix; Caddy's `reverse_proxy` handles the WebSocket
# upgrade the UI needs.
{
  inputs,
  pkgs,
  ...
}: {
  imports = [inputs.pi-web.homeManagerModules.default];

  programs.pi-web = {
    enable = true;
    # `inputs.pi-web` deliberately does not follow our nixpkgs: the flake's own
    # nixpkgs is what its Cachix cache holds, and following would force a local
    # build of the node-pty native module.
    package = inputs.pi-web.packages.${pkgs.stdenv.hostPlatform.system}.pi-web;
    # `settings` stays unset, so Home Manager leaves
    # `~/.config/pi-web/config.json` writable for the Settings UI. Defaults are
    # already what the Caddy vhost expects (host 127.0.0.1, port 8504).
  };
}
