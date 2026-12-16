#!/usr/bin/env bash
# Builds nixpkgs' mesh-llm packages against a MeshLLM commit (default: main),
# so packaging breakage shows up before the next release reaches nixpkgs.
#
#   NIXPKGS=~/nixpkgs canary/mesh-llm/run.sh [attr...]
#
# NIXPKGS: a nixpkgs checkout with the mesh-llm packages.
# MESH_LLM_REV: the MeshLLM commit to build (default: main).
# CANARY_NIXPKGS_CONFIG: a nixpkgs config expression (default: none), e.g. for CUDA.
# attrs: what to build (default: native-runtime mesh-llm client-ready network nixos).
set -euo pipefail

nixpkgs="$(realpath "${NIXPKGS:?set NIXPKGS to a nixpkgs checkout}")"
here="$(dirname "$(realpath "$0")")"
repo=https://github.com/Mesh-LLM/mesh-llm
rev="${MESH_LLM_REV:-$(git ls-remote "$repo" refs/heads/main | cut -f1)}"
echo "MeshLLM $rev"

# llama.cpp reports its release number (the bNNNNN tag), which the source
# tarball doesn't carry. Pre-split MeshLLM pins it in-tree; post-split
# (Mesh-LLM/mesh-llm#3193) pins a Mesh-LLM/skippy commit, which holds it.
llama_rev=""
for pin in skippy/llama_cpp/upstream.txt third_party/llama.cpp/upstream.txt; do
  if llama_rev="$(curl -fsSL "https://raw.githubusercontent.com/Mesh-LLM/mesh-llm/$rev/$pin" 2>/dev/null | tr -d '[:space:]')" && [[ -n $llama_rev ]]; then
    break
  fi
done
if [[ -z $llama_rev ]]; then
  skippy_rev="$(
    (curl -fsSL "https://raw.githubusercontent.com/Mesh-LLM/mesh-llm/$rev/scripts/skippy-pin.sh" 2>/dev/null || true) |
      sed -n 's/^pin_rev="\([0-9a-f]\{40\}\)"$/\1/p' | head -n 1
  )"
  # Branch commits before the release layout pinned Skippy as a git dependency.
  if [[ -z $skippy_rev ]]; then
    skippy_rev="$(
      curl -fsSL "https://raw.githubusercontent.com/Mesh-LLM/mesh-llm/$rev/Cargo.toml" |
        sed -n 's/^skippy-native-runtime *=.*rev *= *"\([0-9a-f]\{7,\}\)".*/\1/p' | head -n 1
    )"
  fi
  # Since Mesh-LLM/mesh-llm#3410 the crates track Skippy main and only Cargo.lock holds the commit.
  if [[ -z $skippy_rev ]]; then
    skippy_rev="$(
      curl -fsSL "https://raw.githubusercontent.com/Mesh-LLM/mesh-llm/$rev/Cargo.lock" |
        awk '/^name = "skippy-ffi"$/ { found = 1 } found && !done && /^source = / { print; done = 1 }' |
        sed -n 's|^source = "git+https://github.com/Mesh-LLM/skippy[^#]*#\([0-9a-f]\{40\}\)"$|\1|p'
    )"
  fi
  if [[ -n $skippy_rev ]]; then
    echo "Skippy $skippy_rev"
    llama_rev="$(curl -fsSL "https://raw.githubusercontent.com/Mesh-LLM/skippy/$skippy_rev/llama_cpp/upstream.txt" | tr -d '[:space:]')"
  fi
fi
llama_build="$(git ls-remote --tags https://github.com/ggml-org/llama.cpp 'refs/tags/b*' |
  awk -v rev="$llama_rev" '$1 == rev && !found { sub("refs/tags/b", "", $2); sub(/\^\{\}$/, "", $2); print $2; found = 1 }')"
if [[ -z $llama_build ]]; then
  echo "warning: no llama.cpp release tag points at ${llama_rev:-the pin}; reporting build 0" >&2
  llama_build=0
fi

args=(--arg nixpkgs "$nixpkgs" --argstr rev "$rev" --argstr llamaCppBuild "$llama_build")
if [[ -n ${CANARY_NIXPKGS_CONFIG:-} ]]; then
  args+=(--arg config "$CANARY_NIXPKGS_CONFIG")
fi

# The pnpm dependencies have no lockfile-derived hash: build them once with an
# empty one and take the hash Nix reports.
pnpm_hash="$(
  (nix-build "$here" "${args[@]}" -A mesh-llm.pnpmDeps --no-out-link 2>&1 || true) |
    sed -n 's/^ *got: *//p' | tail -n 1
)"
if [[ -z $pnpm_hash ]]; then
  echo "could not determine the pnpm dependency hash" >&2
  nix-build "$here" "${args[@]}" -A mesh-llm.pnpmDeps --no-out-link
  exit 1
fi

if (($# == 0)); then
  set -- native-runtime mesh-llm client-ready network plugin-contract nixos
fi
attrs=()
for attr in "$@"; do
  attrs+=(-A "$attr")
done
nix-build "$here" "${args[@]}" --argstr pnpmHash "$pnpm_hash" "${attrs[@]}" --no-out-link --keep-going
