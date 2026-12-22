# arcanix-rebuild as a package, built with the nixpkgs it is added to (Arcanix's flake has no nixpkgs of
# its own): with its overlay, environment.systemPackages = [ pkgs.arcanix-rebuild ];
# The scripts find Arcanix's nix/ next to their own folder, so both go in share/arcanix. arcanix-config (a phone's
# config, made from what the phone has), arcanix-play-login (a Google Play account's token, for the config) and
# arcanix (all of them step by step, in a menu) come with it.
{ lib, stdenvNoCC, makeWrapper, android-tools, openssh, gnutar, gzip, curl, diffutils }:
stdenvNoCC.mkDerivation {
  pname = "arcanix-rebuild";
  version = "0.1.0";

  src = lib.fileset.toSource {
    root = ../.;
    fileset = lib.fileset.unions [
      ./arcanix-rebuild ./arcanix-config ./arcanix-config.nix ./lib-phone.sh ./arcanix-play-login ./play-login-window.py
      ./arcanix ./arcanix.nix ../nix
    ];
  };

  nativeBuildInputs = [ makeWrapper ];

  installPhase = ''
    runHook preInstall
    mkdir -p $out/share/arcanix $out/bin
    cp -r scripts nix $out/share/arcanix/
    # adb and ssh reach the phone; nix is the system's own (its daemon's version).
    makeWrapper $out/share/arcanix/scripts/arcanix-rebuild $out/bin/arcanix-rebuild \
      --prefix PATH : ${lib.makeBinPath [ android-tools openssh gnutar gzip ]}
    # curl asks F-Droid's and IzzyOnDroid's sites where the phone's apps come from.
    makeWrapper $out/share/arcanix/scripts/arcanix-config $out/bin/arcanix-config \
      --prefix PATH : ${lib.makeBinPath [ android-tools openssh curl ]}
    # The browser it opens is the system's own (xdg-open, open).
    makeWrapper $out/share/arcanix/scripts/arcanix-play-login $out/bin/arcanix-play-login \
      --prefix PATH : ${lib.makeBinPath [ curl ]}
    # The menu runs the three above from share/arcanix (theirs, not their wrappers), so it has what they need, and
    # diff, which shows a change to the config before it is written.
    makeWrapper $out/share/arcanix/scripts/arcanix $out/bin/arcanix \
      --prefix PATH : ${lib.makeBinPath [ android-tools openssh gnutar gzip curl diffutils ]}
    runHook postInstall
  '';

  meta = {
    description = "Builds a phone's Arcanix config on this machine and applies it on the phone, as nixos-rebuild --target-host";
    homepage = "https://github.com/cramt/arcanix";
    mainProgram = "arcanix-rebuild";
    platforms = lib.platforms.unix;
  };
}
