#!/usr/bin/env bash
# Builds the ffmpeg and ffprobe that Laserdot bundles for Tier 2 (spec §3.1.1,
# §13.3) into app/build/ffmpeg: LGPL only (no --enable-gpl, nothing
# non-free), and without any network code — --disable-network and only the
# file and pipe protocols, so the bundled tools cannot reach the network even
# before laserdotd's sandbox (which they inherit) applies.
# Skips the build when app/build/ffmpeg already holds this exact build (CI caches it).
set -euo pipefail
SELF="$(cd "$(dirname "$0")" && pwd)/$(basename "$0")"
cd "$(dirname "$0")/.."
VERSION="${FFMPEG_VERSION:-7.1}"
OUT=build/ffmpeg
# The chips: those laserdotd was built for (universal: both), else this Mac's.
ARCHS="${FFMPEG_ARCHS:-$(lipo -archs build/go/laserdotd 2>/dev/null || uname -m)}"
# Rebuilt whenever anything that shapes the binaries changes — the version,
# the chips, or this script (its configure flags, the network switches) —
# not only the version.
STAMP="$VERSION $ARCHS $(shasum -a 256 "$SELF" | cut -c1-16)"
if [ -x "$OUT/ffprobe" ] && [ -x "$OUT/ffmpeg" ] && [ "$(cat "$OUT/STAMP" 2>/dev/null)" = "$STAMP" ]; then
  echo "ffmpeg $VERSION already built ($ARCHS)"
  exit 0
fi
SRC=build/ffmpeg-src
rm -rf "$SRC" "$OUT"
git clone --quiet --depth 1 --branch "n$VERSION" https://github.com/FFmpeg/FFmpeg.git "$SRC"
mkdir -p "$OUT"
for arch in $ARCHS; do
  echo "== ffmpeg $VERSION for $arch"
  (cd "$SRC" && make distclean >/dev/null 2>&1 || true)
  extra=()
  # Intel's hand-written assembly needs nasm; without it, plain C (slower,
  # and only for the few frames and details Laserdot+ asks for).
  if [ "$arch" = x86_64 ] && ! command -v nasm >/dev/null; then extra+=(--disable-x86asm); fi
  (
    cd "$SRC"
    ./configure \
      --prefix="$PWD/install-$arch" \
      --arch="$arch" --target-os=darwin --enable-cross-compile \
      --cc="clang -arch $arch" --cxx="clang++ -arch $arch" \
      --disable-network --disable-protocols --enable-protocol=file,pipe \
      --disable-autodetect --enable-zlib --enable-videotoolbox --enable-audiotoolbox \
      --disable-doc --disable-debug --disable-ffplay \
      --disable-devices --disable-indevs --disable-outdevs \
      --disable-encoders --enable-encoder=rawvideo,pcm_s16le,png,mjpeg \
      --enable-static --disable-shared ${extra[@]+"${extra[@]}"} \
      --extra-cflags="-mmacosx-version-min=14.0" --extra-ldflags="-mmacosx-version-min=14.0" >/dev/null
    make -j"$(sysctl -n hw.ncpu)" >/dev/null
    make install >/dev/null
  )
done
for t in ffmpeg ffprobe; do
  lipo -create $(for arch in $ARCHS; do echo "$SRC/install-$arch/bin/$t"; done) -output "$OUT/$t"
done
cp "$SRC/COPYING.LGPLv2.1" "$OUT/LICENSE.txt"
printf 'FFmpeg %s (LGPL 2.1), built for Laserdot+ without network support.\nSource: https://github.com/FFmpeg/FFmpeg/tree/n%s\nConfigure flags: see app/scripts/build-ffmpeg.sh in https://github.com/jamalxcode/laserdotplus\n' "$VERSION" "$VERSION" > "$OUT/README.txt"
echo "$VERSION" > "$OUT/VERSION"
echo "$STAMP" > "$OUT/STAMP"
rm -rf "$SRC"
lipo -archs "$OUT/ffprobe"
"$OUT/ffprobe" -hide_banner -protocols
