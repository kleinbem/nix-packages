# nixpkgs' mesh-llm packages, built from a MeshLLM commit instead of a release.
#
# Everything comes from the nixpkgs checkout; this only swaps the sources.
# Inputs pinned by a commit (MeshLLM, llama.cpp) or a lockfile (Cargo.lock)
# need no hash. The console's pnpm dependencies are the one exception, so
# run.sh learns their hash first (pnpmHash = "" makes Nix print it).
{
  nixpkgs,
  rev,
  # The llama.cpp release number (its bNNNNN tag), which the library reports.
  llamaCppBuild,
  pnpmHash ? "",
  # nixpkgs config, e.g. CUDA for the GPU runner:
  # { allowUnfree = true; cudaSupport = true; cudaCapabilities = [ "8.7" ]; }
  config ? { },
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

  meshLlmSrc = github "Mesh-LLM" "mesh-llm" rev;
  meshCargo = builtins.fromTOML (builtins.readFile "${meshLlmSrc}/Cargo.toml");

  # Pre-split MeshLLM carries llama.cpp's pin in-tree (third_party/llama.cpp
  # before 0.79, skippy/llama_cpp after); post-split (Mesh-LLM/mesh-llm#3193)
  # drops skippy/ and pins the Mesh-LLM/skippy release commit in
  # scripts/skippy-pin.sh, with the crates from crates.io.
  llamaPins = builtins.filter builtins.pathExists [
    "${meshLlmSrc}/skippy/llama_cpp/upstream.txt"
    "${meshLlmSrc}/third_party/llama.cpp/upstream.txt"
  ];
  inTreeSkippy = llamaPins != [ ];

  # The runtime's attribute: skippy-native-runtime since the prep branch for
  # 0.79 renamed it after upstream, mesh-llm-native-runtime before.
  runtimeAttr =
    pkgs': if pkgs' ? skippy-native-runtime then "skippy-native-runtime" else "mesh-llm-native-runtime";

  preSplitOverlays = [
    (final: prev: {
      ${runtimeAttr prev} = prev.${runtimeAttr prev}.overrideAttrs (old: {
        # mesh-llm --version reports the workspace version, which versionCheckHook checks.
        version = meshCargo.workspace.package.version;
        src = github "ggml-org" "llama.cpp" (final.lib.trim (builtins.readFile (builtins.head llamaPins)));
        passthru =
          old.passthru
          // {
            inherit meshLlmSrc llamaCppBuild;
          }
          # Upstream's automation tool (newer packages): its cargo hash is pinned
          # to one release, so take its dependencies from the lockfile as well.
          // final.lib.optionalAttrs (old.passthru ? automation) {
            automation = old.passthru.automation.overrideAttrs {
              src = meshLlmSrc;
              cargoDeps = final.rustPlatform.importCargoLock { lockFile = "${meshLlmSrc}/Cargo.lock"; };
            };
          };
      });

      mesh-llm = prev.mesh-llm.overrideAttrs (old: {
        cargoDeps = final.rustPlatform.importCargoLock { lockFile = "${meshLlmSrc}/Cargo.lock"; };
        pnpmDeps = old.pnpmDeps.overrideAttrs {
          outputHash = pnpmHash;
          outputHashAlgo = "sha256";
        };
      });
    })
  ];

  postSplitOverlays =
    let
      pinScript = "${meshLlmSrc}/scripts/skippy-pin.sh";
      pinRev =
        if builtins.pathExists pinScript then
          builtins.match ''.*pin_rev="([0-9a-f]{40})".*'' (builtins.readFile pinScript)
        else
          null;
      # Branch commits before the release layout pinned Skippy as a git dependency.
      cargoRev = meshCargo.workspace.dependencies.skippy-native-runtime.rev or null;
      # Since Mesh-LLM/mesh-llm#3410 the crates track Skippy main and only
      # Cargo.lock holds the commit.
      lockSource =
        (builtins.head (
          builtins.filter (p: p.name == "skippy-ffi") (
            (builtins.fromTOML (builtins.readFile "${meshLlmSrc}/Cargo.lock")).package
            ++ [ { name = "skippy-ffi"; } ]
          )
        )).source or "";
      lockRev = builtins.match "git\\+https://github.com/Mesh-LLM/skippy[^#]*#([0-9a-f]{40})" lockSource;
      skippyRev =
        if pinRev != null then
          builtins.head pinRev
        else if cargoRev != null then
          cargoRev
        else if lockRev != null then
          builtins.head lockRev
        else
          throw "MeshLLM ${rev} has neither llama.cpp upstream.txt nor a Skippy pin (scripts/skippy-pin.sh, Cargo.toml or Cargo.lock)";
      skippySrc = github "Mesh-LLM" "skippy" skippyRev;
      # Only commits that serve Skippy's ONNX models (Mesh-LLM/mesh-llm#3305) link ONNX Runtime.
      onnx =
        final:
        final.lib.optionalAttrs (builtins.any (package: package.name == "ort-sys")
          (builtins.fromTOML (builtins.readFile "${meshLlmSrc}/Cargo.lock")).package
        ) (import ../skippy/onnx.nix final);
    in
    [
      (import ../skippy/overlay.nix { inherit skippySrc llamaCppBuild; })
      (final: prev: {
        mesh-llm = prev.mesh-llm.overrideAttrs (old: {
          version = meshCargo.workspace.package.version;
          src = meshLlmSrc;
          cargoDeps = final.rustPlatform.importCargoLock {
            lockFile = "${meshLlmSrc}/Cargo.lock";
            allowBuiltinFetchGit = true;
          };
          cargoTestFlags = [ "--workspace" ];
          # As for skippy: ONNX Runtime's cpuinfo writes to stderr on aarch64-linux
          # in the sandbox (pytorch/cpuinfo#143), which these tests expect empty.
          checkFlags =
            final.lib.optionals
              (onnx final ? env && final.stdenv.hostPlatform.isLinux && final.stdenv.hostPlatform.isAarch64)
              [
                "--skip=compiled_build_contract_needs_no_runtime_or_user_state"
                "--skip=status_json_prints_the_node_payloads"
                "--skip=completions_set_up_no_logging_and_report_no_usage"
                "--skip=long_help_flag_matches_the_help_subcommand"
                "--skip=long_help_omits_internal_redaction_invariants"
                "--skip=short_help_flag_keeps_the_compact_template"
              ];
          # The shell completion tests run compgen, which stdenv's bash lacks.
          nativeCheckInputs = (old.nativeCheckInputs or [ ]) ++ [ final.bashInteractive ];
          buildInputs = final.lib.unique ((old.buildInputs or [ ]) ++ (onnx final).buildInputs or [ ]);
          env = (old.env or { }) // (onnx final).env or { };
          # Skippy's runtime-loading tests moved out of this workspace; leaving
          # MESH_LLM_NATIVE_RUNTIME_BUNDLE_DIR set trips mesh-llm-commands'
          # discovery tests (upstream: Mesh-LLM/mesh-llm#3193).
          preCheck = ''
            patchShebangs scripts
            export CARGO_PROFILE_DEV_DEBUG=0
          '';
          pnpmDeps = old.pnpmDeps.overrideAttrs {
            src = meshLlmSrc;
            outputHash = pnpmHash;
            outputHashAlgo = "sha256";
          };
        });
      })
    ];

  pkgs = import nixpkgs {
    overlays = if inTreeSkippy then preSplitOverlays else postSplitOverlays;
    inherit config;
  };

  # The 1 MB model of nixpkgs' NixOS test.
  model = pkgs.fetchurl {
    url = "https://huggingface.co/ggml-org/models-moved/resolve/499bc8821c6b12b4e53c5bffcb21ec206f212d81/tinyllamas/stories260K.gguf";
    hash = "sha256-Jwy6G9UQn0LQM1D2BAYCRWBGTbFzwOOH2R8EJtO9JW0=";
  };

  # The hosts a program tries to reach while it starts serving the model, seen
  # through a local proxy that refuses every connection. A host missing from
  # `expected` fails the build; a listed host not seen is only reported, since
  # timing decides which requests fall inside the window.
  startupHosts =
    {
      name,
      package,
      # Starts serving in the background with the API on 127.0.0.1:19337.
      serve,
      expected,
    }:
    pkgs.runCommand "${name}-startup-hosts"
      {
        nativeBuildInputs = [
          package
          pkgs.python3
          pkgs.curl
          pkgs.cacert
        ];
        meta.platforms = pkgs.lib.platforms.linux;
      }
      ''
        export HOME=$TMPDIR/home XDG_CACHE_HOME=$TMPDIR/cache XDG_CONFIG_HOME=$TMPDIR/config
        export XDG_STATE_HOME=$TMPDIR/state
        mkdir -p $HOME/.mesh-llm

        python3 -I ${./proxy.py} 18080 --refuse > proxy.log 2>&1 &
        proxy=$!
        export HTTPS_PROXY=http://127.0.0.1:18080 HTTP_PROXY=http://127.0.0.1:18080
        export ALL_PROXY=$HTTPS_PROXY NO_PROXY=127.0.0.1,localhost
        ${serve} > serve.log 2>&1 &
        pid=$!
        for _ in $(seq 360); do
          curl -fsS --noproxy '*' http://127.0.0.1:19337/v1/models 2>/dev/null | grep -q '"id"' && break
          kill -0 $pid || { cat serve.log; echo "${name} exited before serving" >&2; exit 1; }
          sleep 0.5
        done
        curl -fsS --noproxy '*' http://127.0.0.1:19337/v1/models | grep -q '"id"' \
          || { cat serve.log; echo "${name} did not serve the model" >&2; exit 1; }
        # Requests made after readiness count too.
        sleep 20
        kill -INT $pid; timeout 30 tail --pid=$pid -f /dev/null || true
        kill $proxy

        # Hosts only; the iroh relay names are the mesh's own and may change.
        # Since iroh 1.4 its relay and net-report traffic ignores the proxy;
        # what shows is the DNS-over-HTTPS fallback of iroh's resolver
        # (n0-dns-resolver's public resolvers), queried when the system has
        # no working nameserver, as in the sandbox.
        awk '{ print $3 }' proxy.log \
          | sed -E 's|^https?://||; s|[:/].*||; s|.*\.iroh\.link\.?$|<iroh relays>|; s|^(1\.1\.1\.1\|8\.8\.8\.8\|9\.9\.9\.9)$|<public DNS fallback>|' \
          | LC_ALL=C sort -u > $out
        new=$(LC_ALL=C comm -13 ${expected} $out)
        gone=$(LC_ALL=C comm -23 ${expected} $out)
        [ -z "$gone" ] || echo "not contacted this time: $gone"
        if [ -n "$new" ]; then
          echo "${name} contacts new hosts at startup:" $new >&2
          exit 1
        fi
      '';
  runtimeTests =
    if (pkgs.skippy.tests or { }) ? runtime-rocm then pkgs.skippy.tests else pkgs.mesh-llm.tests;
  meshDev = pkgs.callPackage ../../pkgs/mesh-dev/package.nix { };
