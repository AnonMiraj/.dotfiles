{
  config,
  lib,
  ...
}: let
  # Both units run their container as dev (uid 1001) and dev runs the deploys,
  # so dev is the one who finds a unit stuck in `failed` — but dev is not in
  # wheel, so resetting it used to need the admin.
  units = [
    "docker-scribe-cloud.service"
    "docker-scribe-site.service"
  ];
  unitTest = lib.concatMapStringsSep " || " (unit: ''unit == "${unit}"'') units;
in {
  # Start/stop/restart/reset-failed all ride the same polkit action
  # `org.freedesktop.systemd1.manage-units` (with `unit`/`verb` details), so one
  # rule scoped to these two units gives dev plain `systemctl restart <unit>`
  # without sudo. Nothing else on the box changes: the rule only matches user
  # `dev` and only those units.
  config = lib.mkIf config.my.server.scribe.enable {
    security.polkit.enable = true;

    security.polkit.extraConfig = ''
      polkit.addRule(function(action, subject) {
        if (action.id != "org.freedesktop.systemd1.manage-units") return;
        if (subject.user != "dev") return;
        var unit = action.lookup("unit");
        if (${unitTest}) return polkit.Result.YES;
      });
    '';
  };
}
