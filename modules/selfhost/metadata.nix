# Service metadata template:
# servicename = {
#   port = 1234;                        # required — local port
#   domain = "sub";                     # required — subdomain.lab.almiraj.xyz
#   proxyTarget = "localhost:1234";     # optional — override proxy target
#   href = "https://...";               # optional — override dashboard link
#   dashboard.name = "My Service";       # optional — display name (default: capitalized attr name)
#   dashboard.icon = "https://...";      # optional — icon URL
# };
{...}: {
  my.services = {
    ssh = {
      port = 22;
      domain = "ssh";
      dashboard.enable = false;
    };
    jellyfin = {
      port = 8096;
      domain = "fin";
      dashboard.icon = "https://cdn.jsdelivr.net/gh/walkxcode/dashboard-icons@main/png/jellyfin.png";
    };
    audiobookshelf = {
      port = 13378;
      domain = "books";
      dashboard.name = "Audiobookshelf";
      dashboard.icon = "https://cdn.jsdelivr.net/gh/walkxcode/dashboard-icons@main/png/audiobookshelf.png";
    };
    audiobook-maker = {
      port = 7860;
      domain = "make";
      dashboard.name = "Audiobook Maker";
      dashboard.icon = "https://cdn.jsdelivr.net/npm/@mdi/svg@latest/svg/book-plus.svg";
    };
    sunshine = {
      port = 47990;
      domain = "sunshine";
      # Sunshine's config UI only exists over HTTPS with a self-signed cert.
      proxyTarget = "https://127.0.0.1:47990";
      dashboard.icon = "https://cdn.jsdelivr.net/gh/walkxcode/dashboard-icons@main/png/sunshine.png";
    };
    paseo = {
      port = 6767;
      domain = "paseo";
      dashboard.icon = "https://cdn.jsdelivr.net/gh/walkxcode/dashboard-icons@main/png/code-server.png";
    };
    transmission = {
      port = 9091;
      domain = "torr";
      dashboard.icon = "https://cdn.jsdelivr.net/gh/walkxcode/dashboard-icons@main/png/transmission.png";
    };
    sonarr = {
      port = 8989;
      domain = "sonarr";
      dashboard.icon = "https://cdn.jsdelivr.net/gh/walkxcode/dashboard-icons@main/png/sonarr.png";
    };
    flaresolverr = {
      port = 8191;
      domain = "flare";
      dashboard.name = "FlareSolverr";
      dashboard.icon = "https://cdn.jsdelivr.net/gh/walkxcode/dashboard-icons@main/png/flaresolverr.png";
    };
    prowlarr = {
      port = 9696;
      domain = "prowlarr";
      dashboard.icon = "https://cdn.jsdelivr.net/gh/walkxcode/dashboard-icons@main/png/prowlarr.png";
    };
    bazarr = {
      port = 6768;
      domain = "subs";
      dashboard.icon = "https://cdn.jsdelivr.net/gh/walkxcode/dashboard-icons@main/png/bazarr.png";
    };
    dufs = {
      port = 3930;
      domain = "files";
      dashboard.name = "File Server";
      dashboard.icon = "https://cdn.jsdelivr.net/gh/walkxcode/dashboard-icons@main/png/dufs.png";
    };
    glances = {
      port = 3001;
      domain = "sys";
      dashboard.name = "System Monitor";
      dashboard.icon = "https://cdn.jsdelivr.net/gh/walkxcode/dashboard-icons@main/png/glances.png";
    };
    kokoro = {
      port = 8880;
      domain = "kokoro";
      dashboard.name = "Kokoro TTS";
      dashboard.icon = "https://cdn.jsdelivr.net/npm/@mdi/svg@latest/svg/microphone.svg";
      # FastAPI root is a 404; the UI lives under /web/.
      href = "https://kokoro.lab.almiraj.xyz/web/";
    };
    readest = {
      port = 3000;
      proxyTarget = "127.0.0.2:3000";
      domain = "readest";
      dashboard.name = "Readest";
      dashboard.icon = "https://cdn.jsdelivr.net/npm/@mdi/svg@latest/svg/book-open-page-variant.svg";
    };
    readest-api = {
      port = 8000;
      domain = "readest-api";
      dashboard.enable = false;
    };
    readest-s3 = {
      port = 9000;
      domain = "readest-s3";
      dashboard.enable = false;
    };
    glance = {
      port = 8085;
      domain = "glance";
      # The dashboard itself is kept out of the status board but still gets
      # its Caddy vhost and DNS record.
      dashboard.enable = false;
    };
    aria = {
      port = 6800;
      domain = "aria";
      dashboard.name = "Aria2";
      dashboard.icon = "https://cdn.jsdelivr.net/gh/walkxcode/dashboard-icons@main/png/ariang.png";
    };

    vaultwarden = {
      port = 8222;
      domain = "vault";
      dashboard.name = "Vaultwarden";
      dashboard.icon = "https://cdn.jsdelivr.net/gh/walkxcode/dashboard-icons@main/png/vaultwarden.png";
    };

    meme-search = {
      port = 4010;
      domain = "memes";
      dashboard.name = "Meme Search";
      dashboard.icon = "https://cdn.jsdelivr.net/npm/@mdi/svg@latest/svg/image-search-outline.svg";
    };

    manga = {
      port = 8088;
      domain = "manga";
      dashboard.name = "Manga";
      dashboard.icon = "";
      dashboard.enable = false;
    };

    pi-web = {
      port = 8504;
      domain = "sessions";
      dashboard.name = "Pi Web";
      dashboard.icon = "https://sessions.lab.almiraj.xyz/favicon.svg";
    };

    suwayomi = {
      port = 4567;
      domain = "suwayomi";
      dashboard.name = "Suwayomi";
      dashboard.icon = "https://cdn.jsdelivr.net/gh/walkxcode/dashboard-icons@main/png/suwayomi.png";
    };
  };
}
