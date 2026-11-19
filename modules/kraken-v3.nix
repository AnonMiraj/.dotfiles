{...}: {
  services.udev.extraRules = ''
    ACTION=="add", SUBSYSTEM=="hidraw", ATTRS{idVendor}=="1532", ATTRS{idProduct}=="0549", TAG+="systemd", ENV{SYSTEMD_WANTS}+="kraken-v3-rgb-off.service"
  '';

  systemd.services.kraken-v3-rgb-off = {
    description = "Turn off Razer Kraken V3 RGB";
    serviceConfig.Type = "oneshot";
    script = ''
      for device in /sys/class/hidraw/hidraw*; do
        [[ -r "$device/device/uevent" ]] || continue
        while IFS= read -r line; do
          [[ "$line" == HID_ID=*:00001532:00000549 ]] || continue
          exec 3> "/dev/''${device##*/}"
          # 15-byte HID reports: direct mode, black, brightness zero.
          printf '\x40\x01\x00\x0f\x08\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00' >&3
          sleep 0.05
          printf '\x40\x03\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00' >&3
          sleep 0.05
          printf '\x40\x02\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00' >&3
          sleep 0.05
          exec 3>&-
        done < "$device/device/uevent"
      done
    '';
  };
}
