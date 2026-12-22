# android.magisk: Magisk's own settings (Zygisk, the DenyList and whether Magisk enforces it) and Magisk modules from
# zips in the store, which is what passing Play Integrity on a rooted phone takes (Google Wallet, bank apps): Zygisk,
# the apps to hide root from, and modules like Play Integrity Fix and Shamiko. One unit (magisk-setup) drives Magisk's
# command line. Magisk reads all of it at boot, so a change takes effect at the phone's next start: the unit says so.
# On a phone rooted another way (KernelSU, APatch) the unit fails, saying there is no magisk.
{ config, lib, ... }:
let
  inherit (lib) mkOption types;
  cfg = config.android.magisk;
  state = "/var/lib/magisk-setup";
  active = cfg.zygisk != null || cfg.enforceDenylist != null || cfg.denylist != [ ] || cfg.modules != { };

  # A setting of Magisk's database: 1 or 0, changed when it differs.
  setting = key: what: value: lib.optionalString (value != null) ''
    want=${if value then "1" else "0"}
    have=$("$magisk" --sqlite "SELECT value FROM settings WHERE key='${key}'" | sed -n 's/^value=//p')
    if [ "$have" != "$want" ]; then
      "$magisk" --sqlite "REPLACE INTO settings (key,value) VALUES('${key}',$want)"
      echo "${what}: ${if value then "on" else "off"} (from the next start)"
      restart=1
    fi
  '';
in
{
  options.android.magisk = {
    zygisk = mkOption {
      type = types.nullOr types.bool;
      default = null;
      description = ''
        Magisk's Zygisk on (true) or off (false); null leaves it as it is. Modules like Shamiko and Play Integrity Fix
        need a Zygisk: Magisk's own, or a module's (Zygisk Next, with this off).
      '';
    };

    enforceDenylist = mkOption {
      type = types.nullOr types.bool;
      default = null;
      description = ''
        Whether Magisk itself hides root from the apps on the DenyList (true), or only keeps the list for a module
        like Shamiko to act on (false); null leaves it as it is. Shamiko's advice is off; with Zygisk Next, Shamiko may
        leave Magisk's mounts in sight of the apps, and on is what hides them.
      '';
    };

    denylist = mkOption {
      type = types.listOf types.str;
      default = [ ];
      example = [ "com.google.android.gms" "com.android.vending" ];
      description = ''
        Apps added to Magisk's DenyList, each with all its processes. Added only: one that leaves this list stays on
        Magisk's until taken off in the Magisk app.
      '';
    };

    modules = mkOption {
      type = types.attrsOf types.package;
      default = { };
      example = lib.literalExpression ''
        {
          playintegrityfix = pkgs.fetchurl { url = "https://github.com/osm0sis/PlayIntegrityFork/releases/download/v19/PlayIntegrityFork-v19.zip"; hash = "sha256-…"; };
        }
      '';
      description = ''
        Magisk modules to install, each a zip in the store, by a name of the config's own (only for telling them
        apart, not the module's id). A zip that changes is installed again, as an update; one that leaves the list
        stays installed until removed in the Magisk app.
      '';
    };
  };

  config = lib.mkIf active {
    systemd.services.magisk-setup = {
      description = "Magisk's Zygisk, DenyList and modules (android.magisk)";
      wantedBy = [ "multi-user.target" ];
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        StateDirectory = "magisk-setup";
      };
      script = ''
        restart= failed=
        # magisk is Android's, not on the units' PATH.
        magisk=
        for m in /data/adb/magisk/magisk /system/bin/magisk /product/bin/magisk; do
          [ -x "$m" ] && { magisk=$m; break; }
        done
        [ -n "$magisk" ] || { echo "there is no magisk (is the phone rooted with Magisk?)" >&2; exit 1; }
      ''
      + setting "zygisk" "Zygisk" cfg.zygisk
      + setting "denylist" "Enforce DenyList" cfg.enforceDenylist
      # `magisk --denylist ls` has a line "<app>|<process>" for each process listed.
      + lib.concatMapStrings (app: ''
        if ! "$magisk" --denylist ls 2> /dev/null | grep -q '^${lib.escapeRegex app}|'; then
          if "$magisk" --denylist add ${app} > /dev/null 2>&1; then echo "DenyList + ${app}"
          else echo "${app}: could not be added to the DenyList" >&2; failed=1; fi
        fi
      '') cfg.denylist
      # Magisk's installer runs as root, so it reads the zip in the store where it is.
      + lib.concatStrings (lib.mapAttrsToList (name: zip: ''
        if [ "$(cat ${state}/${name} 2> /dev/null)" != ${zip} ]; then
          if "$magisk" --install-module ${zip}; then
            echo ${zip} > ${state}/${name}
            echo "Module ${name}: installed (from the next start)"
            restart=1
          else
            echo "Module ${name}: did not install" >&2
            failed=1
          fi
        fi
      '') cfg.modules)
      + ''
        [ -z "$restart" ] || echo "Restart the phone for Magisk to load it"
        [ -z "$failed" ] || exit 1
      '';
    };
  };
}
