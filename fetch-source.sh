#!/usr/bin/env bash
# Copyright (C) 2024-2026 Swissmakers GmbH
# Author: Michael André Reber
# License: AGPL-3.0-or-later
# https://github.com/getmatinee/matinee
#
# Produces SOURCES/matinee-src.tar.gz from a local workspace or the component repos at a tag, and prints the version on stdout
set -euo pipefail

REPO_BASE="${REPO_BASE:-https://github.com/getmatinee}"
FFMPEG_REF="${FFMPEG_REF:-7d045d82b547a1fbaa85a1d51e982a18f5f2f90a}"
OUTDIR="${OUTDIR:-$(pwd)/SOURCES}"

usage() {
    echo "usage: $0 --source /path/to/workspace|local | --tag vX.Y.Z" >&2
    exit 1
}

SOURCE=""
TAG=""
while [ $# -gt 0 ]; do
    case "$1" in
        --source) SOURCE="$2"; shift 2 ;;
        --tag) TAG="$2"; shift 2 ;;
        *) usage ;;
    esac
done
[ -n "$SOURCE" ] || [ -n "$TAG" ] || usage
[ -z "$SOURCE" ] || [ -z "$TAG" ] || usage

# The keyword local stands for the umbrella workspace this packaging repo lives in
if [ "$SOURCE" = local ]; then
    SOURCE="$(cd "$(dirname "$0")/../.." && pwd)"
fi

workdir="$(mktemp -d)"
trap 'rm -rf "$workdir"' EXIT

if [ -n "$TAG" ]; then
    [[ "$TAG" =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]] || usage
    git clone --quiet --depth 1 --branch "$TAG" \
        "$REPO_BASE/matinee-server.git" "$workdir/src/matinee-server" >&2
    git clone --quiet --depth 1 --branch "$TAG" \
        "$REPO_BASE/matinee-web.git" "$workdir/src/matinee-web" >&2
    git init --quiet "$workdir/src/matinee-ffmpeg"
    git -C "$workdir/src/matinee-ffmpeg" fetch --quiet --depth 1 \
        "$REPO_BASE/matinee-ffmpeg.git" "$FFMPEG_REF" >&2
    git -C "$workdir/src/matinee-ffmpeg" checkout --quiet --detach FETCH_HEAD
    cp "$workdir/src/matinee-server/LICENSE" "$workdir/src/LICENSE"
    SOURCE="$workdir/src"
fi

[ -f "$SOURCE/matinee-server/internal/product/product.go" ] || {
    echo "error: $SOURCE is not a Matinee workspace" >&2
    exit 1
}

version="$(sed -n 's/.*Version[[:space:]]*=[[:space:]]*"\([0-9][0-9.]*\)".*/\1/p' \
    "$SOURCE/matinee-server/internal/product/product.go" | head -1)"
[ -n "$version" ] || { echo "error: could not derive version" >&2; exit 1; }

if [ -n "$TAG" ] && [ "$TAG" != "v$version" ]; then
    echo "error: tag $TAG does not match server version $version" >&2
    exit 1
fi
web_version="$(sed -n 's/^[[:space:]]*[{]*[[:space:]]*"version"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' "$SOURCE/matinee-web/package.json" | head -1)"
if [ "$web_version" != "$version" ]; then
    echo "error: web version $web_version does not match server version $version" >&2
    exit 1
fi

mkdir -p "$OUTDIR"
# Only ship source, public READMEs and example settings. Prune private directories before traversing them
(
    cd "$SOURCE"
    find matinee-server matinee-web matinee-ffmpeg LICENSE \
        \( -name '.*' ! -name '.env.example' -o -name '_dev' -o -name '__pycache__' \
           -o -name 'node_modules' -o -name 'out-build' -o -path 'matinee-server/dev-data' \
           -o -path 'matinee-ffmpeg/ffmpeg' -o -path 'matinee-ffmpeg/nv-codec-headers' \) -prune -o \
        \( -name '*.md' ! -name 'README.md' -o -name '*.log' -o -name '*.tsbuildinfo' \
           -o -name '*.sqlite*' -o -name '*.db*' -o -name '*.tar.xz' -o -name '*.tar.zst' \
           -o -name '*.exe' -o -name '*.test' -o -name '*.out' -o -name 'go.work' \
           -o -path 'matinee-server/server' -o -path 'matinee-server/matinee-server' \) -o -print0
) | tar czf "$OUTDIR/matinee-src.tar.gz" \
    --transform "s,^,matinee-$version/," \
    -C "$SOURCE" --no-recursion --null -T -

rm -rf "$OUTDIR/matinee-ffmpeg"
mkdir -p "$OUTDIR/matinee-ffmpeg"
cp "$SOURCE"/matinee-ffmpeg/*.sh "$SOURCE/matinee-ffmpeg/versions.env" \
    "$OUTDIR/matinee-ffmpeg/"
cp "$SOURCE"/matinee-ffmpeg/Containerfile.windows "$OUTDIR/matinee-ffmpeg/" 2>/dev/null || true
cp -r "$SOURCE/matinee-ffmpeg/patches" "$OUTDIR/matinee-ffmpeg/patches"
cp "$SOURCE/matinee-web/scripts/fetch-node.sh" "$OUTDIR/fetch-node.sh"

echo "source: $OUTDIR/matinee-src.tar.gz (version $version)" >&2
echo "$version"
