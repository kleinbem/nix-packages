{
  lib,
  rustPlatform,
  fetchFromGitHub,
  cacert,
  stdenv,
  pkg-config,
  aws-lc,
}:

let
  # Buzz main removed this crate; stays on the last release that has it.
  # upstream: block/buzz#10347 tracking: kleinbem/nix-packages#446
  buzzSource = import ../buzz/source.nix {
    inherit fetchFromGitHub;
    sourceFile = ../buzz/agent-source.json;
  };
in
rustPlatform.buildRustPackage {
  pname = "buzz-agent";
  inherit (buzzSource) version src cargoHash;

  cargoBuildFlags = [
    "--package=buzz-agent"
    "--bin=buzz-agent"
  ];

  cargoTestFlags = [
    "--package=buzz-agent"
  ];

  checkFlags = [
    # Test executes the `buzz-agent` binary via `.env_clear()`, which strips `SSL_CERT_FILE`
    # and fails TLS root initialization inside the Nix build sandbox.
    "--skip=cli_signin_aliases_reuse_legacy_cache_without_runtime_configuration"
  ];

  # nixpkgs makes aws-lc-sys link the system AWS-LC (AWS_LC_SYS_USE_SYSTEM=1).
  nativeBuildInputs = [ pkg-config ];
  buildInputs = [ aws-lc ];

  nativeCheckInputs = [ cacert ];

  env = lib.optionalAttrs (stdenv.hostPlatform.isDarwin && stdenv.hostPlatform.isAarch64) {
    # Avoid nondeterministic LC_UUIDs emitted by ld64 on arm64.
    RUSTFLAGS = "-C link-arg=-Wl,-no_uuid";
  };

  preBuild = ''
    # Remap transient Nix build paths for reproducible output.
    export RUSTFLAGS="--remap-path-prefix=$NIX_BUILD_TOP=/build ''${RUSTFLAGS:-}"
    export NIX_CFLAGS_COMPILE="-ffile-prefix-map=$NIX_BUILD_TOP=/build ''${NIX_CFLAGS_COMPILE:-}"
  '';

  postInstall = ''
    # Remove test-only binaries if any were installed
    rm -f $out/bin/fake-mcp $out/bin/lock-holder $out/bin/auth-worker
  '';

  meta = {
    description = "Minimal, unbreakable ACP-compliant agent for the Buzz workspace";
    homepage = "https://github.com/block/buzz";
    license = lib.licenses.asl20;
    mainProgram = "buzz-agent";
    maintainers = [ ];
    platforms = lib.platforms.linux ++ lib.platforms.darwin;
  };
}
