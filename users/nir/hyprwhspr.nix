# Adapt Noctalia's noctwhspr widget to Voxtype's daemon and status protocol.
{
  pkgs,
  config,
  ...
}: let
  voxtype = "${pkgs.voxtype}/bin/voxtype";
  trayShim = pkgs.writeShellScript "voxtype-tray" ''
    set -u

    emit() {
      printf '{"text":"","class":"%s","tooltip":"%s\\n_ts:%s"}\n' \
        "$1" "$2" "$(date +%s%3N 2>/dev/null || printf 0)"
    }

    service_active() {
      systemctl --user is-active --quiet voxtype.service
    }

    case "''${1:-status}" in
      status)
        if ! service_active; then
          emit stopped 'Voxtype: service not running\nLeft-click: start recording\nRight-click: restart service'
          exit 0
        fi
        state="$(${voxtype} status --format json | ${pkgs.jq}/bin/jq -r '.class // "unknown"')" || state=error
        case "$state" in
          recording) emit recording 'Voxtype: recording\nLeft-click: stop recording' ;;
          idle) emit ready 'Voxtype: ready\nLeft-click: start recording' ;;
          transcribing) emit unloaded 'Voxtype: transcribing' ;;
          *) emit error 'Voxtype: status unavailable\nRight-click: restart service' ;;
        esac
        ;;
      record|toggle)
        service_active || systemctl --user start voxtype.service
        ${voxtype} record toggle
        ;;
      start) ${voxtype} record start ;;
      stop) ${voxtype} record stop ;;
      restart) systemctl --user restart voxtype.service ;;
      health) service_active && printf 'ok\n' || printf 'down\n' ;;
      *) printf 'usage: %s [status|record|toggle|start|stop|restart|health]\n' "$0" >&2; exit 2 ;;
    esac
  '';
  root = "${config.xdg.configHome}/hyprwhspr-shim";
in {
  # Reuse the locally installed multilingual Whisper model from hyprwhspr-rs.
  xdg.configFile."voxtype/config.toml".text = ''
    state_file = "auto"
    [hotkey]
    enabled = false
    [whisper]
    model = "${config.home.homeDirectory}/.local/share/hyprwhspr-rs/models/ggml-base.bin"
    language = "auto"
    [output]
    mode = "type"
    fallback_to_clipboard = true
  '';

  systemd.user.services.voxtype = {
    Unit = {
      Description = "Voxtype speech-to-text dictation";
      After = ["graphical-session.target" "pipewire.service"];
      PartOf = ["graphical-session.target"];
    };
    Service = {
      ExecStart = "${voxtype} daemon";
      Restart = "on-failure";
    };
    Install.WantedBy = ["graphical-session.target"];
  };

  xdg.configFile."hyprwhspr-shim/config/hyprland/hyprwhspr-tray.sh".source = trayShim;
  systemd.user.sessionVariables.HYPRWHSPR_ROOT = root;
  systemd.user.services.noctalia.Service.Environment = ["HYPRWHSPR_ROOT=${root}"];
}
