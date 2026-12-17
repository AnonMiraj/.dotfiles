# Nvidia GPU on the desktop host.
#
# PRIME render offload: the Intel iGPU (0:2:0) drives the display, the Nvidia
# dGPU (1:0:0) renders. The kernel parameters cover backlight control and DRM
# modesetting, which the proprietary driver needs to hand brightness over to
# the desktop.
{
  config,
  pkgs,
  ...
}: {
  services.xserver.videoDrivers = ["nvidia"];
  hardware.nvidia-container-toolkit.enable = true;

  boot.kernelParams = [
    "acpi_backlight=native"
    "nvidia.NVreg_RegistryDwords=EnableBrightnessControl=1"
    "nvidia_drm.fbdev=1"
    "nvidia-drm.modeset=1"
  ];

  hardware.nvidia = {
    modesetting.enable = true;
    powerManagement.enable = true;
    powerManagement.finegrained = false;
    open = true;
    nvidiaSettings = true;
    package = config.boot.kernelPackages.nvidiaPackages.stable;
    prime = {
      sync.enable = true;
      intelBusId = "PCI:0:2:0";
      nvidiaBusId = "PCI:1:0:0";
    };
  };

  # i915 retains the first GPU error state until it is cleared or the machine
  # reboots. Save it promptly, along with the surrounding kernel messages.
  systemd.services.intel-gpu-hang-capture = {
    description = "Capture Intel GPU hang diagnostics";
    wantedBy = ["multi-user.target"];
    after = ["systemd-journald.service"];
    path = [pkgs.coreutils pkgs.findutils pkgs.gnugrep pkgs.gzip pkgs.systemd];
    serviceConfig = {
      StateDirectory = "intel-gpu-hangs";
      StateDirectoryMode = "0700";
      Restart = "always";
      RestartSec = 5;
    };
    script = ''
      last_capture=0
      journalctl -k -b -n 0 -f -o cat --no-pager | while IFS= read -r line; do
        if ! printf '%s\n' "$line" | grep -Eiq 'i915 .* (GPU HANG|GPU hang|context reset due to GPU hang|Engine reset failed|reset request timed out)'; then
          continue
        fi
        now=$(date +%s)
        # Several kernel messages usually describe the same hang.
        if (( now - last_capture < 60 )); then continue; fi
        last_capture=$now
        capture="$STATE_DIRECTORY/$(date +%Y%m%d-%H%M%S)-$now"
        mkdir -m 700 "$capture"
        printf '%s\n' "$line" > "$capture/trigger.txt"
        for error in /sys/class/drm/card[0-9]*/error; do
          [ -r "$error" ] || continue
          card=$(basename "$(dirname "$error")")
          cat "$error" | gzip > "$capture/$card-error.txt.gz" || true
        done
        sleep 5
        journalctl -k -b -n 300 --no-pager > "$capture/kernel-journal.txt"
        # Keep the ten most recent captures.
        find "$STATE_DIRECTORY" -mindepth 1 -maxdepth 1 -type d -printf '%f\n' |
          sort -r | tail -n +11 | while IFS= read -r old; do
            rm -rf -- "$STATE_DIRECTORY/$old"
          done
        echo "Saved GPU hang diagnostics to $capture"
      done
    '';
  };
}
