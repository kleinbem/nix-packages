# nixpkgs' buzz-app, built from a block/buzz-app commit instead of a release.
#
# Everything comes from the nixpkgs checkout; this only swaps the source and
# the two dependency hashes (Cargo, pnpm), which run.sh learns first (an empty
# hash makes Nix print it), with buzz-app-preview's overrides for newer sources.
{
  nixpkgs,
  # A fork tests an upstream PR branch before it lands.
  repo ? "block/buzz-app",
  rev,
  match ? false,
  # A nixpkgs checkout whose skippy-native-runtime buzz-app's MeshLLM pin
  # matches (mesh-match.sh), when nixpkgs' own is older.
  runtimeNixpkgs ? null,
  cargoHash ? "",
  pnpmHash ? "",
}:

let
  src =
    builtins.fetchTree {
      type = "github";
      owner = builtins.head (builtins.split "/" repo);
      repo = builtins.baseNameOf repo;
      inherit rev;
    }
    // {
      name = "source";
    };

  overlay = final: prev: {
    skippy-native-runtime =
      if runtimeNixpkgs == null then
        prev.skippy-native-runtime
      else
        final.callPackage (runtimeNixpkgs + "/pkgs/by-name/sk/skippy-native-runtime/package.nix") { };

    buzz-app = prev.buzz-app.overrideAttrs (
      import ../../pkgs/buzz-app-preview/overrides.nix {
        inherit (final)
          lib
          stdenv
          oniguruma
          rustPlatform
          ;
        inherit src cargoHash pnpmHash;
        meshMatch = match;
        vendorName = "buzz-app-vendor";
      }
    );
  };

  pkgs = import nixpkgs { overlays = [ overlay ]; };
in
{
  inherit (pkgs) buzz-app;
  # For run.sh, to learn the hashes.
  inherit (pkgs.buzz-app) cargoDeps pnpmDeps;
}
