#!/usr/bin/env bash
# Does a buzz-app commit pin a MeshLLM that matches nixpkgs' skippy-native-runtime?
# Shared compute splits models only between nodes of the same skippy stage
# protocol generation, and the app loads only a runtime with its skippy ABI.
#
#   [BUZZ_APP_REPO=<owner/name>] BUZZ_APP_REV=<commit> NIXPKGS_REPO=kleinbem/nixpkgs NIXPKGS_REF=<branch> canary/buzz-app/mesh-match.sh
#
# Prints key=value lines (app_*, nixpkgs_*, match=true|false) for $GITHUB_OUTPUT.
set -euo pipefail

# Prints a file; returns 1 when it doesn't exist (404) and 2 on any other failure.
raw() {
  local body code
  body="$(mktemp)"
  code="$(curl -sSL --retry 3 -o "$body" -w '%{http_code}' "https://raw.githubusercontent.com/$1/$2/$3")" || code=000
  case $code in
    200) cat "$body" ;;
    404) rm -f "$body"; return 1 ;;
    *)
      rm -f "$body"
      echo "fetching $1@$2:$3 failed (HTTP $code)" >&2
      return 2
      ;;
  esac
  rm -f "$body"
}

# The first of the paths that exists in Mesh-LLM/<repo> at a ref; 2 on a fetch error.
mesh_file() {
  local repo=$1 ref=$2 path rc
  shift 2
  for path in "$@"; do
    rc=0
    raw "Mesh-LLM/$repo" "$ref" "$path" || rc=$?
    ((rc == 1)) || return "$rc"
  done
  return 1
}

# "<generation> <abi>" of a Mesh-LLM/mesh-llm or Mesh-LLM/skippy ref. Skippy
# lived in MeshLLM's tree (skippy/ on main before the split, the root before
# that); since Mesh-LLM/mesh-llm#3193 MeshLLM pins a Skippy release instead.
versions() {
  local repo=$1 ref=$2 validation ffi pin file rc=0
  validation="$(mesh_file "$repo" "$ref" skippy/crates/skippy-protocol/src/validation.rs crates/skippy-protocol/src/validation.rs)" || rc=$?
  ((rc != 2)) || return 1
  if ((rc == 1)); then
    rc=0
    file="$(mesh_file "$repo" "$ref" scripts/skippy-pin.sh)" || rc=$?
    ((rc != 2)) || return 1
    pin="$(sed -n 's/^pin_rev="\([0-9a-f]\{40\}\)"$/\1/p' <<<"$file" | head -n 1)"
    # Since Mesh-LLM/mesh-llm#3410 the crates track Skippy main and only Cargo.lock holds the commit.
    if [[ -z $pin ]]; then
      rc=0
      file="$(mesh_file "$repo" "$ref" Cargo.lock)" || rc=$?
      ((rc != 2)) || return 1
      pin="$(awk '/^name = "skippy-ffi"$/ { found = 1 } found && !done && /^source = / { print; done = 1 }' <<<"$file" |
        sed -n 's|^source = "git+https://github.com/Mesh-LLM/skippy[^#]*#\([0-9a-f]\{40\}\)"$|\1|p')"
    fi
    [[ $repo == mesh-llm && -n $pin ]] || {
      echo "no skippy-protocol or Skippy pin at Mesh-LLM/$repo $ref" >&2
      return 1
    }
    versions skippy "$pin"
    return
  fi
  rc=0
  ffi="$(mesh_file "$repo" "$ref" skippy/crates/skippy-ffi/src/lib.rs crates/skippy-ffi/src/lib.rs)" || rc=$?
  ((rc != 2)) || return 1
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
compute="$(raw "${BUZZ_APP_REPO:-block/buzz-app}" "${BUZZ_APP_REV:?}" src/bundled/mesh-compute/compute/Cargo.toml)" || {
  echo "no shared compute Cargo.toml at buzz-app $BUZZ_APP_REV" >&2
  exit 1
}
app_rev="$(sed -nE 's/^mesh-llm-(embedded-runtime|sdk) = .*(rev|tag) = "([^"]+)".*/\3/p' <<<"$compute" | head -n 1)"
[[ -n $app_rev ]] || {
  echo "buzz-app $BUZZ_APP_REV pins no mesh-llm-embedded-runtime revision" >&2
  exit 1
}

# nixpkgs pins a commit (rev) until a release, then the tag of its version,
# from the repository its src fetches (MeshLLM before the split, Skippy after).
runtime_nix="$(raw "${NIXPKGS_REPO:?}" "${NIXPKGS_REF:?}" pkgs/by-name/sk/skippy-native-runtime/package.nix)" || {
  echo "no skippy-native-runtime at $NIXPKGS_REPO@$NIXPKGS_REF" >&2
  exit 1
}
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
