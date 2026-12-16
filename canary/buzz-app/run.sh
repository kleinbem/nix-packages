#!/usr/bin/env bash
# Builds and tests nixpkgs' buzz-app against a block/buzz-app commit (default:
# main), so packaging breakage and dropped workarounds show up before the next
# desktop release reaches nixpkgs.
# no-link: canary test harness detecting dropped upstream workarounds.
#
#   NIXPKGS=~/nixpkgs canary/buzz-app/run.sh
#
# NIXPKGS: a nixpkgs checkout with buzz-app (kleinbem/nixpkgs@buzz-app-init).
# BUZZ_APP_REPO: owner/name to fetch it from (default: block/buzz-app).
# BUZZ_APP_REV: the commit to build (default: main).
# BUZZ_APP_MESH_MATCH: true when buzz-app's MeshLLM matches the runtime (drops the recipe's bump patch).
# RUNTIME_NIXPKGS: a nixpkgs checkout to take skippy-native-runtime from (default: NIXPKGS).
set -euo pipefail

nixpkgs="$(realpath "${NIXPKGS:?set NIXPKGS to a nixpkgs checkout}")"
here="$(dirname "$(realpath "$0")")"
repo="${BUZZ_APP_REPO:-block/buzz-app}"
rev="${BUZZ_APP_REV:-$(git ls-remote "https://github.com/$repo" refs/heads/main | cut -f1)}"
match=false
[[ ${BUZZ_APP_MESH_MATCH:-false} == true ]] && match=true
echo "buzz-app $repo $rev (mesh match: $match)"

args=(--arg nixpkgs "$nixpkgs" --argstr repo "$repo" --argstr rev "$rev" --arg match "$match")
if [[ -n ${RUNTIME_NIXPKGS:-} ]]; then
  args+=(--arg runtimeNixpkgs "$(realpath "$RUNTIME_NIXPKGS")")
fi

# The dependency hashes change with the commit: build each fetcher once with an
# empty hash and take the one Nix reports.
learn_hash() {
  local hash
  hash="$(
    (nix-build "$here" "${args[@]}" -A "$1" --no-out-link 2>&1 || true) |
      sed -n 's/^ *got: *//p' | tail -n 1
  )"
  if [[ -z $hash ]]; then
    echo "could not determine the hash of $1" >&2
    nix-build "$here" "${args[@]}" -A "$1" --no-out-link
    exit 1
  fi
  echo "$hash"
}
args+=(--argstr cargoHash "$(learn_hash cargoDeps)")
args+=(--argstr pnpmHash "$(learn_hash pnpmDeps)")

# The build runs upstream's test suite and the package's install checks.
nix-build "$here" "${args[@]}" -A buzz-app --no-out-link
