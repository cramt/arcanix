# Evaluation tests, for `nix flake check`: each config is evaluated as a phone's would be (lib.arcanixSystem), and its
# profile looked at. A config that must fail is evaluated with tryEval, so its error is the test's pass. Nothing here
# builds a package: the profile only names store paths.
{ nixpkgs, arcanixSystem }:
let
  inherit (nixpkgs) lib;
  profileOf = module: (arcanixSystem { modules = [ module ]; }).config.system.build.profile;
  android = module: (profileOf module).android;
  fails = module: !(builtins.tryEval (builtins.deepSeq (profileOf module) true)).success;
  apk = builtins.toFile "app.apk" "not really an APK";
in
{
  emptyConfig = (profileOf { }).schemaVersion == 1 && (android { }).nixApks == { };

  # What a fresh install starts with (make-zip's profile.json) and the phone's first look are evaluated without
  # nixpkgs: nothing in an empty config may need it.
  emptyConfigWithoutNixpkgs = let c = import ./eval.nix { inherit lib; nixpkgs = null; modules = [ { } ]; };
    in c.config.system.build.profile.schemaVersion == 1 && !c.config.system.build.needsNixpkgs;

  packagesAreNixApks = (android { android.packages = [ { id = "com.example.app"; inherit apk; } ]; }).nixApks
    == { "com.example.app" = "${apk}"; };

  samePackageTwiceFails = fails { android.packages = [ { id = "com.example.app"; inherit apk; } { id = "com.example.app"; inherit apk; } ]; };

  # The app stores are gone; their option shapes stop the build with what to write instead.
  storeListsFail = fails { android.packages.fdroid = [ "org.fdroid.fdroid" ]; };
  reposFail = fails { android.repos = { }; };
  playstoreFails = fails { android.playstore.tokenFile = "/x"; };

  # nix.settings' caches reach the phone's own fetch.
  fetchUsesTheConfigsCaches = lib.hasInfix "https://example.org/cache"
    (android { nix.settings.substituters = [ "https://example.org/cache" ]; }).nixFetch;

  # A unit for after the first unlock, and one after it, wait for it at boot (the engine follows `after`).
  unlockTarget = let units = (android {
    systemd.services.a = { wantedBy = [ "android-unlocked.target" ]; script = "true"; };
    systemd.services.b = { wantedBy = [ "multi-user.target" ]; script = "true"; };
  }).units; in units.a.wanted && units.a.afterUnlock && units.b.wanted && !units.b.afterUnlock;

  # managedConfig is a unit's, not an app setting the engine applies.
  managedConfig = let a = android {
    android.apps."com.example.app" = { managedConfig.Key = "value"; battery = "unrestricted"; };
  }; in a.apps."com.example.app" == { battery = "unrestricted"; }
    && a.units.app-managed-config.afterUnlock
    && lib.hasInfix "com.example.app" (builtins.toJSON a.units.app-managed-config.start);

  vpnDnsFirst = (android { android.dns.vpnFirst = true; }).network == { vpnDnsFirst = true; }
    && !((android { }).network ? vpnDnsFirst);

  magisk = let units = (android { android.magisk.denylist = [ "com.example.app" ]; }).units;
    in units ? magisk-setup && !((android { }).units ? magisk-setup);

  alwaysOnVpn = (android { android.settings.network = { alwaysOnVpn = "com.tailscale.ipn"; vpnLockdown = true; }; })
    .system.settings.secure == { always_on_vpn_app = "com.tailscale.ipn"; always_on_vpn_lockdown = 1; };
}
