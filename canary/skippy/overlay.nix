# Shared overlay overriding nixpkgs' skippy-native-runtime, skippy and
# skippy-tools from a Mesh-LLM/skippy source tree. Used by both canary/skippy
# and post-split canary/mesh-llm.
{
  skippySrc,
  llamaCppBuild,
}:

let
  github =
    owner: repo: rev:
    builtins.fetchTree {
      type = "github";
      inherit owner repo rev;
    }
    // {
      name = "source";
    };

  # Only commits with the ONNX crate (Mesh-LLM/skippy#352) link ONNX Runtime.
  onnx =
    final:
    final.lib.optionalAttrs (builtins.pathExists "${skippySrc}/crates/skippy-onnx") (
      import ./onnx.nix final
    );
in
final: prev: {
  skippy-native-runtime = prev.skippy-native-runtime.overrideAttrs (
    old:
    let
      inherit (old.passthru) backend;
      gpuBackendLib =
        {
          cuda = "libggml-cuda.so";
          rocm = "libggml-hip.so";
        }
        .${backend} or null;
    in
    {
      version =
        (builtins.fromTOML (builtins.readFile "${skippySrc}/Cargo.toml")).workspace.package.version;
      src = github "ggml-org" "llama.cpp" (
        final.lib.trim (builtins.readFile "${skippySrc}/llama_cpp/upstream.txt")
      );
      postPatch = ''
        llamaDir=${skippySrc}/llama_cpp
        patchDir=$llamaDir/patches
        queue=()
        for p in "$patchDir"/*.patch; do
          [ -e "$p" ] && queue+=("$p")
        done
        for set in model_support generated; do
          if [ -f "$patchDir/$set/series" ]; then
            while IFS= read -r p || [ -n "$p" ]; do
              p=''${p%$'\r'}
              [[ -z "$p" || "$p" == \#* ]] && continue
              queue+=("$patchDir/$set/$p")
            done < "$patchDir/$set/series"
          fi
        done
        if (( ''${#queue[@]} > 0 )); then
          git init -q
          git add -A
          gitArgs=(-c user.name=nixbld -c user.email=nixbld@localhost -c core.hooksPath=/dev/null -c gc.auto=0)
          git "''${gitArgs[@]}" commit -q --no-gpg-sign -m base
          git "''${gitArgs[@]}" am -q --3way --no-gpg-sign "''${queue[@]}"
          rm -rf .git
        fi

        appendToVar cmakeFlags "-DLLAMA_BUILD_COMMIT=$(head -c 7 $llamaDir/upstream.txt)"
      '';
      preFixup = ''
        packageNativeRuntime() {
          cp -r ${skippySrc} skippy && chmod -R u+w skippy
          ${final.lib.optionalString (gpuBackendLib != null) ''
            NIX_LDFLAGS+=" -rpath $(patchelf --print-rpath $out/lib/ggml-backends/${gpuBackendLib})"
          ''}
          ${final.lib.optionalString (backend == "cuda") ''
            export CUDA_LIBRARY_PATH=${final.cudaPackages.cuda_cudart}/lib
            export SKIPPY_CUDA_LICENSE_FILE=${final.cudaPackages.cuda_cudart}/LICENSE
            export LLAMA_STAGE_CUDA_ARCHITECTURES="${final.cudaPackages.flags.cmakeCudaArchitecturesString}"
          ''}
          ${final.lib.optionalString (backend == "rocm") ''
            export HIPCC=${final.rocmPackages.clr}/bin/hipcc
            export LLAMA_STAGE_AMDGPU_TARGETS="${
              let
                hipFlags = builtins.filter (final.lib.hasPrefix "-DCMAKE_HIP_ARCHITECTURES") (
                  old.cmakeFlags or [ ]
                );
              in
              if hipFlags != [ ] then
                final.lib.last (final.lib.splitString "=" (builtins.head hipFlags))
              else
                final.lib.concatStringsSep ";" (
                  final.rocmPackages.clr.localGpuTargets or final.rocmPackages.clr.gpuTargets
                )
            }"
          ''}
          export SKIPPY_NATIVE_RUNTIME_RANK=1000
          export LLAMA_WORKDIR=$NIX_BUILD_TOP/source
          mkdir -p core && cp -P $out/lib/lib*${final.stdenv.hostPlatform.extensions.sharedLibrary}* core/
          LLAMA_STAGE_BUILD_DIR=$PWD/core \
            bash skippy/scripts/package-native-runtime.sh --backend ${backend} \
              --keep-runpath --no-model-package-tool --out $out/share/mesh-llm/runtimes \
              --id-suffix nixpkgs
          rm -f $out/share/mesh-llm/runtimes/*.tar.gz*
        }
        postFixupHooks+=(packageNativeRuntime)
      '';
      passthru = old.passthru // {
        inherit llamaCppBuild skippySrc;
        automation = null;
      };
    }
  );

  skippy = prev.skippy.overrideAttrs (old: {
    version =
      (builtins.fromTOML (builtins.readFile "${skippySrc}/Cargo.toml")).workspace.package.version;
    src = skippySrc;
    cargoDeps = final.rustPlatform.importCargoLock { lockFile = "${skippySrc}/Cargo.lock"; };
    # Skippy after v0.80.5 pulls in tokenizers' onig feature on Darwin.
    buildInputs = final.lib.unique (
      (old.buildInputs or [ ])
      ++ final.lib.optional final.stdenv.hostPlatform.isDarwin final.oniguruma
      ++ (onnx final).buildInputs or [ ]
    );
    env = (old.env or { }) // (onnx final).env or { };
    # WORKAROUND(skippy): upstream: Mesh-LLM/skippy#293 (tracking: kleinbem/nix-packages#378)
    # Local resource planning asks the runtime for its devices, and these
    # tests never load one in a dynamic build. Drop once Mesh-LLM/skippy#293 lands.
    checkFlags =
      (old.checkFlags or [ ])
      ++ [
        "--skip=local_model::tests::local_model_passes_projector_to_shared_stage"
        "--skip=local_model::tests::local_model_uses_verified_identity_and_shared_stage_options"
        "--skip=multi_model::tests::cached_hub_reference_and_local_path_get_the_same_ids_as_single_serve"
      ]
      # The sandbox has no /sys, so on aarch64-linux ONNX Runtime's cpuinfo writes
      # errors to stderr (pytorch/cpuinfo#143), which these tests expect empty.
      ++
        final.lib.optionals
          (onnx final ? env && final.stdenv.hostPlatform.isLinux && final.stdenv.hostPlatform.isAarch64)
          [
            "--skip=example_config_is_one_json_document_on_stdout"
            "--skip=jsonl_error_is_terminal_versioned_event"
            "--skip=jsonl_syntax_error_is_structured_too"
            "--skip=models_list_uses_hugging_face_cache_without_native_runtime_or_network"
          ];
    postInstall =
      builtins.replaceStrings
        [ "MESH_LLM_NATIVE_RUNTIME_BUNDLE_DIR" ]
        [ "SKIPPY_NATIVE_RUNTIME_BUNDLE_DIR" ]
        (old.postInstall or "");
  });

  skippy-tools = prev.skippy-tools.overrideAttrs (old: {
    version =
      (builtins.fromTOML (builtins.readFile "${skippySrc}/Cargo.toml")).workspace.package.version;
    src = skippySrc;
    cargoDeps = final.rustPlatform.importCargoLock { lockFile = "${skippySrc}/Cargo.lock"; };
    buildInputs =
      (old.buildInputs or [ ]) ++ final.lib.optional final.stdenv.hostPlatform.isDarwin final.oniguruma;
    postPatch = builtins.replaceStrings [ "skippy/crates/" ] [ "crates/" ] (old.postPatch or "");
    postInstall =
      builtins.replaceStrings
        [ "MESH_LLM_NATIVE_RUNTIME_BUNDLE_DIR" ]
        [ "SKIPPY_NATIVE_RUNTIME_BUNDLE_DIR" ]
        (old.postInstall or "");
  });
}
