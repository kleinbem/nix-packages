{
  lib,
  rustPlatform,
  fetchFromGitHub,
  cacert,
  stdenv,
  pkg-config,
  aws-lc,
  util-linux,
}:

let
  buzzSource = import ../buzz/source.nix { inherit fetchFromGitHub; };
in
rustPlatform.buildRustPackage {
  pname = "buzz-cli";
  inherit (buzzSource) version src cargoHash;

  cargoBuildFlags = [
    "--package=buzz-cli"
    "--bin=buzz"
  ];

  cargoTestFlags = [
    "--package=buzz-cli"
  ];

  # nixpkgs makes aws-lc-sys link the system AWS-LC (AWS_LC_SYS_USE_SYSTEM=1).
  nativeBuildInputs = [ pkg-config ];
  buildInputs = [ aws-lc ];

  nativeCheckInputs = [ cacert ];

  postPatch = lib.optionalString stdenv.hostPlatform.isLinux ''
    # A unit test checks its child with /bin/kill, which the sandbox lacks.
    # upstream: block/buzz#9530
    # tracking: kleinbem/nix-packages#295
    substituteInPlace crates/buzz-cli/src/desktop_provider/ownership.rs \
      --replace-quiet '"/bin/kill"' '"${lib.getExe' util-linux "kill"}"'

    # Some tests run the CLI with env_clear(), which drops SSL_CERT_FILE, and the
    # sandbox has no /etc/ssl. no-link: sandbox-only, Darwin uses its trust store.
    for test in $(grep -l 'env_clear()' crates/buzz-cli/tests/*.rs); do
      substituteInPlace "$test" --replace-fail '.env_clear()' \
        '.env_clear().env("SSL_CERT_FILE", std::env::var_os("SSL_CERT_FILE").unwrap_or_default())'
    done
  '';

  env = lib.optionalAttrs (stdenv.hostPlatform.isDarwin && stdenv.hostPlatform.isAarch64) {
    RUSTFLAGS = "-C link-arg=-Wl,-no_uuid";
  };

  preBuild = ''
    export RUSTFLAGS="--remap-path-prefix=$NIX_BUILD_TOP=/build ''${RUSTFLAGS:-}"
    export NIX_CFLAGS_COMPILE="-ffile-prefix-map=$NIX_BUILD_TOP=/build ''${NIX_CFLAGS_COMPILE:-}"
  '';

  meta = {
    description = "Agent-first CLI for the Buzz relay and workspace";
    homepage = "https://github.com/block/buzz";
    license = lib.licenses.asl20;
    mainProgram = "buzz";
    maintainers = [ ];
    platforms = lib.platforms.linux ++ lib.platforms.darwin;
  };
}
