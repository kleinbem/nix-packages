# nixpkgs' buzz-app, built from a block/buzz-app commit instead of a release.
#
# Everything comes from the nixpkgs checkout; this only swaps the source and
# the two dependency hashes (Cargo, pnpm), which run.sh learns first (an empty
# hash makes Nix print it).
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
      old:
      let
        oldCargoPatches = old.cargoPatches or [ ];
        oldPatches = old.patches or [ ];
        cargoPatches = if match then [ ] else oldCargoPatches;
      in
      {
        inherit src;
        # The recipe's MeshLLM bump patch, dropped while buzz-app's own pin
        # matches the runtime, as on main since 0.81 (upstream: block/buzz-app#5295).
        patches = if match then final.lib.subtractLists oldCargoPatches oldPatches else oldPatches;
        # main may already drop /usr/bin/printenv (block/buzz-app#2417).
        # Skippy's crates.io skippy-native-runtime (MeshLLM 0.81) has no
        # RUNTIME_VERSION file; its release is the crate version.
        # tracking: NixOS/nixpkgs#577918
        postPatch =
          builtins.replaceStrings
            [
              "--replace-fail /usr/bin/printenv"
              "runtimeVersion=$(cat \"$cargoDepsCopy\"/*/skippy-native-runtime-*/RUNTIME_VERSION)"
            ]
            [
              "--replace-quiet /usr/bin/printenv"
              "runtimeVersion=$(sed -n 's/^version = \"\\(.*\\)\"$/\\1/p' \"$cargoDepsCopy\"/*/skippy-native-runtime-*/Cargo.toml | head -n 1)"
            ]
            old.postPatch;
        # MeshLLM 0.81's crates bring tokenizers' onig_sys, which wants the
        # system oniguruma (RUSTONIG_SYSTEM_LIBONIG on darwin).
        # tracking: NixOS/nixpkgs#577918
        buildInputs = (old.buildInputs or [ ]) ++ [ final.oniguruma ];
        # Expects the debug-build service names; nixpkgs tests the release profile.
        # tracking: kleinbem/nix-packages#439
        checkFlags =
          (old.checkFlags or [ ])
          ++ [
            "--skip=federated_identity::store::tests::only_me_reads_buzz_apps_records_and_both_keep_their_own"
          ]
          # Reads $USER, which the darwin sandbox doesn't set (tracking: kleinbem/nix-packages#447).
          ++ final.lib.optionals final.stdenv.hostPlatform.isDarwin [
            "--skip=update_channels::tests::a_bundle_this_user_cannot_move_stays_manual"
          ];
        cargoDeps = final.rustPlatform.fetchCargoVendor {
          name = "buzz-app-vendor";
          inherit src;
          patches = cargoPatches;
          hash = cargoHash;
        };
        pnpmDeps = old.pnpmDeps.overrideAttrs {
          inherit src;
          outputHash = pnpmHash;
          outputHashAlgo = "sha256";
        };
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
