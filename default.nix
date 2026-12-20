# The package set. Takes pkgs as an argument; the default only makes
# `nix-build -A <package>` work without one.

{
  pkgs ? import (builtins.getFlake "nixpkgs") { system = "x86_64-linux"; },
  # The flake passes its input; plain imports (overlay.nix, nix-detour-fleet)
  # take the commit in flake.lock.
  nix-detour ? import ./locked-input.nix "nix-detour",
  nix-devshells ? import ./locked-input.nix "nix-devshells",
  nix-gantry ? import ./locked-input.nix "nix-gantry",
}:

let
  # Packages from our open nixpkgs PRs (nixpkgs-prs.json, built by nix-detour).
  prPackages =
    (import "${nix-detour}/prs.nix" {
      inherit (pkgs) lib;
      prs = ./nixpkgs-prs.json;
    }).packages
      pkgs;
  # mesh-llm bundles whatever skippy-native-runtime it is given. The PR's
  # versions while it has an entry, so the GPU variants match plain mesh-llm.
  meshLlmWith =
    backend:
    (prPackages.mesh-llm or pkgs.mesh-llm).override {
      skippy-native-runtime = (prPackages.skippy-native-runtime or pkgs.skippy-native-runtime).override (
        {
          cudaSupport = false;
          rocmSupport = false;
          vulkanSupport = false;
        }
        // backend
      );
    };
