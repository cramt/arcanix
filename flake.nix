{
  description = "Arcanix: an Android phone configured like NixOS, from a configuration.nix";

  # nixpkgs: the phone's Nix packages (pkgs, for aarch64-linux, fetched from cache.nixos.org) and
  # its lib. A config's flake can give its own: inputs.arcanix.inputs.nixpkgs.follows = "nixpkgs";
  inputs.nixpkgs.url = "github:nixos/nixpkgs/nixos-unstable";

  outputs = { self, nixpkgs }: {
    # As nixpkgs.lib.nixosSystem: the configuration's modules, evaluated with Arcanix's options.
    # Its config.system.build.profile is what the phone applies. The repositories' package
    # names (pkgs.fdroid, ...) come from the phone's indexes, in reposDir (ARCANIX_REPOS, with
    # --impure): they are the latest, not pinned by flake.lock.
    lib.arcanixSystem =
      { modules, specialArgs ? { }, reposDir ? builtins.getEnv "ARCANIX_REPOS" }:
      import ./nix/eval.nix { inherit (nixpkgs) lib; inherit nixpkgs modules specialArgs reposDir; };
    # Nixup's name for it (Arcanix is a fork of Nixup), so a flake made for Nixup builds as it is.
    lib.nixupSystem = self.lib.arcanixSystem;

    # nix flake init -t github:cramt/arcanix
    templates.default = {
      path = ./templates/default;
      description = "A phone's configuration.nix, as a flake";
    };

    # arcanix-rebuild, which builds a phone's config on a PC and applies it on the phone, as
    # nixos-rebuild --target-host does: nix run github:cramt/arcanix -- switch --flake .#phone
    # (it lists the phones adb sees and asks which); and arcanix-config, which makes a phone's config from
    # what the phone has: nix run github:cramt/arcanix#arcanix-config -- create. arcanix asks its way
    # through all of it: nix run github:cramt/arcanix#arcanix
    # They run from the flake's own files, with the adb (or ssh) and nix of the machine.
    apps = nixpkgs.lib.genAttrs [ "x86_64-linux" "aarch64-linux" "x86_64-darwin" "aarch64-darwin" ] (system: rec {
      arcanix-rebuild = {
        type = "app";
        program = "${self}/scripts/arcanix-rebuild";
        meta.description = "Build a phone's Arcanix config here and apply it on the phone";
      };
      arcanix-config = {
        type = "app";
        program = "${self}/scripts/arcanix-config";
        meta.description = "Make a phone's Arcanix config from what the phone has now";
      };
      # A Google Play account's token for the config (android.playstore.tokenFile), signed in here:
      # nix run github:cramt/arcanix#arcanix-play-login
      arcanix-play-login = {
        type = "app";
        program = "${self}/scripts/arcanix-play-login";
        meta.description = "Sign in to Google Play here and get the account's token for a phone's Arcanix config";
      };
      # arcanix, all of them step by step in a menu: a config made from the phone and then asked about (updates,
      # access, services, backups), a config changed by answering again, a build on the phone (made here or there),
      # the phone's generations: nix run github:cramt/arcanix#arcanix
      arcanix = {
        type = "app";
        program = "${self}/scripts/arcanix";
        meta.description = "Make, change and build a phone's Arcanix config, step by step";
      };
      default = arcanix-rebuild;
    });

    # The same as a package, built with the nixpkgs it is added to: pkgs.arcanix-rebuild.
    overlays.default = final: prev: {
      arcanix-rebuild = final.callPackage ./scripts/package.nix { };
    };
  };
}
