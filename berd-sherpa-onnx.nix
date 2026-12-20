# berd 0.6.5's sherpa-onnx-sys 1.12.40 bindings segfault against sherpa-onnx 2.x
# (parakeet speech-to-text); build it on 1.13.8 until a berd release moves to 2.x
# (tracking: kleinbem/nix-packages#467). Shared by overlay.nix and default.nix.
pkgs: berd:
if pkgs.lib.versionAtLeast pkgs.sherpa-onnx.version "2" then
  berd.override {
    inherit
      (import (builtins.fetchTarball {
        url = "https://github.com/NixOS/nixpkgs/archive/c555305170f8bdcc9d420912c04cdf3d6d61d08c.tar.gz";
        sha256 = "sha256-P2MPChVGraSc3Lt8RCUpTwu07reSinLxqmVV/rzq2io=";
      }) { inherit (pkgs.stdenv.hostPlatform) system; })
      sherpa-onnx
      ;
  }
else
  berd
