# android.apps.<app>.managedConfig: an app's managed configuration (nix/app.nix), written where Android keeps it for
# the app, by a unit for after the first unlock (android-unlocked.target, nix/units.nix): the app reads it at its start,
# and the apps are out of reach before. It runs with every build and at boot, so a reinstall (which drops the file) is
# put right too. It writes down the apps it set, so one whose config left (while another app still has one) gets its
# file taken away. With no app's left, the unit goes too (a config without one needs no nixpkgs), and the last files
# stay until the app is reinstalled or cleared.
{ config, lib, pkgs, ... }:
let
  configs = lib.filterAttrs (_: app: app.managedConfig != { }) config.android.apps;
  state = "/var/lib/app-managed-config";

  entry = key: value:
    let
      type = if builtins.isBool value then "b" else if builtins.isInt value then "i" else "s";
      text = if builtins.isBool value then lib.boolToString value else toString value;
    in "<entry key=\"${lib.escapeXML key}\" type=\"${type}\">${lib.escapeXML text}</entry>\n";
  xml = id: app: pkgs.writeText "managed-config-${id}.xml" (''
    <?xml version='1.0' encoding='utf-8' standalone='yes' ?>
    <restrictions>
  '' + lib.concatStrings (lib.mapAttrsToList entry app.managedConfig) + ''
    </restrictions>
  '');
  fileOf = id: "/data/system/users/0/res_${id}.xml";
in
{
  systemd.services.app-managed-config = lib.mkIf (configs != { }) {
    description = "The apps' managed configuration (android.apps.<app>.managedConfig)";
    wantedBy = [ "android-unlocked.target" ];
    serviceConfig = {
      Type = "oneshot";
      StateDirectory = "app-managed-config";
    };
    path = [ pkgs.diffutils ];
    script = ''
      failed=
      # The ones the last run wrote that the config has no more: their file goes, as an MDM's removal does.
      for id in $(cat ${state}/apps 2> /dev/null); do
        case " ${lib.concatStringsSep " " (lib.attrNames configs)} " in *" $id "*) continue ;; esac
        rm -f "/data/system/users/0/res_$id.xml" && am force-stop "$id" 2> /dev/null
        echo "$id: managed configuration taken away"
      done
      : > ${state}/apps
    '' + lib.concatStrings (lib.mapAttrsToList (id: app: ''
      echo ${id} >> ${state}/apps
      if ! pm path ${id} > /dev/null 2>&1; then
        echo "${id}: not installed, its managed configuration waits for it"
      elif ! cmp -s ${xml id app} ${fileOf id}; then
        cat ${xml id app} > ${fileOf id}
        # Android's system user, by number (Arcanix's /etc/passwd does not name it), and the label of the files around
        # it, with Android's own chcon (Nix's coreutils is built without SELinux).
        chown 1000:1000 ${fileOf id} && chmod 600 ${fileOf id} \
          && /system/bin/chcon u:object_r:system_data_file:s0 ${fileOf id} || failed="$failed ${id}"
        am force-stop ${id}
        echo "${id}: managed configuration set (${toString (lib.length (lib.attrNames app.managedConfig))} keys)"
      fi
    '') configs) + ''
      [ -z "$failed" ] || { echo "not set:$failed" >&2; exit 1; }
    '';
  };
}
