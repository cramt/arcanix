# This phone's config as a flake, as /etc/nixos/flake.nix is for NixOS: Arcanix's options come
# from github:cramt/arcanix, at the version flake.lock pins (a build with update moves
# it to the newest). With this flake.nix picked in the app's Config, a build reads it;
# configuration.nix is the config either way.
{
  description = "Logos, configured by Arcanix";

  inputs.arcanix.url = "github:cramt/arcanix";

  outputs = { arcanix, ... }: {
    # Named after the phone (its device name): with more phones here, each builds its own.
    arcanixConfigurations.Logos = arcanix.lib.arcanixSystem {
      modules = [ ./configuration.nix ];
    };
  };
}
