#!/usr/bin/env bash
# Print the tags that move to a new image of a tool, one per line, the version first: tags.sh <tool>
set -euo pipefail

version=$(python3 -I -c 'import sys, tomllib
print(tomllib.load(open(sys.argv[1], "rb"))["fetch"]["source"].rpartition("@")[2])' \
  "tools/$1/scratchsmith.toml")
[[ $version =~ ^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$ ]] || {
  echo "::error::the version '$version' is not X.Y.Z" >&2
  exit 1
}
# Before 1.0, a new minor version can break its users, so the short tag names it too.
short=${BASH_REMATCH[1]}
[ "$short" != 0 ] || short=0.${BASH_REMATCH[2]}
printf '%s\n' "$version" "$short" latest
