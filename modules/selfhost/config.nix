# Local name resolution for the split-brain LAN zone: Avahi, dnsmasq, /etc/hosts.
{
  config,
  lib,
  ...
}: let
  h = import ../../lib/selfhost.nix {inherit lib config;};
  inherit (lib) mapAttrsToList;
  inherit (h) domain domainOf;
in {
  networking.firewall.allowedTCPPorts = [80 443 8096];
  # DNS (53) is not global: only the home subnet and the tailnet may
  # query dnsmasq, so a foreign Wi-Fi cannot use this box as a resolver.
  #
  # This must be extraCommands, not extraInputRules: the latter is declared by
  # the nftables backend only and is silently ignored with the iptables backend
  # this host runs, so the scoping above had no effect at all.
  networking.firewall.extraCommands = ''
    iptables -A nixos-fw -s ${config.my.lan.subnet} -p udp --dport 53 -j nixos-fw-accept
    iptables -A nixos-fw -s ${config.my.lan.subnet} -p tcp --dport 53 -j nixos-fw-accept
    iptables -A nixos-fw -i tailscale0 -p udp --dport 53 -j nixos-fw-accept
    iptables -A nixos-fw -i tailscale0 -p tcp --dport 53 -j nixos-fw-accept
  '';

  services.avahi = {
    enable = true;
    nssmdns4 = true;
    publish.enable = true;
    publish.addresses = true;
    publish.workstation = true;
  };

  services.dnsmasq = {
    enable = true;
    settings = {
      domain = domain;
      local = "/${domain}/";
      address = [
        "/${domain}/${config.my.lan.address}"
      ];
      # Do not let /etc/hosts influence dnsmasq answers. The local 127.0.0.1
      # entries below are for the desktop host itself; LAN clients must get the address=
      # answer (192.168.1.6), not loopback.
      no-hosts = true;
      # DNS-01 lives under the same zone, so dnsmasq would otherwise answer
      # the ACME challenge lookups itself (NXDOMAIN). Forward just that
      # name to public resolvers so lego can see the TXT record it created.
      server = [
        "/_acme-challenge.${domain}/1.1.1.1"
        "/_acme-challenge.${domain}/8.8.8.8"
      ];
      # Bind only to loopback, the LAN interfaces and the tailnet, not
      # 0.0.0.0:53.
      #
      # `tailscale0` is required for the Headscale split DNS: dnsmasq drops
      # UDP queries that arrive on an interface it is not configured for
      # (it matches the *arriving* interface name; only bind-dynamic alias
      # labels get the address fallback). Tunnel queries for 192.168.1.6
      # arrive on tailscale0, so without it every tailnet device resolves
      # *.${domain} through a resolver that never answers (TCP still works,
      # UDP times out, which is what breaks browsers).
      interface =
        [
          "lo"
          "tailscale0"
        ]
        ++ config.my.lan.interfaces;
      # bind-dynamic (not bind-interfaces): tolerates the iface not
      # existing yet at boot (eth0 → enp43s0 udev rename race) and
      # tracks address changes via netlink. bind-interfaces crashes
      # with "unknown interface" and hits start-limit-hit.
      bind-dynamic = true;
    };
  };

  # Best effort: start after the network is up, but don't hard-depend
  # on it — network-online.target can fire before the wired iface is
  # renamed/configured, which bind-dynamic now tolerates anyway.
  systemd.services.dnsmasq = {
    after = ["network-online.target"];
    wants = ["network-online.target"];
  };

  # Local-only loopback entries for the desktop host; dnsmasq ignores /etc/hosts
  # (no-hosts) and serves the address= answer above to everyone else.
  networking.hosts."127.0.0.1" =
    (mapAttrsToList (_: svc: domainOf svc) config.my.services)
    ++ (builtins.attrNames config.my.caddy.extraVhosts);
}
