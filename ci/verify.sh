#!/usr/bin/env bash
# Check that the nightly workflow on main signed an image and its SBOM: verify.sh <image>
set -euo pipefail

scratchsmith verify "$1" --sbom \
  --certificate-identity \
  https://github.com/schubydoo/scratchsmith-images/.github/workflows/nightly.yml@refs/heads/main \
  --certificate-oidc-issuer https://token.actions.githubusercontent.com
