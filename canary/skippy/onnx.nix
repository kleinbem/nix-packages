# What a crate graph with ort-sys needs, for skippy and for mesh-llm: nixpkgs'
# ONNX Runtime instead of the prebuilt one its build script downloads, OpenSSL
# for that build script's native-tls on Linux, and oniguruma for the onig
# feature of skippy-onnx's tokenizers.
#
# skippy-onnx uses CPU execution on Linux (only macOS enables ort/coreml).
# Under global config.cudaSupport/rocmSupport, final.onnxruntime rebuilds
# opencv, openvino, and onnxruntime from source (exceeding GitHub's 6h timeout;
# tracking: kleinbem/mesh-llm-gpu#19). Take onnxruntime from a plain CPU
# nixpkgs evaluation when GPU flags are set so it substitutes from
# cache.nixos.org directly.
final:
let
  cpuPkgs =
    if (final.config.cudaSupport or false) || (final.config.rocmSupport or false) then
      import final.path (
        {
          localSystem = final.stdenv.buildPlatform.system;
        }
        // final.lib.optionalAttrs (final.stdenv.buildPlatform.system != final.stdenv.hostPlatform.system) {
          crossSystem = final.stdenv.hostPlatform.system;
        }
      )
    else
      final;
in
{
  buildInputs = [
    cpuPkgs.onnxruntime
    final.oniguruma
  ]
  ++ final.lib.optional final.stdenv.hostPlatform.isLinux final.openssl;
  env = {
    ORT_LIB_LOCATION = "${final.lib.getLib cpuPkgs.onnxruntime}/lib";
    ORT_PREFER_DYNAMIC_LINK = "1";
  };
}
