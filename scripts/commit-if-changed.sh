#!/usr/bin/env bash
# Commits and pushes one file, only when it really changed.
# Usage: commit-if-changed.sh <file> [commit message]
set -euo pipefail

file="${1:?usage: commit-if-changed.sh <file> [message]}"
message="${2:-chore: update learning streak card}"

if [ ! -f "$file" ]; then
  echo "::error::$file does not exist, nothing to commit."
  exit 1
fi

git add -- "$file"
if git diff --cached --quiet -- "$file"; then
  echo "No change in $file, nothing to commit."
  exit 0
fi

# A runner has no Git identity: give one to every command that writes a commit.
bot=(git -c user.name="github-actions[bot]"
     -c user.email="41898282+github-actions[bot]@users.noreply.github.com")

"${bot[@]}" commit -m "$message" -- "$file"

# Someone else may have pushed in the meantime: retry once, replaying only this file on top of
# the new remote head. It goes through a private index, so the working tree, the index and
# whatever earlier steps of the job left in them are never touched (no rebase, no stash).
if ! git push; then
  git fetch
  branch="$(git symbolic-ref --short HEAD)"
  remote="$(git config "branch.$branch.remote")"
  ref="$(git config "branch.$branch.merge")"
  private="$(mktemp -d)"
  trap 'rm -rf "$private"' EXIT
  GIT_INDEX_FILE="$private/index" git read-tree '@{upstream}'
  # -z end to end: without it git quotes accented paths, and the quotes would become the name.
  git ls-tree -z --full-name HEAD -- "$file" | GIT_INDEX_FILE="$private/index" git update-index -z --index-info
  tree="$(GIT_INDEX_FILE="$private/index" git write-tree)"
  if [ "$tree" = "$(git rev-parse '@{upstream}^{tree}')" ]; then
    echo "The remote already has this $file, nothing to push."
    exit 0
  fi
  retry="$("${bot[@]}" commit-tree "$tree" -p '@{upstream}' -m "$message")"
  git push "$remote" "$retry:$ref"
fi
echo "Committed and pushed $file."