in
{
  inherit (pkgs) mesh-llm;
  native-runtime = pkgs.${runtimeAttr pkgs};
  client-ready = pkgs.mesh-llm.tests.client-ready;
  nixos = pkgs.nixosTests.mesh-llm;
  # Build-only: the GPU runtimes need no GPU to build (runtime-cuda needs allowUnfree).
  # Their tests moved from mesh-llm to skippy when the packages were split.
  inherit (runtimeTests) runtime-rocm;
  runtime-cuda = runtimeTests.runtime-cuda or null;

  # Runs mesh-dev's 5 declarative live E2E suites (96 steps) against the freshly
  # built mesh-llm binary: inference endpoints, MCP, stapled HTTP, request_transform,
  # openai_exchange, backpressure, startup grace, and security boundaries.
  plugin-contract =
    pkgs.runCommand "mesh-llm-plugin-contract"
      {
        nativeBuildInputs = [
          pkgs.mesh-llm
          meshDev
          # WORKAROUND(mesh-llm): plain-HTTP plugin health probes fail without a system CA
          # bundle (upstream: Mesh-LLM/mesh-llm#3196). Drop once #3196 lands in a release.
          pkgs.cacert
        ];
        meta.platforms = pkgs.lib.platforms.linux;
      }
      ''
        set -o pipefail
        export HOME=$TMPDIR/home XDG_CONFIG_HOME=$TMPDIR/config
        export XDG_CACHE_HOME=$TMPDIR/cache XDG_DATA_HOME=$TMPDIR/data
        mesh-dev test-suite \
          --mesh-llm ${pkgs.lib.getExe pkgs.mesh-llm} \
          --archive ${meshDev}/share/mesh-dev/mesh-dev.tar.gz \
          ${meshDev}/share/mesh-dev/suites/*.toml \
          | tee $out
      '';

  # `mesh-llm goose` against nixpkgs' Goose: mesh-llm writes Goose's custom
  # provider and MCP extension, then starts `goose session`; a shim turns that
  # into one non-interactive turn. Catches a change in either side's formats.
  goose =
    pkgs.runCommand "mesh-llm-goose"
      {
        nativeBuildInputs = [
          pkgs.mesh-llm
          pkgs.curl
          pkgs.cacert
          pkgs.jq
        ];
        meta.platforms = pkgs.lib.platforms.linux;
      }
      ''
        export HOME=$TMPDIR/home XDG_CONFIG_HOME=$TMPDIR/home/.config XDG_CACHE_HOME=$TMPDIR/cache
        # A short answer: the 1 MB model would otherwise write until the output limit.
        export XDG_STATE_HOME=$TMPDIR/state GOOSE_DISABLE_KEYRING=1 GOOSE_MAX_TOKENS=32
        mkdir -p $HOME/.mesh-llm shim
        printf 'version = 1\n\n[[models]]\nmodel = "%s"\nctx_size = 8192\n' ${model} > $HOME/.mesh-llm/config.toml
        cat > shim/goose <<SHIM
        #!${pkgs.runtimeShell}
        [ "\$1" = session ] && shift
        exec ${pkgs.lib.getExe pkgs.goose-cli} run --no-session --no-profile --max-turns 1 --text "Once upon a time" "\$@"
        SHIM
        chmod +x shim/goose

        mesh-llm serve --log-format json --port 19337 --bind-port 17842 > serve.log 2>&1 &
        pid=$!
        for _ in $(seq 360); do
          curl -fsS http://127.0.0.1:19337/v1/models 2>/dev/null | grep -q '"id"' && break
          kill -0 $pid || { cat serve.log; echo "mesh-llm exited before serving" >&2; exit 1; }
          sleep 0.5
        done
        PATH=$PWD/shim:$PATH timeout 600 mesh-llm goose --port 19337 > goose.log 2>&1 \
          || { cat goose.log; echo "mesh-llm goose failed" >&2; exit 1; }
        kill -INT $pid; timeout 30 tail --pid=$pid -f /dev/null || true

        provider=$HOME/.config/goose/custom_providers/mesh.json
        jq -e '.engine == "openai" and .base_url == "http://localhost:19337"' $provider > /dev/null \
          || { cat $provider; echo "unexpected Goose provider" >&2; exit 1; }
        grep -q 'type: streamable_http' $HOME/.config/goose/config.yaml \
          || { cat $HOME/.config/goose/config.yaml; echo "no MCP extension in Goose's config" >&2; exit 1; }
        grep -q 'route=chat_completions' serve.log \
          || { tail -40 serve.log; echo "Goose sent no chat request to mesh-llm" >&2; exit 1; }
        tail -c 2000 goose.log > $out
      '';

  network = startupHosts {
    name = "mesh-llm";
    package = pkgs.mesh-llm;
    serve = ''
      printf 'version = 1\n\n[[models]]\nmodel = "%s"\n' ${model} > $HOME/.mesh-llm/config.toml
      mesh-llm serve --log-format json --port 19337 --console 13131 --bind-port 17842'';
    expected = ./expected-hosts.txt;
  };
}
// pkgs.lib.optionalAttrs (pkgs ? skippy) {
  # Skippy, released with MeshLLM (our nixpkgs PR has it before 0.79).
  inherit (pkgs) skippy;
  network-skippy = startupHosts {
    name = "skippy";
    package = pkgs.skippy;
    serve = "skippy serve --model ${model} --bind-addr 127.0.0.1:19337";
    expected = ./expected-hosts-skippy.txt;
  };
}
