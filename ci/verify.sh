#!/usr/bin/env bash
# Check that the nightly workflow on main signed an image and its SBOM: verify.sh <image>
set -euo pipefail

# A short outage must not look like a bad signature, because publish.sh then signs again.
for pause in 20 60 120 0; do
  scratchsmith verify "$1" --sbom \
    --certificate-identity \
    https://github.com/schubydoo/scratchsmith-images/.github/workflows/nightly.yml@refs/heads/main \
    --certificate-oidc-issuer https://token.actions.githubusercontent.com && exit 0
  [ "$pause" = 0 ] || { echo "not verified, next try in $pause s" >&2; sleep "$pause"; }
done
exit 1
