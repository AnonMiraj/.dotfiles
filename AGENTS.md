# AGENTS.md

## Project Overview

NixOS configuration for desktop host `rion` (legacy laptop host `niro`), managed with `flake-parts`, `flake-file`, and `flake-aspects`. The flake is generated from `nix/flake-file.nix`. Modules under `modules/` and `nix/` are auto-imported via `import-tree`. Formatting via `treefmt-nix`.

## Conventions

- **Module Management**: Use `import-tree`. Avoid hardcoding module paths.
- **Flake Inputs**: Define `flake-file.inputs` in `nix/flake-file.nix`.
- **Flake Generation**: Do NOT edit `flake.nix` manually. Run `nix run .#write-flake`.
- **Commit Style**: Conventional commits (`feat:`, `fix:`, `chore:`, `docs:`).

## Available Skills

- **`/skill:flake-aspects`**: Defining/modifying flake aspects and transposition.
- **`/skill:flake-file`**: Managing flake inputs and regenerating `flake.nix`.
- **`/skill:import-tree`**: Directory-tree imports in the `nix/` module tree.
- **`/skill:caveman`**: Terse communication mode (used by default).

## Structure

- **`flake.nix`**: Generated. Do not edit directly.
- **`nix/flake-file.nix`**: Source flake definition and input declarations.
- **`nix/hosts.nix`**: Shared host config builders (`self.lib.configs.*`).
- **`nix/hosts/rion/`**: Host definition for desktop `rion`; **`nix/hosts/niro/`** is the legacy laptop host using `flake.aspects`.
- **`nix/`**: Main module tree auto-imported by `import-tree`.
- **`modules/`**: NixOS modules imported by the host config. Everything here
  except `shared.nix`, `public-services.nix`, and `server/` is desktop-only,
  because `rion` imports the whole tree while `almiraj` imports
  `modules/shared.nix`, `modules/public-services.nix`, plus `modules/server/`.
  - `shared.nix` — genuinely cross-host base (locale, nix settings, docker, ssh)
  - `public-services.nix` — shared public service registry + Glance VPS list
  - `system.nix` — rion host identity, users, networking, hardware, base services
  - `boot.nix` — grub + EFI (rion)
  - `nvidia.nix` — GPU, kernel parameters and PRIME offload (laptop `niro` only; filtered out on `rion`)
  - `desktop.nix` — display server, pipewire, portals, compositors
  - `fonts.nix` — fonts and fontconfig
  - `programs.nix` — `programs.*` blocks (fish, steam, obs-studio, ...)
  - `overlays.nix` — `nixpkgs.overlays` and `permittedInsecurePackages`
  - `packages/` — desktop package lists, one file per concern
  - `backup.nix`, `battery-suspend.nix` — host services
  - `selfhost/` — all exposed services:
    - `options.nix` — `my.*` options (`my.services`, `my.lan`, `my.vps`, `my.caddy`)
    - `metadata.nix` — service data (add a service = add one block)
    - `caddy.nix` — Caddy vhosts
    - `glance.nix` — Glance dashboard (`lab.almiraj.xyz`, 8085): pages Home /
      Media / System / VPS. Bookmarks and monitor icons come from the same
      metadata as the service list; the Beszel / Sonarr / Jellyfin cards are
      third-party templates; no extra service is needed for any of it.
    - `widgets/*.html` — vendored community-widget templates
      (beszel-server-stats, arr-releases, jellyfin-latest, media-server-history,
      glances-stats), each read with `builtins.readFile`. Unpatched upstream
      content except for the notes at the top of the jellyfin ones and
      arr-releases: Jellyfin needs `ApiKey=` (not `api_key=`), and links and
      images must use the Caddy name while the data requests stay on loopback.
    - `beszel.nix` — Beszel agent (host metrics, systemd units, containers)
    - `acme.nix` — Let's Encrypt wildcard cert via Cloudflare DNS-01
    - `config.nix` — Avahi, dnsmasq, `/etc/hosts` split-brain entries
    - `headscale-client.nix` — Tailscale client + `my.lan.subnet` subnet router
    - `audiobook-maker.nix` + `audiobook-maker/` (`app.py`, `index.html`) —
      EPUB → Kokoro TTS, two output modes: `.m4b` with chapter marks published
      into the Audiobookshelf library layout, or a narrated EPUB (EPUB 3 Media
      Overlays, sentence-synced read-along) handed back as a download. The
      second mode shells out to the spantrack checkout at
      `~/Downloads/audiobook/spantrack/.venv/bin/spantrack` (`SPANTRACK_BIN`),
      which is user state, not a Nix package, and it needs the path override
      because that checkout defaults to a `kokoro.niro.lan` URL that does not
      exist here. Subprocesses get ffmpeg prepended to PATH, since systemd's
      PATH has no Nix store entries. Replaced the old `epub_to_audiobook`
      container (see `containers.nix`). NOTE: Nix flakes do not see untracked
      files, so new modules must be `git add`ed before a rebuild picks them up.
    - `containers.nix` — docker containers
    - `services.nix` — NixOS service enablement (Audiobookshelf: `books.<lan>`,
      13378, library `/mnt/media/audiobooks`, series read from folder layout)
    - `suwayomi-server` (in `services.nix`) — manga server running the Mihon
      extensions, `suwayomi.<lan>`, 4567 loopback. Its Local source root is
      `/mnt/media/Manga/Eng` (Local source takes exactly one root, upstream
      issue #877); the Japanese tree is deliberately not served. Downloads
      land in `Manga/Downloads`. Scraped sources are the main point. Pinned
      to 2.4.2366 by an override in `services.nix` because nixpkgs still
      ships 2.1.1867, which cannot read the protobuf Keiyoushi index. See
      Key Fixes.
  - `server/` — VPS-only modules (`my.server.*`), see the VPS notes below
- **`lib/selfhost.nix`**: Shared derivations used by `modules/selfhost/*`
  (`domainOf`, `displayName`, `acmeHost`, ...). Not a module, so `import-tree`
  ignores it; import it explicitly with `import ../../lib/selfhost.nix`.
- **`users/nir/`**: Home-manager configuration (import-tree auto-imports).
  - `pi/default.nix` — pi agent settings, packages, extensions, skills, keybindings
  - `pi-web/default.nix` — PI WEB (`Gang-of-Beads/pi-web`): `programs.pi-web`
    enables the `pi-web-sessiond` + `pi-web` systemd **user** services, so
    `users.users.nir.linger` is what starts them at boot. Sessions come from
    pi's own `~/.pi/agent/sessions`; the `pi-web` metadata block in
    `modules/selfhost/metadata.nix` gives Caddy the `sessions.<my.lan.domain>`
    vhost. The flake input deliberately does not follow our nixpkgs so the
    `gang-of-beads.cachix.org` cache applies (see `nix/flake-file.nix`).
- **`secrets/secrets.yaml`**: Encrypted secrets (sops + SSH key).
- **`.pi/skills/`**: Project-specific agent skills.

## Adding a Service

1. Add metadata block to `modules/selfhost/metadata.nix`:
   ```nix
   myservice = { port = 1234; domain = "sub"; dashboard.icon = "https://..."; };
   # optional: `href = "https://...";` overrides the dashboard link (e.g.
   # Kokoro -> /web/), `dashboard.enable = false;` hides it from the board.
   # An `https://` proxyTarget (Sunshine) gets tls_insecure_skip_verify.
   ```
2. Optionally add NixOS config in `modules/selfhost/services.nix`.
3. Caddy vhost, the DNS-only A record and the Glance status board are all
   auto-generated from that block, so a new service needs no dashboard edit.
   Monitoring needs no per-service entry either: each agent reports the systemd
   unit it runs as.
   The Let's Encrypt wildcard cert covers `*.<my.lan.domain>` automatically.
## Development Workflow

1. Edit module in `nix/`, `modules/`, or `users/nir/`.
2. Add flake inputs in `nix/flake-file.nix` if required.
3. Run `nix run .#write-flake` to regenerate `flake.nix`.
4. Run `nix fmt` before committing.
5. `nix flake check` to verify.
6. Apply with `sudo /run/current-system/sw/bin/nixos-rebuild switch --flake .#rion`.
   Agents can run this unattended: sudoers grants passwordless `NOPASSWD` for
   `/run/current-system/sw/bin/nixos-rebuild` and `/run/current-system/sw/bin/nix`
   only, so use those exact paths with `sudo -n`. Any other `sudo` command
   prompts for a password.

## Key Fixes Made

- **Suwayomi**: three quirks. (1) nixpkgs pins 2.1.1867, which reads only
  `repo/index.min.json`; Keiyoushi now publishes `repo/index.pb` (the old
  file is a two-entry stub), so `services.suwayomi-server.package` is
  overridden to 2.4.2366 in `modules/selfhost/services.nix` — bump version +
  `nix hash file` of the release jar when updating. (2) The module passes
  `-Dsuwayomi.tachidesk.config.server.rootDir` after `-jar`, so the JVM never
  sees it and 2.4 resolves its data dir through XDG; the unit sets
  `XDG_DATA_HOME=/var/lib/suwayomi-server/.local/share` to keep state in the
  module's dataDir instead of `~nir/.local/share/Tachidesk`. (3) 2.4 renamed
  config keys (`extensionRepos` -> `extensionStores`, `basicAuth*` ->
  `authMode`); the module's `settings.server` writes either, but use the new
  names to avoid a migration warning each boot. `kcefEnabled = false` stops a
  243 MB CEF download.

- **sops Secrets**: `.sops.yaml` uses native age key (`age1...`) not `ssh-ed25519` format.
  When re-encrypting, use `sops --encrypt --config .sops.yaml <file>` with the file
  under `secrets/` so creation rules match.
- **Beszel agents**: `services.beszel.agent` needs both `KEY` (hub SSH public key)
  and `TOKEN` (permanent universal token); the agent exits without a key even
  though it registers over the WebSocket. `HUB_URL` must be `hub.almiraj.xyz`
  rather than a Cloudflare-proxied name, see Monitoring (Beszel) below.
- **Pi Extensions**: npm pi packages (telegram, memory, tasks, etc.) listed in `packages` array
  in `users/nir/pi/default.nix` under `home.file.".pi/agent/settings.json"`.
  pi auto-installs them via npm on startup.
- **Brave API key** (pi-web-access): the raw key lives in `secrets/secrets.yaml` as
  `brave-api-key` and is rendered at `/run/secrets/brave-api-key` (not symlinked to
  the config path). `nix/hosts/rion/default.nix` composes it with the non-secret
  pi-web-access settings and renders the result at **two paths on purpose**:
  `~/.pi/web-search.json` and `~/.pi/agent/web-search.json` (`piWebSearchConfig` is
  the single source of truth for both). pi-web-access resolves its config dir from
  `PI_CODING_AGENT_DIR` when set, else `XDG_CONFIG_HOME/pi`, else `~/.pi`; PI WEB's
  `sessiond` always exports `PI_CODING_AGENT_DIR` as the agent dir, and tmux panes
  started under it inherit that, so PI WEB sessions look in `~/.pi/agent` while a
  plain terminal session looks in `~/.pi`. Render both, or half the sessions
  silently lose the key (Brave is skipped when no credential resolves).
  Edit those settings in Nix, not in the secret: `workflow = "none"` never opens
  the curator browser for a search, `autoOpenBrowser = false` stops `/websearch`
  from launching one either, and `summaryModel` names a cheap model for the rare
  explicitly requested summary.
- **Split-brain DNS / ACME**: `my.lan.domain` (`lab.almiraj.xyz`) is served on the
  LAN by dnsmasq and publicly only for the DNS-01 TXT challenge. Caddy uses the
  wildcard cert from `modules/selfhost/acme.nix`. The Cloudflare token lives in
  `secrets/secrets.yaml` as `cloudflare-dns-api-token` (Zone:DNS:Edit on
  `almiraj.xyz`). Replace the placeholder before rebuilding.

## Monitoring (Beszel)
- Hub: `services.beszel.hub` on the VPS (`modules/server/beszel.nix`), PocketBase at
  `127.0.0.1:8090`, reachable at `status.almiraj.xyz`, `beszel.almiraj.xyz` and
  `hub.almiraj.xyz`. All three are **DNS-only** records managed by dnscontrol
  (`modules/selfhost/dnscontrol.nix`) with a 60s TTL, pointing straight at the
  VPS.
- Agents: one per host — `modules/server/beszel.nix` (VPS, loopback) and
  `modules/selfhost/beszel.nix` (rion, dials out to `https://hub.almiraj.xyz`).
  They report host metrics, Docker container stats and systemd unit state
  (including `failed`) via D-Bus. No inbound port is opened on rion, and no
  timer pushes anything, so a broken VPS path cannot stall a rebuild.
- The hub names are DNS-only because the Cloudflare-proxied `*.almiraj.xyz`
  names resolve to CF edges (`188.114.96.6/97.6`) that the home ISP path
  blackholes: proxied names do not load in a browser and agents cannot
  connect (the same path broke gatus pushes).
- Hub SSH key: `ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAICfzry/LKgwtpHR1aS7QMKV82KiHZuNuepQYXJT8pvP3`
  is pinned in both agent modules (`KEY`). It is generated on first hub start
  and lives in the hub data dir, which `modules/backup.nix` copies.
- Secrets: `secrets/vps.yaml` holds `beszel-user-email` / `beszel-user-password`
  (they seed the first hub user on an empty DB) and `beszel-agent-token`;
  `secrets/secrets.yaml` holds the same agent token for rion.
- **The universal token must be permanent.** Enable it with
  `GET /api/beszel/universal-token?enable=1&permanent=1` (Bearer user token from
  `/api/collections/users/auth-with-password`). A non-permanent token expires an
  hour after each hub start, which silently drops every agent.
- **Alert rules, the Telegram notification URL and system names are hub state**
  (PocketBase), not Nix. Back up `/var/lib/beszel-hub`; losing it means
  re-adding systems and alerts by hand.
- Notifications: the Shoutrrr URL lives in `user_settings.settings.webhooks`, a
  **list** (`["telegram://<bot-token>@telegram?chats=<chat-id>"]`), per
  `internal/alerts/alerts.go` `UserNotificationSettings`. A key named
  `notifications` is read by nothing — Discord/Gotify/ntfy/Telegram both go in
  `webhooks`. Bot token + chat id are in `secrets/vps.yaml` as
  `beszel-telegram-token` / `beszel-telegram-chat-id` (bot `@Ezzvpskun_bot`).
- **Alerts only use the full Shoutrrr sender when the alert owner's role is
  `admin`.** `SendAlert` otherwise falls back to a restricted
  `sendPublicNotification`. The initial user created by `USER_EMAIL`/
  `USER_PASSWORD` is both a hub user and a PocketBase superuser, so fix the role
  with `PATCH /api/collections/users/records/<id>` and
  `Authorization: <superuser token>` from
  `/api/collections/_superusers/auth-with-password`.
- `POST /api/beszel/test-notification` with body `{"url": "<shoutrrr url>"}`
  proves transport only: it bypasses both the `webhooks` lookup and the role
  gate, so a passing test does **not** mean alerts will be delivered.
- Alert rules created per system (6 each): `SystemdFailed`, `Status`,
  `ContainerHealth`, CPU >85% for 5m, Memory >90% for 5m, Disk >90%. Full select
  list also allows Temperature, Bandwidth, GPU, LoadAvg 1/5/15, Battery,
  CPUIOWait, CPUSteal, NetworkMonitorLoss. Tune thresholds in the UI (they are
  hub DB rows in the `alerts` collection: `user`, `system`, `name`, `value`, `min`).
- Adding a service needs no monitoring wiring: the agent picks up the systemd
  unit it runs as. Use `SERVICE_PATTERNS` on an agent to narrow what it reports.

## Headscale (tailnet)

- Control server: `https://headscale.almiraj.xyz` (VPS, `modules/server/headscale.nix`).
- Home node: `rion` (`modules/selfhost/headscale-client.nix`) advertises `my.lan.subnet`.
- Preauth key: `secrets/secrets.yaml` as `headscale-auth-key`. It has a limited
  lifetime (24h in the example); the registered node itself does not expire.
  Rotate by generating a new key and updating sops before it is needed again.
- Headscale pushes split DNS `my.lan.domain -> my.lan.address`.
- FRP and the VPS `home` SSH hop were removed; tailnet access replaces them.
- Cloudflare DNS-only A records for every Niro Caddy vhost name
  (`*.lab.almiraj.xyz`) point to `192.168.1.6`, so phone browsers that use
  public/DoH DNS still reach Niro on the home LAN. Without Tailscale off-LAN
  those names resolve to a private IP and time out, which is intended.
  Synced by dnscontrol (`modules/selfhost/dnscontrol.nix`) on every rebuild;
  the record list comes from the Niro Caddy vhosts and NO_PURGE leaves
  every other record alone. Preview with `just dns-preview`.
- NO_PURGE means a *removed* vhost leaves its A record behind (that is how
  `home.lab.almiraj.xyz`, `piweb.` and `status.lab.almiraj.xyz` outlived their
  services). Delete those by hand in Cloudflare when a vhost goes away.
- ACL policy: `modules/server/headscale.nix` writes
  `/etc/headscale/policy.hujson` (grants: own devices plus
  `my.lan.subnet` on 22/53/80/443/ICMP). Reload with
  `sudo systemctl reload headscale`; the unit restarts when the file changes.
- Embedded DERP is enabled on the VPS (region 999, STUN UDP 3478); TLS is
  terminated by Caddy on 443.
- VPS CLI: `sudo headscale users list`, `nodes list`, `nodes list-routes`,
  `nodes approve-routes -i 1 -r 192.168.1.0/24`.
- New key: `sudo headscale preauthkeys create --user 1 --reusable --expiration 24h`.
- Android: Tailscale -> alternate server `https://headscale.almiraj.xyz`, then
  use an auth key or web login + `headscale auth register --auth-id <id> --user anonmiraj`.


## VPS (almiraj) two-host notes

- Access: `ssh admin@152.53.81.54` (passwordless sudo; desktop key `~/.ssh/id_ed25519`).
  `root` is locked.
- VPS services live in `modules/server/` (`my.server.<x>.enable`), enable in
  `nix/hosts/almiraj/default.nix`. `rion` excludes that dir at import.
- Secrets for the VPS are in `secrets/vps.yaml` (sops, age = box host key + desktop key).
- Deploy recipe + what's running: see README.md and `../Documents/servernetcup/todo.txt`.
- Off-box backup: `modules/backup.nix` on `rion` pulls VPS data
  (`/etc/nixos`, 3x-ui, caddy, headscale, beszel) to `/mnt/media/backups/almiraj` daily.

- VPN egress: netcup's IP (`152.53.81.54`) is a datacenter ASN, so
  Cloudflare challenges every site reached through the VPN. The panel's Xray
  config (`xrayTemplateConfig` row in `/var/lib/3x-ui/db/x-ui.db`, **not**
  Nix) has a `warp` WireGuard outbound, `routing.domainStrategy =
  "IPOnDemand"`, and rules in this order: api, block `geoip:private`, block
  bittorrent, `ip: ["geoip:cloudflare"]` → `warp`, then a `geosite:`
  fallback list → `warp` (`openai`, `anthropic`, `perplexity`,
  `google-gemini`, `twitter`, `reddit`, `discord`, `cloudflare`, `patreon`,
  `medium`, `shopify`, `github`, `stackexchange`). The IP rule catches **every**
  CF-proxied site, listed or not; anything not resolving to a Cloudflare IP
  stays on `direct` (the VPS IP), so non-CF sites, streaming and
  picky services keep the datacenter IP.
  Because IPOnDemand makes Xray resolve names for the IP rule, a CF-proxied
  site whose DNS answer is a non-CF IP still goes direct; that is what the
  geosite fallback list is for. Add direct overrides *above* the CF rule
  (panel → Xray → Routing) when WARP breaks a site.
  Keys came from `wgcf register --accept-tos && wgcf generate` and are
  archived at `/var/lib/3x-ui/warp-account.toml` (plus `warp-profile.conf`);
  pre-change DB backups: `x-ui.db.bak-2026-11-02`, `x-ui.db.bak-cfip`.
  Verify egress through the VPN: `https://www.chess.com/cdn-cgi/trace` must
  report a Cloudflare IP while `https://ipinfo.io/ip` must report the VPS IP.
  Refreshing the WARP account (`wgcf update` / `generate`) means rewriting
  the `warp` outbound in the panel config.

