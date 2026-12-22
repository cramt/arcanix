# arcanix-rebuild as a package, built with the nixpkgs it is added to (Arcanix's flake has no nixpkgs of
# its own): with its overlay, environment.systemPackages = [ pkgs.arcanix-rebuild ];
# The scripts find Arcanix's nix/ next to their own folder, so both go in share/arcanix. arcanix-config (a phone's
# config, made from what the phone has) and arcanix (all of them step by step, in a menu) come with it.
{ lib, stdenvNoCC, makeWrapper, android-tools, openssh, gnutar, gzip, curl, diffutils }:
stdenvNoCC.mkDerivation {
  pname = "arcanix-rebuild";
  version = "0.1.0";

  src = lib.fileset.toSource {
    root = ../.;
    fileset = lib.fileset.unions [
      ./arcanix-rebuild ./arcanix-config ./arcanix-config.nix ./lib-phone.sh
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
    makeWrapper $out/share/arcanix/scripts/arcanix-config $out/bin/arcanix-config \
      --prefix PATH : ${lib.makeBinPath [ android-tools openssh ]}
    # The menu runs the two above from share/arcanix (theirs, not their wrappers), so it has what they need; curl,
    # which asks cache.nixos.org about a Nix package; and diff, which shows a change to the config before it is written.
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
