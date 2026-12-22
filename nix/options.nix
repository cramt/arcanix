# The options a phone config can set. A config that sets anything else, or a
# value of the wrong type, stops the build with an error; so does a failed
# assertion, and warnings are shown, as in NixOS.
{ config, lib, ... }:
let
  inherit (lib) mkOption types;

  isPackageName = id: builtins.match "[A-Za-z][A-Za-z0-9_]*([.][A-Za-z][A-Za-z0-9_]*)+" id != null;

  # An app: its package name, and its APK from Nix.
  app = types.submodule {
    options = {
      id = mkOption {
        type = types.str;
        description = "The app's package name, like com.example.app: the APK must be it.";
      };
      apk = mkOption {
        type = types.either types.package types.path;
        example = lib.literalExpression "pkgs.fetchurl { url = \"https://example.org/app-1.2.apk\"; hash = \"sha256-…\"; }";
        description = ''
          The APK: a package that is one (pkgs.fetchurl of a release's APK, or a build of the app), or a
          folder with exactly one, or a file of the config's folder (./app.apk). The phone gets it the way
          it gets the config's other Nix packages (cache.nixos.org, else built on the phone or the build
          machines; a fetchurl downloads it there, its hash checked), so the APK is exactly the one the
          config names: no newer one is looked for, a new APK in the config is the update.
        '';
      };
    };
  };

  ids = map (app: app.id) config.android.packages;
  twice = lib.unique (lib.filter (id: lib.count (other: other == id) ids > 1) ids);
  notNames = lib.filter (id: !isPackageName id) ids;
  # The apps that came with the phone to remove (android.apps.<app>.debloat = true).
  debloat = lib.attrNames (lib.filterAttrs (_: app: app.debloat == true) config.android.apps);
  debloatInstalled = lib.filter (id: lib.elem id ids) debloat;
  # Whether an app sets anything besides debloat.
  anySet = value:
    if builtins.isAttrs value then lib.any anySet (lib.attrValues value)
    else if builtins.isList value then value != [ ]
    else value != null;

  apps = config.android.apps;
  appsNotNames = lib.filter (id: !isPackageName id) (lib.attrNames apps);
  keepNotNames = lib.filter (id: !isPackageName id) config.android.strict.keep;
  # Each default (browser, dialer, ...) can belong to one app only.
  claims = lib.concatLists (lib.mapAttrsToList (id: app: map (role: { inherit id role; }) app.defaultFor) apps);
  roleClash = lib.filter (role: lib.length (lib.filter (c: c.role == role) claims) > 1) (lib.unique (map (c: c.role) claims));
  badLanguages = lib.filterAttrs (id: app:
    app.language != null && app.language != "system"
    && builtins.match "[a-z]{2,3}(-[A-Za-z0-9]{2,8})*" app.language == null) apps;

  check = assertion: message: { inherit assertion message; };
