# Service metadata template:
# servicename = {
#   port = 1234;                        # required — local port
#   domain = "sub";                     # required — subdomain.lab.almiraj.xyz
#   proxyTarget = "localhost:1234";     # optional — override proxy target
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
    };
    glance = {
      port = 8085;
      domain = "glance";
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
      port = 3000;
      domain = "memes";
      dashboard.name = "Meme Search";
      dashboard.icon = "https://cdn.jsdelivr.net/npm/@mdi/svg@latest/svg/image-search-outline.svg";
    };

    manga = {
      port = 8088;
      domain = "manga";
      dashboard.name = "Manga";
      dashboard.icon = "";
    };

    pi-web = {
      port = 8504;
      domain = "sessions";
      dashboard.name = "Pi Web";
      dashboard.icon = "https://cdn.jsdelivr.net/gh/walkxcode/dashboard-icons@main/png/pi.png";
    };
  };
}
