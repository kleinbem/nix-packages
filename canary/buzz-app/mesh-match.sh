#!/usr/bin/env bash
# Does a buzz-app commit pin a MeshLLM that matches nixpkgs' skippy-native-runtime?
# Shared compute splits models only between nodes of the same skippy stage
# protocol generation, and the app loads only a runtime with its skippy ABI.
#
#   [BUZZ_APP_REPO=<owner/name>] BUZZ_APP_REV=<commit> NIXPKGS_REPO=kleinbem/nixpkgs NIXPKGS_REF=<branch> canary/buzz-app/mesh-match.sh
#
# Prints key=value lines (app_*, nixpkgs_*, match=true|false) for $GITHUB_OUTPUT.
set -euo pipefail

raw() { curl -fsSL "https://raw.githubusercontent.com/$1/$2/$3"; }

# The first of the paths that exists in Mesh-LLM/<repo> at a ref.
mesh_file() {
  local repo=$1 ref=$2 path
  shift 2
  for path in "$@"; do
    raw "Mesh-LLM/$repo" "$ref" "$path" 2>/dev/null && return
  done
  return 1
}

# "<generation> <abi>" of a Mesh-LLM/mesh-llm or Mesh-LLM/skippy ref. Skippy
# lived in MeshLLM's tree (skippy/ on main before the split, the root before
# that); since Mesh-LLM/mesh-llm#3193 MeshLLM pins a Skippy release instead.
versions() {
  local repo=$1 ref=$2 validation ffi pin
  if ! validation="$(mesh_file "$repo" "$ref" skippy/crates/skippy-protocol/src/validation.rs crates/skippy-protocol/src/validation.rs)"; then
    pin="$(mesh_file "$repo" "$ref" scripts/skippy-pin.sh | sed -n 's/^pin_rev="\([0-9a-f]\{40\}\)"$/\1/p' | head -n 1)" || true
    # Since Mesh-LLM/mesh-llm#3410 the crates track Skippy main and only Cargo.lock holds the commit.
    if [[ -z $pin ]]; then
      pin="$(mesh_file "$repo" "$ref" Cargo.lock |
        awk '/^name = "skippy-ffi"$/ { found = 1 } found && !done && /^source = / { print; done = 1 }' |
        sed -n 's|^source = "git+https://github.com/Mesh-LLM/skippy[^#]*#\([0-9a-f]\{40\}\)"$|\1|p')" || true
    fi
    [[ $repo == mesh-llm && -n $pin ]] || {
      echo "no skippy-protocol or Skippy pin at Mesh-LLM/$repo $ref" >&2
      return 1
    }
    versions skippy "$pin"
    return
  fi
  ffi="$(mesh_file "$repo" "$ref" skippy/crates/skippy-ffi/src/lib.rs crates/skippy-ffi/src/lib.rs)" || true
  local generation abi
  generation="$(sed -n 's/^pub const STAGE_PROTOCOL_GENERATION: u32 = \([0-9]*\);/\1/p' <<<"$validation")"
  abi="$(sed -n 's/^pub const ABI_VERSION_[A-Z]*: u32 = \([0-9]*\);/\1/p' <<<"$ffi" | paste -sd .)"
  [[ -n $generation && -n $abi ]] || {
    echo "no stage generation or skippy ABI at Mesh-LLM/$repo $ref" >&2
    return 1
  }
  echo "$generation $abi"
}

# buzz-app pins MeshLLM by commit or by release tag.
app_rev="$(raw "${BUZZ_APP_REPO:-block/buzz-app}" "${BUZZ_APP_REV:?}" src/bundled/mesh-compute/compute/Cargo.toml |
  sed -nE 's/^mesh-llm-(embedded-runtime|sdk) = .*(rev|tag) = "([^"]+)".*/\3/p' | head -n 1)"
[[ -n $app_rev ]] || {
  echo "buzz-app $BUZZ_APP_REV pins no mesh-llm-embedded-runtime revision" >&2
  exit 1
}

# nixpkgs pins a commit (rev) until a release, then the tag of its version,
# from the repository its src fetches (MeshLLM before the split, Skippy after).
runtime_nix="$(raw "${NIXPKGS_REPO:?}" "${NIXPKGS_REF:?}" pkgs/by-name/sk/skippy-native-runtime/package.nix)"
runtime="$(sed -n '/release [?=] {/,/};/p' <<<"$runtime_nix")"
nixpkgs_repo="$(sed -n '/owner = "Mesh-LLM";/{n;s/^ *repo = "\([^"]*\)";/\1/p}' <<<"$runtime_nix" | head -n 1)"
nixpkgs_repo="${nixpkgs_repo:-mesh-llm}"
nixpkgs_rev="$(sed -n 's/^ *rev = "\([0-9a-f]\{40\}\)";/\1/p' <<<"$runtime")"
if [[ -z $nixpkgs_rev ]]; then
  ver="$(sed -n 's/^ *version = "\([^"]*\)";/\1/p' <<<"$runtime")"
  [[ -n $ver ]] && nixpkgs_rev="v$ver"
fi
[[ -n $nixpkgs_rev ]] || {
  echo "could not parse skippy-native-runtime release from $NIXPKGS_REPO@$NIXPKGS_REF" >&2
  exit 1
}

read -r app_generation app_abi < <(versions mesh-llm "$app_rev")
read -r nixpkgs_generation nixpkgs_abi < <(versions "$nixpkgs_repo" "$nixpkgs_rev")
match=false
[[ $app_generation == "$nixpkgs_generation" && $app_abi == "$nixpkgs_abi" ]] && match=true

cat <<EOF
app_mesh_rev=$app_rev
app_generation=$app_generation
app_abi=$app_abi
nixpkgs_mesh_rev=$nixpkgs_repo@$nixpkgs_rev
nixpkgs_generation=$nixpkgs_generation
nixpkgs_abi=$nixpkgs_abi
match=$match
EOF
