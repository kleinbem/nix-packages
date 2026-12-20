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

  # Attribute names must not depend on package versions: that recurses.
  # Also covers berd from nixpkgs itself once its PR merges (tracking: NixOS/nixpkgs#580616).
  berd = lib.optionalAttrs (prPackages ? berd || prev ? berd) {
    berd = import ./berd-sherpa-onnx.nix prev (prPackages.berd or prev.berd);
  };
in
prPackages // berd // lib.filterAttrs (n: _: !isReserved n && !lib.elem n prAttrs) nurAttrs
