# Shared derivations for the modules/selfhost/ generator files.
#
# Deliberately kept outside modules/ so that import-tree does not treat it as a
# NixOS module. Import it as:
#
#   let h = import ../../lib/selfhost.nix {inherit lib config;}; in ...
{
  lib,
  config,
}: let
  inherit (lib) substring toUpper replaceStrings;
  domain = config.my.lan.domain;
in rec {
  inherit domain;

  # Name of the security.acme certificate that Caddy should use for every
  # *.domain vhost. The cert itself is declared in modules/selfhost/acme.nix.
  acmeHost = domain;

  capFirst = s: (substring 0 1 (toUpper s)) + (substring 1 (-1) s);

  displayName = name: svc:
    if svc.dashboard.name != null
    then svc.dashboard.name
    else capFirst name;

  domainOf = svc: "${svc.domain}.${domain}";

  # Where the dashboard should send the browser. Services that are not useful
  # at their root (Kokoro's only UI is under /web/) override this.
  hrefOf = svc:
    if svc.href != null
    then svc.href
    else "https://${domainOf svc}";

  iconOf = svc:
    if svc.dashboard.icon != null
    then svc.dashboard.icon
    else "";
}
