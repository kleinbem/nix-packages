#!/usr/bin/env bash
# Hermetic tests for scripts/stale-nixpkgs-prs.sh using a stub gh CLI.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCRIPT="$ROOT/scripts/stale-nixpkgs-prs.sh"

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

stubs="$work/stubs"
mkdir -p "$stubs"

cat >"$stubs/gh" <<'SH'
#!/usr/bin/env bash
# Handle both `gh api repos/...` and `gh api --paginate repos/...`
shift # drop "api"
if [ "${1:-}" = "--paginate" ]; then
    shift
fi
endpoint="$1"
shift
# Remaining args: --jq <filter>
jq_filter=""
while [ $# -gt 0 ]; do
    case "$1" in
        --jq) jq_filter="$2"; shift 2 ;;
        *) shift ;;
    esac
done

case "$endpoint" in
    repos/NixOS/nixpkgs/pulls/100)
        json='{"state":"open","head":{"sha":"bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"}}'
        ;;
    repos/NixOS/nixpkgs/issues/100/comments)
        json='[
          {"user":{"login":"nixpkgs-review-gha"},"body":"## :white_check_mark: ok\nCommit: [`bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb`]\nTriggered by @kleinbem "}
        ]'
        ;;
    repos/NixOS/nixpkgs/pulls/101)
        json='{"state":"open","head":{"sha":"cccccccccccccccccccccccccccccccccccccccc"}}'
        ;;
    repos/NixOS/nixpkgs/issues/101/comments)
        json='[
          {"user":{"login":"nixpkgs-review-gha"},"body":"## :white_check_mark: ok\nCommit: [`cccccccccccccccccccccccccccccccccccccccc`]\nTriggered by @kleinbem "},
          {"user":{"login":"nixpkgs-review-gha"},"body":"## :x: fail\nCommit: [`cccccccccccccccccccccccccccccccccccccccc`]\nTriggered by @kleinbem "}
        ]'
        ;;
    repos/NixOS/nixpkgs/pulls/102)
        json='{"state":"closed","head":{"sha":"dddddddddddddddddddddddddddddddddddddddd"}}'
        ;;
    *)
        echo "unexpected endpoint: $endpoint" >&2
        exit 1
        ;;
esac

printf '%s\n' "$json" | jq -r "$jq_filter"
SH
chmod +x "$stubs/gh"

cat >"$work/prs.json" <<'JSON'
{
  "ready-pkg": {
    "pr": 100,
    "rev": "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
  },
  "regressed-pkg": {
    "pr": 101,
    "rev": "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
  },
  "closed-pkg": {
    "pr": 102,
    "rev": "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
  },
  "manual-service": {
    "pr": 103,
    "rev": "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
    "modules": { "svc": "nixos/svc.nix" }
  },
  "no-auto-pin": {
    "pr": 104,
    "rev": "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
    "autoPin": false
  }
}
JSON

if ! out=$(PATH="$stubs:$PATH" REVIEWER=kleinbem bash "$SCRIPT" "$work/prs.json" 2>"$work/err.log"); then
  cat "$work/err.log" >&2
  exit 1
fi

count=$(jq 'length' <<<"$out")
[ "$count" = "1" ] || {
  echo "FAIL: expected 1 stale entry, got $count: $out" >&2; exit 1
}
[ "$(jq -r '.[0].name' <<<"$out")" = "ready-pkg" ] || {
  echo "FAIL: expected ready-pkg, got $out" >&2; exit 1
}
[ "$(jq -r '.[0].rev' <<<"$out")" = "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ] || {
  echo "FAIL: unexpected rev: $out" >&2; exit 1
}
grep -q "manual-service: pinned by hand" "$work/err.log" || {
  echo "FAIL: missing manual-service note" >&2; exit 1
}
grep -q "no-auto-pin: pinned by hand" "$work/err.log" || {
  echo "FAIL: missing no-auto-pin note" >&2; exit 1
}
grep -q "regressed-pkg: behind" "$work/err.log" || {
  echo "FAIL: later red verdict did not override green" >&2; exit 1
}

echo "test-stale-nixpkgs-prs: ok"
