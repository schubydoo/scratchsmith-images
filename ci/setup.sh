#!/usr/bin/env bash
# Install the pinned scratchsmith and syft on a GitHub runner. Needs GH_TOKEN for the attestation.
set -euo pipefail

# renovate: datasource=github-releases depName=schubydoo/scratchsmith
SCRATCHSMITH_VERSION="2.7.4"
SCRATCHSMITH_SHA256="7ac85e3e3cadf0764dded13112be4dedd67eb2902d41b8fc76fe476d527cbaa5" # for 2.7.4
# renovate: datasource=github-releases depName=anchore/syft
SYFT_VERSION="1.58.0"
SYFT_SHA256="8bf6b1b9f1cd0b9eaca595f8f4b45f5d2815850a5b0f78d31fac0023772d24e8" # for 1.58.0

dir="$RUNNER_TEMP/tools"
mkdir -p "$dir"
cd "$dir"

fetch() { # <url> <sha256>
  curl -fsSL --retry 8 --retry-all-errors -O "$1"
  echo "$2  ${1##*/}" | sha256sum -c --strict -
}

name="scratchsmith-v${SCRATCHSMITH_VERSION}-linux-amd64"
fetch "https://github.com/schubydoo/scratchsmith/releases/download/v${SCRATCHSMITH_VERSION}/$name.tar.gz" \
  "$SCRATCHSMITH_SHA256"
gh attestation verify "$name.tar.gz" --repo schubydoo/scratchsmith \
  --signer-workflow schubydoo/scratchsmith/.github/workflows/release-binaries.yml \
  --source-ref refs/heads/main
tar -xzf "$name.tar.gz" --strip-components=1 "$name/scratchsmith"

name="syft_${SYFT_VERSION}_linux_amd64.tar.gz"
fetch "https://github.com/anchore/syft/releases/download/v${SYFT_VERSION}/$name" "$SYFT_SHA256"
tar -xzf "$name" syft

./scratchsmith --version
./syft --version
echo "$dir" >> "$GITHUB_PATH"
