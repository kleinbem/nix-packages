# What a crate graph with ort-sys needs, for skippy and for mesh-llm: nixpkgs'
# ONNX Runtime instead of the prebuilt one its build script downloads, OpenSSL
# for that build script's native-tls on Linux, and oniguruma for the onig
# feature of skippy-onnx's tokenizers.
final: {
  buildInputs = [
    final.onnxruntime
    final.oniguruma
  ]
  ++ final.lib.optional final.stdenv.hostPlatform.isLinux final.openssl;
  env = {
    ORT_LIB_LOCATION = "${final.lib.getLib final.onnxruntime}/lib";
    ORT_PREFER_DYNAMIC_LINK = "1";
  };
}
