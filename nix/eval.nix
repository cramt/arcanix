# Evaluates a Arcanix configuration, Arcanix's options and the user's modules, as
# nixpkgs.lib.nixosSystem does for NixOS. The result's config.system.build.profile is what the
# phone applies (see build.nix).
#
# nixpkgs is nixpkgs' source (a path, or a flake's input), whose packages for the phone are pkgs
# (see nixpkgs.nix); without it pkgs is empty, which is all a config that uses no Nix package
# needs, and all config.system.build.needsNixpkgs ever needs.
#
# Its modules are of the class "arcanix", as NixOS's are "nixos": a module that says it is another
# class's (_class = "nixos";) is refused by name, before any of its options are looked at. As on
# NixOS, modulesPath is nixpkgs' nixos/modules (see nix/nixos.nix): a configuration.nix's first
# look, which has no nixpkgs yet, stops at it with a word the build knows, and fetches nixpkgs.
{ lib, modules, nixpkgs ? null, specialArgs ? { } }:
let
  args = {
    # noUserModules: Arcanix's options without the config's modules, as NixOS's, for a specialisation of its own lines
    # alone (nix/specialisation.nix).
    _arcanix = { inherit nixpkgs noUserModules; };
    modulesPath =
      if nixpkgs == null then throw "modulesPath is nixpkgs' NixOS modules, which this build fetches first [arcanix:needs-nixpkgs]"
      else (nixpkgs.outPath or nixpkgs) + "/nixos/modules";
  } // specialArgs;
  evaluate = modules: lib.evalModules {
    class = "arcanix";
    modules = [ ./options.nix ] ++ modules;
    specialArgs = args;
  };
  noUserModules = evaluate [ ];
in
evaluate modules
