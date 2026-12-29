#!/usr/bin/env bash
# Copyright (C) 2024-2026 Swissmakers GmbH
# Author: Michael André Reber
# License: AGPL-3.0-or-later
# https://github.com/getmatinee/matinee
#
# Assembles the Windows installer payload in dist/. With --installer it also compiles matinee.iss through the amake/innosetup Wine image

set -euo pipefail

cd "$(dirname "$0")"

NODE_VERSION="${NODE_VERSION:-24.21.0}"
WINSW_VERSION="v2.12.0"
WINSW_SHA256="05b82d46ad331cc16bdc00de5c6332c1ef818df8ceefcd49c726553209b3a0da"
ISCC_IMAGE="${ISCC_IMAGE:-docker.io/amake/innosetup}"

SOURCE=""
TAG=""
INSTALLER=no

usage() {
    echo "usage: $0 [--source /path|local | --tag vX.Y.Z] [--installer]" >&2
    exit 1
}

while [ $# -gt 0 ]; do
    case "$1" in
        --source) SOURCE="$2"; shift 2 ;;
        --tag) TAG="$2"; shift 2 ;;
        --installer) INSTALLER=yes; shift ;;
        *) usage ;;
    esac
done
[ -z "$SOURCE" ] || [ -z "$TAG" ] || usage
[ -n "$SOURCE" ] || [ -n "$TAG" ] || TAG="v$(cat VERSION)"

image="localhost/matinee-win-build:latest"
podman build -t "$image" -f containers/Containerfile containers

if [ -n "$SOURCE" ]; then
    version="$(./fetch-source.sh --source "$SOURCE" | tail -1)"
else
    version="$(./fetch-source.sh --tag "$TAG" | tail -1)"
fi

ffimage="localhost/matinee-win-ffmpeg:latest"
podman build -t "$ffimage" -f SOURCES/matinee-ffmpeg/Containerfile.windows \
    SOURCES/matinee-ffmpeg

. SOURCES/matinee-ffmpeg/versions.env
ffkey="$( (cat SOURCES/matinee-ffmpeg/build-windows.sh SOURCES/matinee-ffmpeg/common.sh SOURCES/matinee-ffmpeg/versions.env; cat SOURCES/matinee-ffmpeg/patches/*) | sha256sum | cut -c1-8)"
mkdir -p cache
ffmpegtar="matinee-ffmpeg-${FFMPEG_VERSION}-${ffkey}-win-x64.tar.zst"
if [ ! -f "cache/$ffmpegtar" ]; then
    podman run --rm -v "$PWD:/work:z" \
        -e JOBS="${JOBS:-4}" \
        -e WORKDIR=/work/cache/ffwork \
        -e FFMPEG_VERSION="$FFMPEG_VERSION" \
        -e PATCHDIR=/work/SOURCES/matinee-ffmpeg/patches \
        -e OUT="/work/cache/$ffmpegtar" \
        "$ffimage" /work/SOURCES/matinee-ffmpeg/build-windows.sh
fi

nodezip="node-v${NODE_VERSION}-win-x64.zip"
sh SOURCES/fetch-node.sh "$NODE_VERSION" "$nodezip" cache
linuxnode="node-v${NODE_VERSION}-linux-$(uname -m | sed 's/x86_64/x64/; s/aarch64/arm64/').tar.xz"
sh SOURCES/fetch-node.sh "$NODE_VERSION" "$linuxnode" cache
winsw="cache/WinSW-${WINSW_VERSION}-x64.exe"
if [ ! -f "$winsw" ]; then
    curl -fsSL -o "$winsw.part" \
        "https://github.com/winsw/winsw/releases/download/${WINSW_VERSION}/WinSW-x64.exe"
    mv "$winsw.part" "$winsw"
fi
echo "$WINSW_SHA256  $winsw" | sha256sum -c -

rm -rf dist
mkdir -p dist/server dist/web dist/node dist/ffmpeg dist/winsw

podman run --rm -v "$PWD:/work:z" -w /work "$image" bash -ec '
    tar --no-same-owner -xzf SOURCES/matinee-src.tar.gz -C /tmp
    src="/tmp/$(ls /tmp | grep ^matinee-)"
    cd "$src/matinee-server"
    CGO_ENABLED=0 GOOS=windows GOARCH=amd64 \
        go build -trimpath -buildvcs=false -o /work/dist/server/matinee-server.exe ./cmd/server
    mkdir -p /tmp/node
    tar --no-same-owner -xJf "/work/cache/'"$linuxnode"'" -C /tmp/node --strip-components=1
    export PATH="/tmp/node/bin:$PATH"
    cd "$src/matinee-web"
    export NEXT_TELEMETRY_DISABLED=1
    npm ci
    npm run build
    sh scripts/install-standalone.sh /work/dist/web
    # Next traced the Linux build of the native sharp module into the standalone tree, and image optimization needs the Windows one
    sharpver="$(node -p "require(\"/work/dist/web/node_modules/sharp/package.json\").version")"
    rm -rf /work/dist/web/node_modules/@img
    npm install --silent --no-save --prefix /tmp/sharp-win \
        --os=win32 --cpu=x64 "sharp@$sharpver"
    cp -a /tmp/sharp-win/node_modules/@img /work/dist/web/node_modules/
    tar --no-same-owner --zstd -xf "/work/cache/'"$ffmpegtar"'" -C /work/dist/ffmpeg
'

unzip -q -j "cache/$nodezip" "node-v${NODE_VERSION}-win-x64/node.exe" -d dist/node
cp "$winsw" dist/winsw/WinSW.exe
cp LICENSE dist/LICENSE

echo "payload assembled in dist/ (version $version)"

if [ "$INSTALLER" = yes ]; then
    mkdir -p out
    chmod 0777 out
    podman run --rm -v "$PWD:/work:z" -w /work "$ISCC_IMAGE" \
        "-DMyAppVersion=$version" matinee.iss
    echo "installer in out/:"
    ls -1 out
else
    echo "compile on Windows with: iscc -DMyAppVersion=$version matinee.iss"
fi
