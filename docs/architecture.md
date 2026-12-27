# Architecture

High-level NUR package repository layout, overlay, and monitoring workflows for `nix-packages`.

## System Overview

```mermaid
flowchart LR
  Pkgs["pkgs/<name>/ (Per-Package Derivations)"] --> Default["default.nix (NUR Attrset)"]
  Pkgs --> Overlay["overlay.nix (nixpkgs Overlay)"]
  Modules["modules/nixos/"] --> Flake["flake.nix"]
  Default & Overlay --> Flake
  Canary["canary/ + watch/"] --> CI[".github/workflows/ (Nightly Canaries & Upstream Watchers)"]
```

## Layout & Key Entry Points

| Path | Role | Key Entry Points |
|---|---|---|
| `pkgs/` | One directory per custom package derivation. | `pkgs/` |
| `default.nix`, `overlay.nix`, `flake.nix` | NUR-style package set, nixpkgs overlay, and flake outputs (`packages`, `overlays`, `nixosModules`). | `default.nix`, `overlay.nix`, `flake.nix` |
| `modules/nixos/` | NixOS modules shipped alongside custom derivations. | `modules/nixos/` |
| `canary/` | Nightly upstream-main canary builds and behavior checks. | `canary/` |
| `watch/` | Scheduled upstream PR, Buzz invite, and maintained-package monitors (`watch/upstream-prs/`, `watch/buzz-invites/`, `watch/maintained/`). | `watch/` |
| `scripts/`, `tests/` | Package update automation (`scripts/`) and hermetic bash unit tests (`tests/test-stale-nixpkgs-prs.sh`). | `scripts/stale-nixpkgs-prs.sh`, `tests/test-stale-nixpkgs-prs.sh` |
| `nixpkgs-prs.json`, `locked-input.nix` | Pinned upstream nixpkgs PR overlays consumed via `nix-detour`. | `nixpkgs-prs.json`, `locked-input.nix` |

## Invariants

1. **One directory per package:** Every package lives in `pkgs/<name>/` and is registered in `default.nix` and `overlay.nix`.
2. **Early breakage detection:** Nightly canaries and upstream watchers surface upstream regressions before they reach `nix-config`.
