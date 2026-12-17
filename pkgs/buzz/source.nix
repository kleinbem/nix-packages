{
  fetchFromGitHub,
  # agent-source.json pins buzz-acp, buzz-agent and buzz-dev-mcp to
  # desktop-v0.5.30, the last release with those crates; update-buzz-source.sh
  # bumps only source.json. upstream: block/buzz#10347
  # tracking: kleinbem/nix-packages#446
  sourceFile ? ./source.json,
}:
let
  info = builtins.fromJSON (builtins.readFile sourceFile);
in
{
  inherit (info) version cargoHash;
  src = fetchFromGitHub {
    owner = "block";
    repo = "buzz";
    inherit (info) rev hash;
  };
}
