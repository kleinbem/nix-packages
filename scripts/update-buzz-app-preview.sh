#!/usr/bin/env bash
# Move pkgs/buzz-app-preview/source.json to the newest block/buzz-app release
# tag (previews included) and build the package with its tests, so a broken
# bump never reaches the auto-merged PR.
#
# Usage:  ./scripts/update-buzz-app-preview.sh
#   NO_BUILD=1  learn the hashes only (the full build is heavy: CI)
#   VERIFY=1    only build the committed source.json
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

build() {
  [[ -n ${NO_BUILD:-} ]] && return
  # The full build runs upstream's tests and the package's install checks.
  nix build --no-link -L "$attr" || err "buzz-app-preview $(jq -r .tag "$json") does not build"
}

if [[ -n ${VERIFY:-} ]]; then
  log "building the committed $(jq -r .tag "$json")"
  build
  exit 0
fi
# Releases come newest first; drafts aren't listed without a token, and the
# updater feeds (stable-feed, preview-feed) are releases too.
# A token (CI passes one) avoids the shared runner IP's anonymous rate limit.
auth=()
[[ -n ${GH_TOKEN:-} ]] && auth=(-H "Authorization: Bearer $GH_TOKEN")
tag="$(curl -fsSL "${auth[@]}" "https://api.github.com/repos/block/buzz-app/releases?per_page=30" |
  jq -r '[.[] | select((.draft | not) and (.tag_name | test("^v[0-9]+\\.[0-9]+\\.[0-9]+")))][0].tag_name')"
[[ $tag =~ ^v[0-9]+\.[0-9]+\.[0-9]+ ]] || err "unexpected newest tag: $tag"
version="${tag#v}"

# Does the tag pin a MeshLLM matching the skippy-native-runtime a match builds
# with (default.nix: the PR entry that exports it, else nixpkgs')? Then the
# recipe's 0.80 patch is not needed.
runtime_entry="$(jq -c '[.[] | select(.attrs | index("skippy-native-runtime"))] | first // empty' nixpkgs-prs.json)"
if [[ -n $runtime_entry ]]; then
  runtime_repo="$(jq -r '.owner + "/" + .repo' <<<"$runtime_entry")"
  runtime_ref="$(jq -r .rev <<<"$runtime_entry")"
else
  # The root's own nixpkgs; another input's can take the name nixpkgs.
  runtime_repo="$(jq -r '.nodes[.nodes[.root].inputs.nixpkgs].locked | .owner + "/" + .repo' flake.lock)"
  runtime_ref="$(jq -r '.nodes[.nodes[.root].inputs.nixpkgs].locked.rev' flake.lock)"
fi
match="$(
  BUZZ_APP_REV="$tag" NIXPKGS_REPO="$runtime_repo" NIXPKGS_REF="$runtime_ref" \
    canary/buzz-app/mesh-match.sh | sed -n 's/^match=//p'
)"
[[ $match == true || $match == false ]] || err "could not compare MeshLLM versions for $tag"
log "MeshLLM matches $runtime_repo@$runtime_ref's runtime: $match"

# A runtime repin can change the match for the current tag too: then rebuild it.
if [[ $(jq -r .tag "$json") == "$tag" && $(jq -r .pnpmHash "$json") == sha256-* &&
  $(jq -r .meshMatch "$json") == "$match" ]]; then
  log "already at $tag"
  exit 0
fi
log "updating to $tag"

hash="$(nix-prefetch-url --unpack "https://github.com/block/buzz-app/archive/refs/tags/$tag.tar.gz")"
hash="$(nix hash convert --hash-algo sha256 --to sri "$hash")"

backup="$(mktemp)"
cp "$json" "$backup"
# Restore on any exit until the build passed, so a retry builds again instead
# of finding the tag already current.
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

build
trap 'rm -f "$backup"' EXIT
log "buzz-app-preview is at $tag"
