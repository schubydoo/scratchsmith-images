#!/usr/bin/env bash
# Make the Debian root that the libraries come from: root.sh <packages.txt> <dir>
# Writes <dir>, and <dir>.tar for the jobs that must pack from the same root.
set -euo pipefail

packages=$1 dir=$2
base=debian:13

for try in 1 2 3; do
  docker pull -q "$base" && break
  [ "$try" -lt 3 ] || exit 1
  sleep 30
done
digest=$(docker image inspect "$base" --format '{{index .RepoDigests 0}}')
echo "Base image: $digest"

# The upgrade takes Debian's security fixes without waiting for a new base image. Without
# Error-Mode=any, apt-get update exits 0 when it could not reach a repository.
names=()
while read -r name; do
  case $name in "" | "#"*) ;; *) names+=("$name") ;; esac
done < "$packages"
# shellcheck disable=SC2016 # the shell in the container expands "$@"
cid=$(docker create "$digest" sh -euc '
  export DEBIAN_FRONTEND=noninteractive
  apt-get -o APT::Update::Error-Mode=any -o Acquire::Retries=3 -q update
  apt-get -o Acquire::Retries=3 -qy upgrade
  apt-get -o Acquire::Retries=3 -qy install --no-install-recommends "$@"
' sh ca-certificates "${names[@]}")
trap 'docker rm -f "$cid" >/dev/null' EXIT
docker start -a "$cid"

docker export "$cid" -o "$dir.tar"
mkdir "$dir"
tar -xf "$dir.tar" -C "$dir" --no-same-owner
