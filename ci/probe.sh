#!/usr/bin/env bash
# Temporary: proves that CI fails on a shell error. A later commit removes it.
set -euo pipefail
files=$1
rm $files
