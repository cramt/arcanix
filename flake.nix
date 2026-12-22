{
  description = "Arcanix: an Android phone configured like NixOS, from a configuration.nix";

  # nixpkgs: the phone's Nix packages (pkgs, for aarch64-linux, fetched from cache.nixos.org) and
  # its lib. A config's flake can give its own: inputs.arcanix.inputs.nixpkgs.follows = "nixpkgs";
  inputs.nixpkgs.url = "github:nixos/nixpkgs/nixos-unstable";

  outputs = { self, nixpkgs }: {
    # As nixpkgs.lib.nixosSystem: the configuration's modules, evaluated with Arcanix's options.
    # Its config.system.build.profile is what the phone applies.
    lib.arcanixSystem =
      { modules, specialArgs ? { } }:
      import ./nix/eval.nix { inherit (nixpkgs) lib; inherit nixpkgs modules specialArgs; };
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

    # nix flake check: the options evaluated as a phone's config would be (nix/tests.nix), and the module's scripts
    # read by sh, as Magisk's busybox sh runs them.
    checks = nixpkgs.lib.genAttrs [ "x86_64-linux" "aarch64-linux" ] (system:
      let
        pkgs = nixpkgs.legacyPackages.${system};
        tests = import ./nix/tests.nix { inherit nixpkgs; inherit (self.lib) arcanixSystem; };
        failed = builtins.attrNames (nixpkgs.lib.filterAttrs (_: passed: !passed) tests);
      in {
        eval = if failed == [ ] then pkgs.runCommand "arcanix-eval-tests" { } "echo ${toString (builtins.length (builtins.attrNames tests))} passed > $out"
          else throw "nix/tests.nix failed: ${toString failed}";
        scripts = pkgs.runCommand "arcanix-scripts" { nativeBuildInputs = [ pkgs.busybox pkgs.bash ]; } ''
          for f in ${./module}/*.sh ${./module}/system/bin/*; do busybox sh -n "$f"; done
          for f in ${./scripts}/arcanix ${./scripts}/arcanix-rebuild ${./scripts}/arcanix-config ${./scripts}/make-zip ${./scripts}/release ${./scripts}/release-notes; do bash -n "$f"; done
          touch $out
        '';
      });

    # The same as a package, built with the nixpkgs it is added to: pkgs.arcanix-rebuild.
    overlays.default = final: prev: {
      arcanix-rebuild = final.callPackage ./scripts/package.nix { };
    };
  };
}
