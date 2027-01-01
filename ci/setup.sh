#!/usr/bin/env bash
# Install the pinned scratchsmith and syft on a GitHub runner. Needs GH_TOKEN for the attestation.
set -euo pipefail

SCRATCHSMITH_VERSION="2.10.0"
SCRATCHSMITH_SHA256="e902315b3c60e74b98b63a378a6d6b89a026ed4bfd754a22feccbddc666e1b58"
SYFT_VERSION="1.58.0"
SYFT_SHA256="8bf6b1b9f1cd0b9eaca595f8f4b45f5d2815850a5b0f78d31fac0023772d24e8"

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
