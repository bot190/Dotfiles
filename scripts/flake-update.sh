#!/usr/bin/env bash
# Update flake inputs and commit flake.lock with a message saying what moved.
#
#   flake-update.sh          update every input
#   flake-update.sh a b      update only inputs a and b
#
# NIX overrides the nix command (e.g. NIX="nix --accept-flake-config").
# For GitHub inputs the message links the compare view, and lists the commits
# when there are at most MAX_COMMITS of them (needs an authenticated gh).
#
# Other flakes keep a copy of this script; change them together.
set -euo pipefail

MAX_COMMITS=${MAX_COMMITS:-20}
read -ra nix <<<"${NIX:-nix}"

cd "$(git rev-parse --show-toplevel)"

if ! git diff --quiet HEAD -- flake.lock; then
  echo "flake.lock has uncommitted changes; commit or discard them first" >&2
  exit 1
fi

"${nix[@]}" flake update "$@"

if git diff --quiet HEAD -- flake.lock; then
  echo "flake.lock is unchanged; nothing to commit"
  exit 0
fi

# One tab-separated line per changed input path (e.g. dotfiles/nixpkgs):
# path, old description, new description, owner/repo, old rev, new rev.
# GitHub fields are empty for other input types.
# shellcheck disable=SC2016 # $vars below are jq's, not the shell's
changes=$(git show HEAD:flake.lock | jq -r --slurpfile new flake.lock '
  # Map every input path to its locked ref. Follows (arrays) are skipped:
  # they point at a node listed under its own path.
  def locked_inputs($lock; $node; $prefix):
    ($lock.nodes[$node].inputs // {}) | to_entries[]
    | select(.value | type == "string")
    | ($prefix + .key) as $path
    | {key: $path, value: $lock.nodes[.value].locked},
      locked_inputs($lock; .value; $path + "/");
  def by_path($lock): [locked_inputs($lock; $lock.root; "")] | from_entries;
  def describe:
    if . == null then "(none)"
    else (.rev // .narHash)[0:12]
      + (if .lastModified then " (\(.lastModified | todate[0:10]))" else "" end)
    end;

  by_path(.) as $old | by_path($new[0]) as $new
  | ($old + $new | keys[]) as $path
  | select($old[$path] != $new[$path])
  | $old[$path] as $o | $new[$path] as $n
  | [ $path, ($o | describe), ($n | describe),
      (if $o.type == "github" and $n.type == "github" and $o.owner == $n.owner and $o.repo == $n.repo
       then "\($n.owner)/\($n.repo)", $o.rev, $n.rev
       else "", "", "" end) ]
  | @tsv
')

if [ -z "$changes" ]; then
  echo "flake.lock changed but no input moved; commit it by hand" >&2
  exit 1
fi

# Subject: the top-level inputs whose tree changed.
mapfile -t names < <(cut -f1 <<<"$changes" | cut -d/ -f1 | awk '!seen[$0]++')
case ${#names[@]} in
  1) subject="chore: update ${names[0]}" ;;
  2) subject="chore: update ${names[0]} and ${names[1]}" ;;
  3) subject="chore: update ${names[0]}, ${names[1]} and ${names[2]}" ;;
  *) subject="chore: update ${#names[@]} flake inputs" ;;
esac

body=""
while IFS=$'\t' read -r path old new repo old_rev new_rev; do
  body+="- $path: $old -> $new"$'\n'
  [ -n "$repo" ] || continue
  url="https://github.com/$repo/compare/${old_rev:0:12}...${new_rev:0:12}"
  # Non-merge commit subjects, or nothing if gh can't reach the repo.
  if compare=$(gh api "repos/$repo/compare/$old_rev...$new_rev" \
    --jq '.total_commits, (.commits[] | select(.parents | length == 1) | .commit.message | split("\n")[0])' \
    2>/dev/null); then
    total=$(head -n1 <<<"$compare")
    if [ "$total" -le "$MAX_COMMITS" ]; then
      body+="  $url"$'\n'
      while IFS= read -r line; do
        [ -n "$line" ] && body+="  - $line"$'\n'
      done < <(tail -n +2 <<<"$compare")
    else
      body+="  $url ($total commits)"$'\n'
    fi
  else
    body+="  $url"$'\n'
  fi
done <<<"$changes"

printf '%s\n\n%s' "$subject" "$body" | git commit -s -F - -- flake.lock
