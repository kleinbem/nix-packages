# nixpkgs' buzz-app (NixOS/nixpkgs#577918), built from the newest block/buzz-app
# release tag, previews included, instead of the stable release it packages.
# scripts/update-buzz-app-preview.sh moves source.json forward.
{
  lib,
  buzz-app,
  fetchFromGitHub,
  rustPlatform,
}:

let
  info = lib.importJSON ./source.json;
  src = fetchFromGitHub {
    owner = "block";
    repo = "buzz-app";
    inherit (info) tag hash;
  };
in
buzz-app.overrideAttrs (
  old:
  let
    # The 0.80 bump patch, until the tag pins a MeshLLM matching nixpkgs'
    # (https://github.com/block/buzz-app/pull/4209).
    cargoPatches = if info.meshMatch then [ ] else old.cargoPatches or [ ];
  in
  {
    inherit (info) version;
    inherit src;
    patches = lib.subtractLists (old.cargoPatches or [ ]) (old.patches or [ ]) ++ cargoPatches;
    # Newer tags may already run printenv from PATH
    # (https://github.com/block/buzz-app/pull/2417).
    postPatch =
      builtins.replaceStrings
        [ "--replace-fail /usr/bin/printenv" ]
        [ "--replace-quiet /usr/bin/printenv" ]
        (old.postPatch or "");
    cargoDeps = rustPlatform.fetchCargoVendor {
      name = "buzz-app-${info.version}-vendor";
      inherit src;
      patches = cargoPatches;
      hash = info.cargoHash;
    };
    pnpmDeps = old.pnpmDeps.overrideAttrs {
      inherit src;
      outputHash = info.pnpmHash;
      outputHashAlgo = "sha256";
    };
    checkFlags = (old.checkFlags or [ ]) ++ [
      # Both spawn /usr/bin/printenv; newer than 1.0.6
      # (https://github.com/block/buzz-app/pull/4438).
      "--skip=agent_env::tests::a_bundled_harness_child_sees_its_list"
      "--skip=host_process::tests::a_device_anthropic_key_never_replaces_the_persons_own_claude_setup"
    ];
    meta = old.meta // {
      description = "${old.meta.description} (newest release tag, previews included)";
    };
  }
)
