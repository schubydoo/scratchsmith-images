#!/usr/bin/env bash
# Make a registry hold the tested image, signed: publish.sh <repository> <tool>
# Needs <tool>.tar and root/ from the test job, a registry login, an id-token for cosign, and
# GITHUB_TOKEN with actions: read. It never starts the upstream program.
# The tags move last, and only to a verified image. If a move fails, the tags after it stay on the
# old image, which is signed too, and the next run repairs them.
set -euo pipefail

repository=$1 tool=$2
tmp=$(mktemp -d)
trap 'rm -rf "${tmp:?}"' EXIT

# Print the digest behind a reference and save its manifest in $tmp/manifest. Print nothing if the
# registry says that it does not exist. Any other error fails.
look_up() {
  if docker buildx imagetools inspect --raw "$1" > "$tmp/manifest" 2> "$tmp/error"; then
    echo "sha256:$(sha256sum < "$tmp/manifest" | cut -d' ' -f1)"
  elif ! grep -qxF "ERROR: $1: not found" "$tmp/error"; then
    cat "$tmp/error" >&2
    echo "::error::cannot read $1" >&2
    return 1
  fi
}

# Print the digests of the configuration and the layers of the manifest on stdin.
contents() { jq -cer '[.config.digest, .layers[].digest]'; }

pack() {
  scratchsmith pack --config "tools/$tool/scratchsmith.toml" --sysroot root --format json "$@"
}

digest=$(tar -xOf "$tool.tar" index.json | jq -er '.manifests[0].digest')
tested=$(tar -xOf "$tool.tar" "blobs/sha256/${digest#sha256:}" | contents)
tags=$(ci/tags.sh "$tool")
mapfile -t moving <<<"$tags"
fixed="${moving[0]}-r$GITHUB_RUN_NUMBER"

echo "== compare the tags with the tested image"
current="" changed=""
for tag in "${moving[@]}"; do
  digest=$(look_up "$repository:$tag")
  : "${current:=$digest}"
  if [ -z "$digest" ]; then
    changed="$tag does not exist"
  elif [ "$digest" != "$current" ] || [ "$(contents < "$tmp/manifest")" != "$tested" ]; then
    changed="$tag is another image"
  fi
done
if [ -z "$changed" ]; then
  if ci/verify.sh "$repository@$current"; then
    echo "unchanged: $repository@$current"
    exit 0
  fi
  changed="the signature or the SBOM does not verify"
fi
echo "changed: $changed"

echo "== check that this run may publish"
newest=$(gh api "repos/$GITHUB_REPOSITORY/actions/workflows/nightly.yml/runs?branch=main&per_page=100" \
  --jq '[.workflow_runs[].run_number] | max')
[ "$newest" = "$GITHUB_RUN_NUMBER" ] || {
  echo "::error::this is run $GITHUB_RUN_NUMBER, and the newest nightly run on main is '$newest'." \
    "An older run could bring back an older image. This holds also if the newer run failed" \
    "or has not finished, because the next nightly run repairs that."
  exit 1
}
found=$(look_up "$repository:$fixed")
[ -z "$found" ] || [ "$(contents < "$tmp/manifest")" = "$tested" ] || {
  echo "::error::$fixed is already another image, and it never moves. Start a new run."
  exit 1
}

echo "== pack again, and compare before anything is signed"
pack --oci-archive "$tmp/again.tar" > /dev/null
cmp "$tool.tar" "$tmp/again.tar"

echo "== push without a tag, sign, and attest the SBOM"
pack --push "$repository" --push-untagged --sign --sbom > "$tmp/report"
image=$(jq -er .pushed "$tmp/report")
digest=$(look_up "$image")
[ "$image" = "$repository@$digest" ] || { echo "::error::$image is not in the registry"; exit 1; }
[ "$(contents < "$tmp/manifest")" = "$tested" ] || {
  echo "::error::$image is not the tested image"
  exit 1
}
ci/verify.sh "$image"

echo "== move the tags"
found=$(look_up "$repository:$fixed")
[ -z "$found" ] || [ "$found" = "$digest" ] || {
  echo "::error::$fixed is already $found, and it never moves"
  exit 1
}
for tag in "$fixed" "${moving[@]}"; do
  # Without --prefer-index=false, the tag gets a new index around the image, which nobody signed.
  docker buildx imagetools create --prefer-index=false --tag "$repository:$tag" "$image"
  found=$(look_up "$repository:$tag")
  [ "$found" = "$digest" ] || { echo "::error::$tag is '$found', not $digest"; exit 1; }
done
echo "published: $image as $fixed ${moving[*]}" | tee -a "$GITHUB_STEP_SUMMARY"
