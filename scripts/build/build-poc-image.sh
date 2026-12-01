#!/bin/bash
# Copyright New Relic, Inc. All rights reserved.
# SPDX-License-Identifier: Apache-2.0

# Builds a multi-arch POC image of a distribution from prebuilt Linux binaries, outside goreleaser.
# Mirrors the `dockers` + `docker_manifests` sections of the distribution's .goreleaser.yaml:
# one image per arch (<tag>-amd64, <tag>-arm64), then a manifest list <tag>.
# Needs Docker with buildx, and qemu binfmt for the non-native arch.
#
# Usage: build-poc-image.sh -d <distribution> -r <registry> -t <tag> -b <binaries dir> [-p]
#   <binaries dir> holds <distribution>-amd64 and <distribution>-arm64 (Linux builds from build.sh)
#   -p pushes the per-arch images and creates the manifest list; without it, images are only loaded locally.

set -euo pipefail

REPO_DIR="$(cd "$(dirname "$0")/../.." && pwd)"
push=false

while getopts d:r:t:b:p flag
do
    case "${flag}" in
        d) distribution=${OPTARG};;
        r) registry=${OPTARG};;
        t) tag=${OPTARG};;
        b) bindir=${OPTARG};;
        p) push=true;;
        *) exit 1;;
    esac
done

if [[ -z "${distribution:-}" || -z "${registry:-}" || -z "${tag:-}" || -z "${bindir:-}" ]]; then
    echo "Usage: $0 -d <distribution> -r <registry> -t <tag> -b <binaries dir> [-p]"
    exit 1
fi

dist_dir="${REPO_DIR}/distributions/${distribution}"
image="${registry}/${distribution}"
revision="${REVISION:-$(git -C "$REPO_DIR" rev-parse HEAD 2>/dev/null || echo unknown)}"

for arch in amd64 arm64; do
    ctx="$(mktemp -d)"
    cp "${bindir}/${distribution}-${arch}" "${ctx}/${distribution}"
    cp "${dist_dir}/config.yaml" "${dist_dir}/Dockerfile" "${ctx}/"

    docker buildx build "$ctx" \
        --pull \
        --load \
        --platform "linux/${arch}" \
        --build-arg "DIST_NAME=${distribution}" \
        --label "org.opencontainers.image.created=$(date -u +%Y-%m-%dT%H:%M:%SZ)" \
        --label "org.opencontainers.image.name=${distribution}" \
        --label "org.opencontainers.image.revision=${revision}" \
        --label "org.opencontainers.image.version=${tag}" \
        --label "org.opencontainers.image.licenses=Apache-2.0" \
        -t "${image}:${tag}-${arch}"
    rm -rf "$ctx"

    if [[ "$push" == true ]]; then
        docker push "${image}:${tag}-${arch}"
    fi
done

if [[ "$push" == true ]]; then
    docker buildx imagetools create -t "${image}:${tag}" "${image}:${tag}-amd64" "${image}:${tag}-arm64"
    docker buildx imagetools inspect "${image}:${tag}"
fi
