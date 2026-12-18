# nixpkgs' buzz-app (NixOS/nixpkgs#577918), built from the newest block/buzz-app
# release tag, previews included, instead of the stable release it packages.
# scripts/update-buzz-app-preview.sh moves source.json forward.
{
  lib,
  stdenv,
  buzz-app,
  # The newer runtime (MeshLLM 0.81, NixOS/nixpkgs#601200), used while the tag
  # pins a MeshLLM that matches it (source.json's meshMatch).
  skippy-native-runtime,
  fetchFromGitHub,
  oniguruma,
  rustPlatform,
}:

let
  info = lib.importJSON ./source.json;
  src = fetchFromGitHub {
    owner = "block";
    repo = "buzz-app";
    inherit (info) tag hash;
  };
  base = if info.meshMatch then buzz-app.override { inherit skippy-native-runtime; } else buzz-app;
  overrides = import ./overrides.nix {
    inherit
      lib
      stdenv
      oniguruma
      rustPlatform
      src
      ;
    inherit (info) cargoHash pnpmHash meshMatch;
    vendorName = "buzz-app-${info.version}-vendor";
  };
in
base.overrideAttrs (
  old:
  overrides old
  // {
    inherit (info) version;
    meta = old.meta // {
      description = "${old.meta.description} (newest release tag, previews included)";
    };
  }
)
