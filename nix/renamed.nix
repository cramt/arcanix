# Options that moved, as NixOS's rename.nix keeps its own: a config with an old name still builds,
# and the build says the name to use instead.
{ lib, ... }:
let
  # Tailscale took NixOS's name, services.tailscale (nix/services.nix).
  old = name: [ "android" "services" "tailscale" name ];
  new = name: [ "services" "tailscale" name ];
  fromNix = "F-Droid repositories, apps from their releases and Google Play are gone: list each app as an APK from Nix, "
    + "android.packages = [ { id = \"com.example.app\"; apk = pkgs.fetchurl { url = \"…\"; hash = \"…\"; }; } ];";
in
{
  imports = map (name: lib.mkRenamedOptionModule (old name) (new name))
    [ "enable" "package" "port" "authKeyFile" "extraUpFlags" "extraDaemonFlags" ]
  ++ [
    # Apps came from F-Droid repositories, developers' releases and Google Play, always at their newest: nothing
    # pinned them. Now each is an APK from Nix (android.packages), pinned as the rest of the config.
    (lib.mkRemovedOptionModule [ "android" "repos" ] fromNix)
    (lib.mkRemovedOptionModule [ "android" "settings" "repo" ] fromNix)
    (lib.mkRemovedOptionModule [ "android" "playstore" ] fromNix)
    # The name on the tailnet is networking.hostName now, which names the phone too. The old option
    # named it on the tailnet only, which `tailscale up --hostname` still does.
    (lib.mkChangedOptionModule (old "hostname") (new "extraUpFlags") (config:
      let name = lib.getAttrFromPath (old "hostname") config;
      in lib.optional (name != null) "--hostname=${name}"))
  ];
}
