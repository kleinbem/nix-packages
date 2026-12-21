{
  lib,
  buildGoModule,
  fetchFromGitHub,
  runCommand,
  nix-update-script,
}:

# Upstream has no releases or tags yet; the version is the commit's date.
buildGoModule (finalAttrs: {
  pname = "braindump";
  version = "0-unstable-2026-12-21";

  src = fetchFromGitHub {
    owner = "block";
    repo = "braindump";
    rev = "38bb59457589fa38d28d675f0d32c8488da338f9";
    hash = "sha256-grWs4n2m3hQchGkVastLdcfW0zuVDqGujgmx26Fgi0A=";
  };

  vendorHash = "sha256-gM8vBy+1fKOOEh5MUIFJHqtGFp4QZrECF+ZWcIsQ7Ew=";

  subPackages = [ "cmd/braindump" ];

  ldflags = [
    "-s"
    "-w"
  ];

  passthru = {
    tests.empty-home = runCommand "braindump-empty-home-test" { } ''
      # No agent sessions anywhere: the dump is an empty JSON array.
      export HOME=$(mktemp -d)
      ${lib.getExe finalAttrs.finalPackage} --help | grep -qi session
      ${lib.getExe finalAttrs.finalPackage} > out
      grep -q '^\[\]' out || grep -q 'null' out
      touch $out
    '';
    updateScript = nix-update-script { extraArgs = [ "--version=branch" ]; };
  };

  meta = {
    description = "Dumps Claude Code and goose agent session histories as one JSON format";
    homepage = "https://github.com/block/braindump";
    license = lib.licenses.asl20;
    mainProgram = "braindump";
    maintainers = [ lib.maintainers.kleinbem ];
    platforms = lib.platforms.unix;
  };
})
