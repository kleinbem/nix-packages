#!/usr/bin/env bash
# Move pkgs/buzz-app-preview/source.json to the newest block/buzz-app release
# tag (previews included) and build the package with its tests, so a broken
# bump never reaches the auto-merged PR.
#
# Usage:  ./scripts/update-buzz-app-preview.sh
#   NO_BUILD=1  learn the hashes only (the full build is heavy: CI)
#   VERIFY=1    build the current source.json even when it is up to date
# Deps:   bash, curl, jq, nix
set -euo pipefail

cd "$(dirname "$0")/.."
json=pkgs/buzz-app-preview/source.json
attr=.#buzz-app-preview

log() { echo "[INFO]  $*" >&2; }
err() {
  echo "[ERROR] $*" >&2
  exit 1
}

# Releases come newest first; drafts aren't listed without a token.
tag="$(curl -fsSL "https://api.github.com/repos/block/buzz-app/releases?per_page=10" |
  jq -r '[.[] | select(.draft | not)][0].tag_name')"
[[ $tag =~ ^v[0-9]+\.[0-9]+\.[0-9]+ ]] || err "unexpected newest tag: $tag"
version="${tag#v}"

build() {
  [[ -n ${NO_BUILD:-} ]] && return
  # The full build runs upstream's tests and the package's install checks.
  nix build --no-link -L "$attr" || err "buzz-app-preview $(jq -r .tag "$json") does not build"
}

if [[ $(jq -r .tag "$json") == "$tag" && $(jq -r .pnpmHash "$json") == sha256-* ]]; then
  log "already at $tag"
  [[ -n ${VERIFY:-} ]] && build
  exit 0
fi
log "updating to $tag"

# Does the tag pin a MeshLLM matching the one buzz-app is built with (the
# nixpkgs PR's skippy-native-runtime)? Then the 0.80 patch is not needed.
pr_entry="$(jq -c '.["buzz-app"]' nixpkgs-prs.json)"
match="$(
  BUZZ_APP_REV="$tag" \
    NIXPKGS_REPO="$(jq -r '.owner + "/" + .repo' <<<"$pr_entry")" \
    NIXPKGS_REF="$(jq -r .rev <<<"$pr_entry")" \
    canary/buzz-app/mesh-match.sh | sed -n 's/^match=//p'
)"
[[ $match == true || $match == false ]] || err "could not compare MeshLLM versions for $tag"
log "MeshLLM matches nixpkgs: $match"

hash="$(nix-prefetch-url --unpack "https://github.com/block/buzz-app/archive/refs/tags/$tag.tar.gz")"
hash="$(nix hash convert --hash-algo sha256 --to sri "$hash")"

backup="$(mktemp)"
cp "$json" "$backup"
# A left-over empty hash would make the next run rebuild; restore on any exit
# until both hashes are known.
trap 'cp "$backup" "$json"; rm -f "$backup"' EXIT
jq --arg v "$version" --arg t "$tag" --arg h "$hash" --argjson m "$match" \
  '.version = $v | .tag = $t | .hash = $h | .cargoHash = "" | .pnpmHash = "" | .meshMatch = $m' \
  "$backup" >"$json"

# An empty hash makes Nix fail with the real one ("got: sha256-...").
learn() {
  local got
  got="$( (nix build --no-link "$attr.$1" 2>&1 || true) | sed -nE 's/^[[:space:]]*got:[[:space:]]*(sha256-[A-Za-z0-9+/=]+).*/\1/p' | tail -n 1)"
  [[ -n $got ]] || {
    nix build --no-link "$attr.$1"
    err "could not learn the hash of $1"
  }
  echo "$got"
}
cargo="$(learn cargoDeps)"
jq --arg c "$cargo" '.cargoHash = $c' "$json" >"$json.tmp" && mv "$json.tmp" "$json"
pnpm="$(learn pnpmDeps)"
jq --arg p "$pnpm" '.pnpmHash = $p' "$json" >"$json.tmp" && mv "$json.tmp" "$json"
trap 'rm -f "$backup"' EXIT

build
log "buzz-app-preview is at $tag"