in
prPackages
// pkgs.lib.optionalAttrs (prPackages ? berd) {
  berd = import ./berd-sherpa-onnx.nix pkgs prPackages.berd;
}
// {
  # MeshLLM with one GPU backend, whatever the host's nixpkgs config sets
  # globally (plain mesh-llm follows cudaSupport/rocmSupport, else CPU).
  mesh-llm-cuda = meshLlmWith { cudaSupport = true; };
  mesh-llm-rocm = meshLlmWith { rocmSupport = true; };
  mesh-llm-vulkan = meshLlmWith { vulkanSupport = true; };

  # Zero-GPU developer and test plugin for Mesh-LLM (kleinbem/mesh-dev-plugin).
  mesh-dev = pkgs.callPackage ./pkgs/mesh-dev/package.nix { };

  langfuse = pkgs.callPackage ./pkgs/langfuse { };
  ricoh-driver = pkgs.callPackage ./pkgs/ricoh-driver/default.nix { };

  # Google Antigravity. Named google-antigravity* so it doesn't clobber
  # nixpkgs' own `antigravity`.
  google-antigravity = pkgs.callPackage ./pkgs/antigravity/package.nix {
    appType = "Antigravity 2.0";
  };
  google-antigravity-ide = pkgs.callPackage ./pkgs/antigravity/package.nix {
    appType = "Antigravity IDE";
  };
  # no-FHS variant: autoPatchelf instead of bubblewrap, so `sudo` works in the
  # integrated terminal (FHS sandbox sets no-new-privileges and breaks it).
  google-antigravity-ide-no-fhs = pkgs.callPackage ./pkgs/antigravity/package.nix {
    appType = "Antigravity IDE";
    useFHS = false;
  };
  google-antigravity-cli = pkgs.callPackage ./pkgs/antigravity/cli.nix { };

  # Terminal coding-agent CLI. nix-devshells owns it (and its updater), since
  # that repo can't depend on this one without a cycle.
  oh-my-pi = pkgs.callPackage "${nix-devshells}/pkgs/oh-my-pi" { };

  # Command-line tool for downloading APK files from Google Play, F-Droid, and APKPure
  apkeep = pkgs.callPackage ./pkgs/apkeep { };

  # Native messaging host (binary + manifest) for kleinbem/chrome-open-in-app.
  chrome-open-in-app-host = pkgs.callPackage ./pkgs/chrome-open-in-app-host { };

  # Git credential helper producing NIP-98 authentication headers for Nostr git repos.
  # Staged derivation matching upstream PR https://github.com/NixOS/nixpkgs/pull/569173
  git-credential-nostr = pkgs.callPackage ./pkgs/git-credential-nostr/package.nix { };

  # NIP-GS git commit/tag signing program using Nostr secp256k1 keys.
  # Staged derivation matching upstream PR https://github.com/NixOS/nixpkgs/pull/569176
  git-sign-nostr = pkgs.callPackage ./pkgs/git-sign-nostr/package.nix { };

  # Model Context Protocol (MCP) server for Buzz developers and AI coding agents.
  # Staged derivation matching upstream PR https://github.com/NixOS/nixpkgs/pull/569182
  buzz-dev-mcp = pkgs.callPackage ./pkgs/buzz-dev-mcp/package.nix { };

  # Minimal, unbreakable ACP-compliant autonomous AI agent for Buzz workspace.
  # Staged derivation matching upstream PR https://github.com/NixOS/nixpkgs/pull/569247
  buzz-agent = pkgs.callPackage ./pkgs/buzz-agent/package.nix { };

  # Agent-first CLI for the Buzz relay and workspace.
  buzz-cli = pkgs.callPackage ./pkgs/buzz-cli/package.nix { };

  # Agent Control Protocol (ACP) bridge for the Buzz workspace.
  buzz-acp = pkgs.callPackage ./pkgs/buzz-acp/package.nix { };

  # Buzz desktop app (nixpkgs#577918's buzz-app) at the newest release tag,
  # previews included.
  buzz-app-preview = pkgs.callPackage ./pkgs/buzz-app-preview/package.nix {
    buzz-app = prPackages.buzz-app or pkgs.buzz-app;
    skippy-native-runtime = prPackages.skippy-native-runtime or pkgs.skippy-native-runtime;
  };

  # Git prepare-commit-msg hook that adds AI agent attribution (block/aittributor).
  # In nixpkgs form (by-name package.nix) for a later nixpkgs PR.
  aittributor = pkgs.callPackage ./pkgs/aittributor/package.nix { };

  # Proof-of-origin token server Music Assistant's YouTube Music provider needs
  # (the HAOS add-on ships it; nixpkgs only has the yt-dlp plugin side).
  bgutil-ytdlp-pot-provider-server =
    pkgs.callPackage ./pkgs/bgutil-ytdlp-pot-provider-server/package.nix
      { };

  # Merges system, user and repo lefthook configs into one set of git hooks (block/lhm).
  # In nixpkgs form (by-name package.nix) for a later nixpkgs PR.
  lhm = pkgs.callPackage ./pkgs/lhm/package.nix { };

  # LLM code reviewer built on Goose (block/review; the attribute carries the
  # org because "review" alone says nothing). In nixpkgs form for a later PR.
  block-review = pkgs.callPackage ./pkgs/block-review/package.nix { };

  # MCP server + CLI that queue agents' expensive commands (block/agent-task-queue).
  # In nixpkgs form (by-name package.nix) for a later nixpkgs PR.
  agent-task-queue = pkgs.callPackage ./pkgs/agent-task-queue/package.nix { };

  # MCP server for GIMP 3 (tifyr/gimp3-mcp); nix-presets' mcp.nix also
  # installs the GIMP plugin from its sdist. Own package so nix-detour can
  # hold it while it needs mcp 1.x.
  gimp3-mcp = pkgs.callPackage ./pkgs/gimp3-mcp/package.nix { };

  # CLI for ANCHORS, requirements-driven development for agents (block/anchorsmd).
  # In nixpkgs form (by-name package.nix) for a later nixpkgs PR.
  anchors = pkgs.callPackage ./pkgs/anchors/package.nix { };

  # Manage AI rules, commands and skills across coding agents (block/ai-rules).
  # In nixpkgs form (by-name package.nix) for a later nixpkgs PR.
  ai-rules = pkgs.callPackage ./pkgs/ai-rules/package.nix { };

  # Dumps Claude Code and goose session histories as one JSON format (block/braindump).
  # In nixpkgs form (by-name package.nix) for a later nixpkgs PR.
  braindump = pkgs.callPackage ./pkgs/braindump/package.nix { };

  # LLM-based security scanner writing SARIF (block/codecrucible).
  # In nixpkgs form (by-name package.nix) for a later nixpkgs PR.
  codecrucible = pkgs.callPackage ./pkgs/codecrucible/package.nix { };

  # AI-driven UI testing for Android, iOS and web (block/trailblaze; uber JAR +
  # launcher as upstream ships it). In nixpkgs form for a later nixpkgs PR.
  trailblaze = pkgs.callPackage ./pkgs/trailblaze/package.nix { };

  # CLI and web dashboard for temporary nixpkgs package holds and ahead PRs.
  nix-detour = pkgs.callPackage "${nix-detour}/package.nix" { };

  # Declarative, manifest-driven atomic updates for NixOS systemd-nspawn containers.
  nix-gantry = pkgs.callPackage "${nix-gantry}/package.nix" { };

  # some-qt5-package = pkgs.libsForQt5.callPackage ./pkgs/some-qt5-package { };
  # ...
}
