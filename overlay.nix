# You can use this file as a nixpkgs overlay. This is useful in the
# case where you don't want to add the whole NUR namespace to your
# configuration.

final: prev:
let
  inherit (prev) lib;
  isReserved = n: n == "lib" || n == "overlays" || n == "modules";
  # The packages of our open nixpkgs PRs come from nix-detour's overlay: it
  # builds them against the final package set and adds their Python packages
  # to every Python set, which an attrset of packages can't.
  prs = import "${import ./locked-input.nix "nix-detour"}/prs.nix" {
    inherit lib;
    prs = ./nixpkgs-prs.json;
  };
  prAttrs = lib.concatMap (entry: entry.attrs) (lib.attrValues prs.entries);
  nurAttrs = import ./default.nix { pkgs = prev; };
  prPackages = prs.overlay final prev;

  # berd 0.6.5's sherpa-onnx-sys 1.12.40 bindings segfault against sherpa-onnx 2.x
  # (parakeet speech-to-text); build it on 1.13.8 until a berd release moves to 2.x
  # (no-link: not yet reported to block/berd).
  sherpa-onnx-1 =
    (import (builtins.fetchTarball {
      url = "https://github.com/NixOS/nixpkgs/archive/c555305170f8bdcc9d420912c04cdf3d6d61d08c.tar.gz";
      sha256 = "sha256-P2MPChVGraSc3Lt8RCUpTwu07reSinLxqmVV/rzq2io=";
    }) { inherit (final.stdenv.hostPlatform) system; }).sherpa-onnx;
  # Attribute names must not depend on package versions: that recurses.
  berd = lib.optionalAttrs (prPackages ? berd) {
    berd =
      if lib.versionAtLeast prev.sherpa-onnx.version "2" then
        prPackages.berd.override { sherpa-onnx = sherpa-onnx-1; }
      else
        prPackages.berd;
  };
in
prPackages // berd // lib.filterAttrs (n: _: !isReserved n && !lib.elem n prAttrs) nurAttrs
