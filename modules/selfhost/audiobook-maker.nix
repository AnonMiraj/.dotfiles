{
  config,
  lib,
  pkgs,
  ...
}: let
  stateDir = "/var/lib/audiobook-maker";
  libraryRoot = "/mnt/media/audiobooks";

  # The app is two files, so it ships as a plain store path instead of a
  # package: `python` below supplies every runtime dependency.
  app = pkgs.runCommand "audiobook-maker-app" {} ''
    mkdir -p $out/share/audiobook-maker
    install -m 0644 ${./audiobook-maker/app.py} $out/share/audiobook-maker/app.py
    install -m 0644 ${./audiobook-maker/index.html} $out/share/audiobook-maker/index.html
  '';

  python = pkgs.python3.withPackages (ps: [
    ps.fastapi
    ps.httpx
    ps.python-multipart
    ps.uvicorn
  ]);
in {
  # Replaces the third-party `epub_to_audiobook` container: this one talks to
  # Kokoro directly (no OpenAI-compat shim), asks for chapters explicitly and
  # publishes finished .m4b files into the Audiobookshelf library itself.
  systemd.services.audiobook-maker = {
    description = "Audiobook maker (EPUB -> Kokoro TTS -> m4b or narrated EPUB)";
    # Disabled until the AMD dGPU + Kokoro are back.
    wantedBy = lib.mkForce [];
    after = ["network-online.target" "mnt-media.mount"];
    wants = ["network-online.target" "mnt-media.mount"];
    environment = {
      KOKORO_URL = "http://127.0.0.1:8880";
      LIBRARY_ROOT = libraryRoot;
      STATE_DIR = stateDir;
      FFMPEG = "${pkgs.ffmpeg}/bin/ffmpeg";
      FFPROBE = "${pkgs.ffmpeg}/bin/ffprobe";
      DEFAULT_VOICE = "af_heart";
      # Read-along mode shells out to the local spantrack checkout (with its own
      # virtualenv). It is user state on purpose: spantrack is a git checkout
      # under ~/Downloads, so pinning it in the Nix store is a separate job.
      SPANTRACK_BIN = "/home/nir/Downloads/audiobook/spantrack/.venv/bin/spantrack";
    };
    serviceConfig = {
      # Runs as nir: the library is a plain /mnt/media path owned by nir, and
      # Audiobookshelf itself runs as the same user.
      User = "nir";
      Group = "users";
      WorkingDirectory = stateDir;
      ExecStart = "${python}/bin/uvicorn --app-dir ${app}/share/audiobook-maker app:app --host 127.0.0.1 --port 7860";
      Restart = "on-failure";
      RestartSec = 5;
    };
  };

  systemd.tmpfiles.rules = ["d ${stateDir} 0755 1000 100 -"];
}
