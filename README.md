# nix-packages

Custom package derivations for the kleinbem fleet, structured as a
[NUR](https://github.com/nix-community/NUR)-style repo: `default.nix`
exposes an attrset of packages, `overlay.nix` exposes the same set as a
nixpkgs overlay.

## Packages

Three groups. The first two are the Block AI landscape (goose, Buzz, Berd,
MeshLLM) that this repo stages for nixpkgs and runs in the fleet; the third
is everything else the fleet needs.

### Block

| Attribute | What it is |
|---|---|
| `buzz-cli`, `buzz-acp`, `buzz-agent`, `buzz-dev-mcp`, `git-credential-nostr`, `git-sign-nostr` | The Buzz workspace's Rust crates. `buzz-cli` and the nostr crates follow Buzz main (`pkgs/buzz/source.json`); `buzz-acp`, `buzz-agent` and `buzz-dev-mcp` stay on desktop-v0.5.30 (`pkgs/buzz/agent-source.json`), the last release before Buzz removed them (kleinbem/nix-packages#446). Staged for NixOS/nixpkgs#570552; `buzz-cli` is already in nixpkgs. |
| `aittributor` | Git prepare-commit-msg hook that adds AI agent attribution (block/aittributor). Not in nixpkgs yet; written in nixpkgs form. |
| `lhm` | Merges system, user and repo lefthook configs into one set of git hooks (block/lhm). Not in nixpkgs yet; written in nixpkgs form. |
| `block-review` | LLM code reviewer for git changes, built on Goose (block/review; binary `review`). Not in nixpkgs yet; written in nixpkgs form. |
| `agent-task-queue` | MCP server + `tq` CLI that queue agents' expensive commands so they run one at a time (block/agent-task-queue). Not in nixpkgs yet; written in nixpkgs form. |
| `anchors` | CLI for ANCHORS, Block's requirements-driven development framework for AI agents (block/anchorsmd). Not in nixpkgs yet; written in nixpkgs form. |
| `ai-rules` | Manage AI rules, commands and skills across 11 coding agents from one source (block/ai-rules). Not in nixpkgs yet; written in nixpkgs form. |
| `braindump` | Dumps Claude Code and goose agent session histories as one JSON format (block/braindump). Not in nixpkgs yet; written in nixpkgs form. |
| `codecrucible` | LLM-based security analysis of git repositories with an audit pass and SARIF output (block/codecrucible). Not in nixpkgs yet; written in nixpkgs form. |
| `trailblaze` | AI-driven UI testing framework for Android, iOS and web (block/trailblaze; upstream's uber JAR + launcher). Not in nixpkgs yet; written in nixpkgs form. |

### From our open nixpkgs PRs

| Attribute | What it is |
|---|---|
| `mesh-llm-cuda`, `mesh-llm-rocm`, `mesh-llm-vulkan` | `mesh-llm` with that one GPU backend (plain `mesh-llm` is CPU-only on Linux unless the nixpkgs config sets `cudaSupport` or `rocmSupport`), built from the `mesh-llm` entry below while it has one. The rest of MeshLLM's stacked nixpkgs PRs (`skippy`, `skippy-tools`, `mesh-llm-ffi`, `mesh-llm-nodejs`, `mesh-llmPlugins.*`, `python3Packages.mesh-llm`) aren't exported; the canaries build them from the fork's `mesh-llm-dev` branch. |
| `buzz-relay` | The Buzz relay, pairing relay and admin CLI, plus `nixosModules.buzz-relay` (`services.buzz-relay`), NixOS/nixpkgs#574877. |
| `buzz-app` | The Buzz desktop app, NixOS/nixpkgs#577918. |
| `berd` | Berd, Block's desktop app for AI agents on goose, NixOS/nixpkgs#580616. |
| `mesh-llm`, `skippy-native-runtime` | MeshLLM 0.81, NixOS/nixpkgs#601200; `mesh-llm-cuda`, `mesh-llm-rocm` and `mesh-llm-vulkan` follow it. Pinned by hand (`"autoPin": false`): hosts run it as a service. |
| `pi-acp` | Agent Client Protocol (ACP) adapter for Pi coding agent, NixOS/nixpkgs#584498. |
| `amp-acp` | Agent Client Protocol (ACP) adapter for Amp coding agent, NixOS/nixpkgs#584499. |

### Everything else

| Attribute | What it is |
|---|---|
| `langfuse` | Self-hosted LLM observability service. |
| `ricoh-driver` | Printer driver package. |
| `google-antigravity`, `google-antigravity-ide`, `google-antigravity-ide-no-fhs`, `google-antigravity-cli` | Google Antigravity IDE/CLI, vendored from an audited derivation. Namespaced under `google-antigravity*` to avoid clobbering nixpkgs' own `antigravity` attr. |
| `oh-my-pi` | Terminal coding-agent CLI, prebuilt release binary. Packaged and updated in `kleinbem/nix-devshells`, re-exported here. |
| `apkeep` | Downloads APKs from Google Play, F-Droid and APKPure. |
| `chrome-open-in-app-host` | Native messaging host for `kleinbem/chrome-open-in-app`. |
| `nix-detour` | CLI and web dashboard for temporary nixpkgs package holds and ahead PRs (`kleinbem-dev/nix-detour`). |
| `nix-gantry` | CLI and manifest publisher for declarative atomic updates of NixOS `systemd-nspawn` containers (`kleinbem-dev/nix-gantry`). |

`modules/nixos/` ships `langfuse` alongside `buzz-relay` (from its nixpkgs PR, exported verbatim via `nix-detour`). Upstream `services.buzz-relay` (NixOS/nixpkgs#574877) defaults `listenAddress` to `"127.0.0.1"` (set `"0.0.0.0"` when exposing directly with `openFirewall = true`), uses `environmentFiles` and freeform `settings` (e.g. `settings.BUZZ_S3_ENDPOINT`), and enables `settings.BUZZ_REQUIRE_RELAY_MEMBERSHIP` by default (requiring `settings.RELAY_OWNER_PUBKEY` and `environmentFiles`, or `settings.BUZZ_REQUIRE_RELAY_MEMBERSHIP = false`).

## Rule for packages that are also ours in nixpkgs

What we maintain in nixpkgs is consumed from there, never copied here. While
a package only exists on a nixpkgs PR, `nixpkgs-prs.json` pins the PR at one
commit and [nix-detour](https://github.com/kleinbem-dev/nix-detour)'s `mkPrs`
builds the PR's own package files (and modules) against this flake's
nixpkgs. Real derivations live here only for software nobody has in nixpkgs
yet, or for a channel nixpkgs doesn't carry (upstream `main` for the
canaries).

The lifecycle of an entry:

1. **Add:** `nix run github:kleinbem-dev/nix-detour -- pr add NAME --pr N
   --repo kleinbem/nixpkgs --attrs a,b --rev SHA` (plus `--scope c,d` for
   packages of the PR the attributes need but that stay unexported,
   `--module NAME=PATH` for its NixOS modules), in a PR. Always with `--rev`: an
   entry without a pin doesn't evaluate.
2. **Pin:** the *Pin nixpkgs PR* workflow runs daily and moves every entry
   to its PR's head once that commit has a green nixpkgs-review-gha result
   triggered by kleinbem (`scripts/stale-nixpkgs-prs.sh`): running
   review-gha on a commit is what chooses it. Entries with modules
   (services) or `"autoPin": false` (a package a service runs, like
   `mesh-llm`) are skipped: pin those by hand. Dispatch it with an entry and
   a commit to pin one by hand; then pick a commit green on review-gha
   yourself, since a named pin only evaluates. Each pin is a PR that
   auto-merges. The lock update never moves a pin. nix-config's build-all builds the pinned packages
   with the fleet's nixpkgs before a host installs them.
3. **Remove:** the weekly *nixpkgs PRs merged* workflow opens a PR that
   removes an entry once nixpkgs has its packages in the same or a newer
   version. For an entry with modules it's a draft: switch nix-config to
   nixpkgs' module first.

Both workflows are nix-detour's `pr-pin` and `pr-merged` actions.

## Usage

```nix
inputs.nix-packages.url = "github:kleinbem/nix-packages";
# ...
environment.systemPackages = [
  inputs.nix-packages.packages.${system}.oh-my-pi
];
# or, as an overlay:
nixpkgs.overlays = [ inputs.nix-packages.overlays.default ];
```

## Adding a package

Add a new `pkgs/<name>/` directory with its derivation, then one line in
`default.nix` calling it — see the existing packages for the pattern.
