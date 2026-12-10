#!/bin/sh
# Writes bucket/ztk.json for a version into a checkout of the Scoop
# bucket (beetlebugorg/scoop-bucket). The release workflow runs this
# script.
#
#   packaging/scoop/bucket.sh <version> <dist folder> <bucket folder>
#
# The version is the tag with no v (0.1.0-alpha). The dist folder has
# the archives of the release.
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
set -eu

version=${1:?usage: bucket.sh <version> <dist> <bucket>}
dist=${2:?usage: bucket.sh <version> <dist> <bucket>}
bucket=${3:?usage: bucket.sh <version> <dist> <bucket>}
repo=${GITHUB_REPOSITORY:-beetlebugorg/ztk}
here=$(dirname "$0")
releases="https://github.com/$repo/releases/download/v$version"

sha=$(sha256sum "$dist/ztk-$version-x86_64-windows.zip" | cut -d' ' -f1)

mkdir -p "$bucket/bucket"
sed -e "s|@VERSION@|$version|g" \
    -e "s|@RELEASES@|$releases|g" \
    -e "s|@SHA_X86_64_WINDOWS@|$sha|" \
    "$here/ztk.json.in" > "$bucket/bucket/ztk.json"
