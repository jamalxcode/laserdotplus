#!/usr/bin/env bash
# Builds the Go side for the Swift app: laserdotd, bundled beside the app.
# Usage: [VERSION=0.2.5] app/scripts/build-go.sh [host|universal]   (default: host)
# VERSION must match the one given to bundle.sh: the app replaces a running
# laserdotd that reports another version.
# Output: app/build/go/laserdotd.
set -euo pipefail
cd "$(dirname "$0")/../.."
MODE="${1:-host}"
OUT=app/build/go
mkdir -p "$OUT"
build() { # build <goarch> <suffix>
  CGO_ENABLED=0 GOOS="$(go env GOOS)" GOARCH="$1" go build -trimpath -ldflags "-X github.com/jamalxcode/laserdotplus/internal/daemon.Version=${VERSION:-0.1.0}" -o "$OUT/laserdotd$2" ./cmd/laserdotd
}
case "$MODE" in
  host)
    build "$(go env GOARCH)" ""
    ;;
  universal) # macOS only: one binary for Apple silicon and Intel
    build arm64 -arm64
    build amd64 -amd64
    lipo -create -output "$OUT/laserdotd" "$OUT/laserdotd-arm64" "$OUT/laserdotd-amd64"
    rm "$OUT/laserdotd-arm64" "$OUT/laserdotd-amd64"
    ;;
  *)
    echo "usage: $0 [host|universal]" >&2
    exit 2
    ;;
esac
echo "go: built $OUT/laserdotd ($MODE)"
