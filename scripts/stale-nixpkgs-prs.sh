#!/usr/bin/env bash
# Lists the nixpkgs-prs.json entries whose PR moved past the pin and whose new
# head has a green nixpkgs-review-gha result triggered by REVIEWER: a commit
# that was built and that we chose to run. Prints a JSON array of {name, rev}.
# Entries with NixOS modules are services: those are pinned by hand only.
set -euo pipefail

prs_file=${1:-nixpkgs-prs.json}
reviewer=${REVIEWER:-kleinbem}

jq -r 'to_entries[] | select(.value.modules // {} | length > 0) | "\(.key): has modules, pin by hand"' "$prs_file" >&2
entries=$(jq -r 'to_entries[] | select(.value.modules // {} | length == 0) | [.key, .value.pr, (.value.upstream // "NixOS/nixpkgs"), .value.rev] | @tsv' "$prs_file")

out='[]'
while IFS=$'\t' read -r name pr upstream rev; do
  [[ -n $name ]] || continue
  if ! pull=$(gh api "repos/$upstream/pulls/$pr" --jq '[.state, .head.sha] | @tsv'); then
    echo "$name: can't read $upstream#$pr, skipped" >&2
    continue
  fi
  IFS=$'\t' read -r state head <<<"$pull"
  if [[ $state != open || $head == "$rev" ]]; then
    continue
  fi
  # The newest review-gha result for exactly this commit decides: a later red
  # run of the same commit wins over an earlier green one.
  if ! verdicts=$(gh api --paginate "repos/$upstream/issues/$pr/comments" \
    --jq ".[] | select(.user.login == \"nixpkgs-review-gha\")
              | select(.body | contains(\"Commit: [\`$head\`]\"))
              | select(.body | contains(\"Triggered by @$reviewer \"))
              | .body | startswith(\"## :white_check_mark:\")"); then
    echo "$name: can't read the comments of $upstream#$pr, skipped" >&2
    continue
  fi
  verdict=$(tail -n1 <<<"$verdicts")
  if [[ $verdict == true ]]; then
    echo "$name: ${rev:0:12} -> ${head:0:12} (green review)" >&2
    out=$(jq -c --arg n "$name" --arg r "$head" '. + [{name: $n, rev: $r}]' <<<"$out")
  else
    echo "$name: behind (${rev:0:12}, PR at ${head:0:12}), no green review of $reviewer for that commit" >&2
  fi
done <<<"$entries"

echo "$out"
