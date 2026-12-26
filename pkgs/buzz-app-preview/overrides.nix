# What nixpkgs' buzz-app recipe (NixOS/nixpkgs#577918) needs for newer
# block/buzz-app sources than its release; buzz-app-preview and
# canary/buzz-app share it. Returns an overrideAttrs function.
{
  lib,
  stdenv,
  oniguruma,
  rustPlatform,
  src,
  # The cargo vendor's name, and the dependency hashes for src.
  vendorName,
  cargoHash,
  pnpmHash,
  # true when src pins a MeshLLM matching the skippy-native-runtime it is
  # built with (canary/buzz-app/mesh-match.sh): MeshLLM 0.81 or newer.
  meshMatch,
}:

old:
let
  oldCargoPatches = old.cargoPatches or [ ];
  oldPatches = old.patches or [ ];
  # The recipe's MeshLLM bump patch, dropped while buzz-app's own pin matches
  # the runtime, as since 0.81 (upstream: block/buzz-app#5295).
  cargoPatches = if meshMatch then [ ] else oldCargoPatches;

  # [ from to ] pairs for postPatch.
  postPatchFixes = [
    # Newer sources may already run printenv from PATH
    # (https://github.com/block/buzz-app/pull/2417, /pull/4438).
    # tracking: NixOS/nixpkgs#577918
    [
      "--replace-fail /usr/bin/printenv"
      "--replace-quiet /usr/bin/printenv"
    ]
    [
      "--replace-fail '\"/usr/bin/printenv\"'"
      "--replace-quiet '\"/usr/bin/printenv\"'"
    ]
  ]
  # Skippy's crates.io skippy-native-runtime (MeshLLM 0.81) has no
  # RUNTIME_VERSION file; its release is the crate version.
  # tracking: NixOS/nixpkgs#577918
  ++ lib.optional meshMatch [
    "runtimeVersion=$(cat \"$cargoDepsCopy\"/*/skippy-native-runtime-*/RUNTIME_VERSION)"
    "runtimeVersion=$(sed -n 's/^version = \"\\(.*\\)\"$/\\1/p' \"$cargoDepsCopy\"/*/skippy-native-runtime-*/Cargo.toml | head -n 1)"
  ];
in
{
  inherit src;
  patches = if meshMatch then lib.subtractLists oldCargoPatches oldPatches else oldPatches;
  postPatch = builtins.replaceStrings (map lib.head postPatchFixes) (map lib.last postPatchFixes) (
    old.postPatch or ""
  );
  # MeshLLM 0.81's crates bring tokenizers' onig_sys, which wants the system
  # oniguruma (RUSTONIG_SYSTEM_LIBONIG on darwin).
  # tracking: NixOS/nixpkgs#577918
  buildInputs = (old.buildInputs or [ ]) ++ lib.optional meshMatch oniguruma;
  checkFlags =
    (old.checkFlags or [ ])
    # Expects the debug-build service names; nixpkgs tests the release profile.
    # upstream: block/buzz-app#5876
    # tracking: kleinbem/nix-packages#439
    ++ [
      "--skip=federated_identity::store::tests::only_me_reads_buzz_apps_records_and_both_keep_their_own"
    ]
    # Reads $USER, which the darwin sandbox doesn't set (tracking: kleinbem/nix-packages#447).
    # ffmpeg_install attempts a download/installer prompt in the darwin sandbox (tracking: kleinbem/nix-packages#463).
    ++ lib.optionals stdenv.hostPlatform.isDarwin [
      "--skip=update_channels::tests::a_bundle_this_user_cannot_move_stays_manual"
      "--skip=ffmpeg_install::tests::older_unmanaged_ffmpeg_is_replaced_and_rechecked"
    ];
  cargoDeps = rustPlatform.fetchCargoVendor {
    name = vendorName;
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
