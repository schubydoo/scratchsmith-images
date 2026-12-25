#!/usr/bin/env bash
# Run real work in the uv image: test.sh <image> [pack report]
# With the report of the pack, it also checks the copyright file of each bundled Debian package.
set -euo pipefail

image=$1 report=${2:-}
tmp=$(mktemp -d)
cid=$(docker create "$image")
trap 'docker rm "$cid" >/dev/null; rm -rf "${tmp:?}"' EXIT

fail() { echo "::error::$*"; exit 1; }
run() {
  docker run --rm --read-only --cap-drop ALL --security-opt no-new-privileges \
    --tmpfs /tmp:mode=1777,exec "$@"
}

echo "== the image"
user=$(docker inspect "$cid" --format '{{.Config.User}}')
[ "$user" = 65532:65532 ] || fail "the user is '$user'"
description=$(docker inspect "$cid" \
  --format '{{index .Config.Labels "org.opencontainers.image.description"}}')
[[ $description == Unofficial* ]] || fail "the description is '$description'"
docker export "$cid" | tar -t > "$tmp/files"
grep -qx 'usr/local/bin/uv' "$tmp/files" || fail "the file list has no uv"
if grep -E '(^|/)(ba|da|)sh$' "$tmp/files"; then fail "the image has a shell"; fi

if [ -n "$report" ]; then
  echo "== the copyright files"
  packages=$(jq -er '.packages[].name' "$report")
  for package in $packages; do
    # gcc-14-base holds the file, and libgcc-s1 only links to it. The image has it as libgcc-s1.
    case $package in gcc-*-base) doc=libgcc-s1 ;; *) doc=$package ;; esac
    grep -qx "usr/share/doc/$doc/copyright" "$tmp/files" || fail "no copyright file for $package"
    echo "$package"
  done
fi

echo "== change the version of a project, with no network"
mkdir "$tmp/project"
cat > "$tmp/project/pyproject.toml" <<'EOF'
[project]
name = "demo"
version = "0.1.0"
requires-python = ">=3.9"
dependencies = []
EOF
sed 's/^version = "0.1.0"$/version = "0.2.0"/' "$tmp/project/pyproject.toml" > "$tmp/expected"
# The image runs as its own user, so let that user write the project.
chmod 755 "$tmp"
chmod 777 "$tmp/project"
chmod 666 "$tmp/project/pyproject.toml"
run --network none -v "$tmp/project:/p" "$image" \
  --no-cache --offline version --bump minor --frozen --project /p
diff "$tmp/expected" "$tmp/project/pyproject.toml" || fail "the project file is wrong"

echo "== download a Python and a package, and fetch a page over HTTPS"
fetch_page() {
  run "$image" run --python 3.13 --no-project --with requests python -c \
    'import requests; print(requests.get("https://pypi.org/", timeout=30).status_code)'
}
out=$(fetch_page) || { echo "failed, one more try"; sleep 10; out=$(fetch_page); }
[ "$out" = 200 ] || fail "the page gave '$out'"
echo "$out"
