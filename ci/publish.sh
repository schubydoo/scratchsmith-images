#!/usr/bin/env bash
# Make a registry hold the tested image, signed: publish.sh <repository> <tool> [leader]
# Needs <tool>.tar and root/ from the test job, a registry login, an id-token for cosign, and
# GITHUB_TOKEN with actions: read. It never starts the upstream program.
# The tags move last, and only to a verified image. If a move fails, the tags after it stay on the
# old image, which is signed too, and the next run repairs them.
#
# With a leader, a GHCR repository that already holds the tested image, this registry gets the same
# digest and the same fixed tag, whatever the number of this run is. That needs packages: read.
set -euo pipefail

repository=$1 tool=$2 leader=${3:-}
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

# The digest that the tags must have. Without a leader, it is the one behind the version tag, if
# that is the tested image.
want=""
compare=("${moving[@]}")
if [ -n "$leader" ]; then
  want=$(look_up "$leader:${moving[0]}")
  [ "$(contents < "$tmp/manifest")" = "$tested" ] || {
    echo "::error::$leader:${moving[0]} is not the tested image"
    exit 1
  }
  # The newest fixed tag of that digest. An older run made it if the image has not changed since.
  package=${leader#ghcr.io/*/}
  # shellcheck disable=SC2016 # $digest belongs to jq
  gh api --paginate \
    "users/$GITHUB_REPOSITORY_OWNER/packages/container/${package//\//%2F}/versions?per_page=100" \
    --jq '.[] | .name as $digest | .metadata.container.tags[] | "\($digest) \(.)"' > "$tmp/tags"
  number=$(awk -v start="$want ${moving[0]}-r" \
    'index($0, start) == 1 { print substr($0, length(start) + 1) }' "$tmp/tags" | sort -n | tail -1)
  [[ $number =~ ^[0-9]+$ ]] || { echo "::error::$leader has no fixed tag for $want"; exit 1; }
  fixed="${moving[0]}-r$number"
  compare+=("$fixed")
fi

echo "== compare the tags with the tested image"
changed=""
for tag in "${compare[@]}"; do
  digest=$(look_up "$repository:$tag")
  if [ -z "$digest" ]; then
    changed="$tag does not exist"
  elif [ "$(contents < "$tmp/manifest")" != "$tested" ] || [ "$digest" != "${want:=$digest}" ]; then
    changed="$tag is another image"
  fi
done
# Do not sign an image again only because a tag is missing or wrong.
image=""
if [ -n "$want" ]; then
  digest=$(look_up "$repository@$want")
  if [ -z "$digest" ]; then
    changed="the image does not exist"
  elif ci/verify.sh "$repository@$want"; then
    image="$repository@$want"
  else
    changed="the signature or the SBOM does not verify"
  fi
fi
if [ -z "$changed" ]; then
  echo "unchanged: $image"
  exit 0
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
  echo "::error::$fixed is already another image, and it never moves. For GHCR, start a new run, which" \
    "takes a new number."
  exit 1
}

if [ -z "$image" ]; then
  echo "== pack again, and compare with the tested archive"
  pack --oci-archive "$tmp/again.tar" > /dev/null
  cmp "$tool.tar" "$tmp/again.tar"

  echo "== push without a tag, and compare before anything is signed"
  pack --push "$repository" --push-untagged > "$tmp/report"
  image=$(jq -er .pushed "$tmp/report")
  digest=$(look_up "$image")
  [ "$image" = "$repository@$digest" ] || { echo "::error::$image is not in the registry"; exit 1; }
  [ "$(contents < "$tmp/manifest")" = "$tested" ] || {
    echo "::error::$image is not the tested image"
    exit 1
  }
  # If a new scratchsmith writes another manifest for the same contents, GHCR stays "unchanged" with
  # the old digest. A repair that has to push then fails here until the contents change.
  [ -z "$leader" ] || [ "$digest" = "$want" ] || {
    echo "::error::$image has not the digest of $leader, $want"
    exit 1
  }

  echo "== sign the image, and attest the SBOM"
  pack --push "$repository" --push-untagged --sign --sbom > "$tmp/report"
  signed=$(jq -er .pushed "$tmp/report")
  [ "$signed" = "$image" ] || { echo "::error::signed $signed, not $image"; exit 1; }
  ci/verify.sh "$image"
fi
digest=${image#*@}

echo "== move the tags"
found=$(look_up "$repository:$fixed")
[ -z "$found" ] || [ "$found" = "$digest" ] || {
  echo "::error::$fixed is already $found, and it never moves"
  exit 1
}
for tag in "$fixed" "${moving[@]}"; do
  # Docker Hub refuses each write to a fixed tag that exists, so leave a tag that is right.
  found=$(look_up "$repository:$tag")
  [ "$found" != "$digest" ] || continue
  # Without --prefer-index=false, the tag gets a new index around the image, which nobody signed.
  docker buildx imagetools create --prefer-index=false --tag "$repository:$tag" "$image"
  found=$(look_up "$repository:$tag")
  [ "$found" = "$digest" ] || { echo "::error::$tag is '$found', not $digest"; exit 1; }
done
echo "published: $image as $fixed ${moving[*]}" | tee -a "$GITHUB_STEP_SUMMARY"
