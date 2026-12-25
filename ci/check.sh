#!/usr/bin/env bash
# Check an image as a user gets it, with no login: check.sh <repository> <tool>
# All tags that move must be one image, which is signed and does its work.
set -euo pipefail

repository=$1 tool=$2
log=$(mktemp)
trap 'rm -f "$log"' EXIT

# Run a command that reads from the registry. A pull limit says nothing about the image, so wait and
# try again. If the limit stays, fail with an error that names it.
from_registry() {
  local pause
  for pause in 60 240 0; do
    if "$@" 2>&1 | tee "$log"; then return; fi
    grep -qiE 'toomanyrequests|too many requests|pull rate limit' "$log" || return 1
    [ "$pause" = 0 ] || { echo "pull limit, next try in $pause s"; sleep "$pause"; }
  done
  echo "::error title=Pull limit::the registry's pull limit stopped the check of $repository." \
    "This does not mean that the image is bad."
  exit 1
}

tags=$(ci/tags.sh "$tool")
first=""
for tag in $tags; do
  echo "== $repository:$tag"
  from_registry docker pull "$repository:$tag"
  digest=$(sed -n 's/^Digest: //p' "$log")
  [[ $digest =~ ^sha256:[0-9a-f]{64}$ ]] || { echo "::error::no digest for $tag"; exit 1; }
  [ "$digest" = "${first:=$digest}" ] || {
    echo "::error::$tag is $digest, but the version tag is $first"
    exit 1
  }
done
from_registry ci/verify.sh "$repository@$first"
"tools/$tool/test.sh" "$repository@$first"