in
{
  imports = [ ./nixpkgs.nix ./system.nix ./lineage.nix ./global.nix ./units.nix ./etc.nix ./tmpfiles.nix ./nixos-compat.nix ./shells.nix ./programs.nix ./nix.nix ./nixos.nix ./home-manager.nix ./services.nix ./syncthing.nix ./snapcast.nix ./caldav.nix ./davx5.nix ./ntfy.nix ./users.nix ./terminal.nix ./openssh.nix ./adb.nix ./backup.nix ./auto-upgrade.nix ./secrets.nix ./specialisation.nix ./version.nix ./renamed.nix ./activation.nix ./managed-config.nix ./magisk.nix ./build.nix ];

  options = {
    assertions = mkOption {
      type = types.listOf (types.submodule {
        options.assertion = mkOption { type = types.bool; };
        options.message = mkOption { type = types.str; };
      });
      default = [ ];
      internal = true;
      description = "Checks that must hold, or the build stops with their messages.";
    };

    warnings = mkOption {
      type = types.listOf types.str;
      default = [ ];
      internal = true;
      description = "Messages shown while the config builds.";
    };

    android.packages = mkOption {
      # The lists by source it had (android.packages.fdroid = …) say what to do instead.
      type = types.coercedTo types.attrs (_: throw ("android.packages: F-Droid repositories, apps from their releases and "
        + "Google Play are gone, and with them its lists by source: it is one list of APKs from Nix now, "
        + "android.packages = [ { id = \"com.example.app\"; apk = pkgs.fetchurl { url = \"…\"; hash = \"…\"; }; } ];"))
        (types.listOf app);
      default = [ ];
      example = lib.literalExpression ''
        [
          { id = "com.example.app"; apk = pkgs.fetchurl { url = "https://example.org/app-1.2.apk"; hash = "sha256-…"; }; }
        ]
      '';
      description = ''
        The apps to install, each an APK from Nix, pinned as anything else in the config: the
        phone gets exactly that APK, and a new one in the config is the update. An app that came
        with the phone is removed with android.apps.<app>.debloat = true, and the apps installed by
        hand that the list does not have with android.strict. Nix packages (from nixpkgs) are
        environment.systemPackages, as on NixOS.
      '';
    };

    android.strict = {
      enable = mkOption {
        type = types.bool;
        default = false;
        description = ''
          Only the config's apps on the phone: each build removes every app of the phone's main user
          that is not one of the system's (installed by hand, from a store, or sideloaded) when
          android.packages does not have it, nor keep. It is hidden from the user, as Android's device
          policies remove an app: gone for the user (no icon, it cannot run), but kept on the phone as
          it is, with its data, permissions and settings, so it comes back exactly as it was when
          strict is off again, when keep or a list names it, and when the module is removed. Arcanix's
          app, the root solution's (Magisk, also hidden under another name; KernelSU; APatch) and the
          apps the config needs (a user's androidApp) always stay, and a build stops rather than remove
          the launcher or the keyboard in use. The apps that came with the phone are debloat's
          (android.apps.<app>.debloat).
        '';
      };

      keep = mkOption {
        type = types.listOf types.str;
        default = [ ];
        example = [ "com.example.bank" ];
        description = ''
          Apps strict leaves on the phone though android.packages does not have them, by package
          name: ones installed by hand (a bank's from Google Play, a build of your own).
        '';
      };
    };

    android.updates.onlyOnUnmetered = mkOption {
      type = types.bool;
      default = true;
      description = ''
        Whether the phone's own update check (every 6 hours: a newer Arcanix) runs only on an
        unmetered network (Wi-Fi),
        as system.autoUpgrade's android.autoUpgrade.onlyOnUnmetered; false: on mobile data too.
        A check that comes while the phone is on no network it may use waits for one: as soon
        as the phone joins one (Wi-Fi; with false, any network, as when it is back online), it
        checks, unless it checked by itself in the last hour. The app's Check for updates and
        Update run on any network.
      '';
    };

    android.apps = mkOption {
      type = types.attrsOf (types.submodule ./app.nix);
      default = { };
      example = lib.literalExpression ''
        {
          "org.example.app" = {
            permissions.camera = false;
            battery = "restricted";
          };
        }
      '';
      description = "Settings of installed apps, by package name (nix/app.nix lists them).";
    };
  };

  config.assertions = [
    (check (twice == [ ]) "android.packages lists ${lib.concatStringsSep ", " twice} more than once: list each app once.")
    (check (notNames == [ ]) "android.packages: ${lib.concatStringsSep ", " notNames} is not a package name (like org.example.app).")
    (check (debloatInstalled == [ ]) (lib.concatMapStringsSep "\n" (id:
      "android.apps.\"${id}\".debloat: ${id} is also in android.packages, to install; pick one."
    ) debloatInstalled))
    (check (appsNotNames == [ ]) "android.apps: ${lib.concatStringsSep ", " appsNotNames} is not a package name (like \"org.example.app\").")
    (check (keepNotNames == [ ]) "android.strict.keep: ${lib.concatStringsSep ", " keepNotNames} is not a package name (like \"org.example.app\").")
    (check (roleClash == [ ]) (lib.concatMapStringsSep "\n" (role:
      "android.apps: more than one app is the default for ${role} ("
      + lib.concatStringsSep ", " (map (c: c.id) (lib.filter (c: c.role == role) claims)) + "): pick one."
    ) roleClash))
    (check (badLanguages == { }) (lib.concatStringsSep "\n" (lib.mapAttrsToList (id: app:
      "android.apps.\"${id}\".language: \"${app.language}\" is not a language like \"tr-TR\" (or \"system\")."
    ) badLanguages)))
  ];

  config.warnings = lib.concatLists (lib.mapAttrsToList (id: app:
    lib.optional (app.permissions.preciseLocation != null && lib.elem app.permissions.location [ null false "ask" ])
      "android.apps.\"${id}\": preciseLocation does nothing while location is ${builtins.toJSON app.permissions.location}."
    ++ lib.optional (app.debloat == true && anySet (removeAttrs app [ "debloat" "_module" ]))
      "android.apps.\"${id}\": debloat = true removes it, so its other settings do nothing."
  ) apps);
}
