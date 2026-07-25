#!/bin/bash
# Fetch and build the sherpa-onnx static libraries that SpeechFlow links against.
# Produces $OUT/build/lib/*.a and $OUT/build/_deps/onnxruntime-src/lib/libonnxruntime.a
#
# Usage: SHERPA_VERSION=v1.13.4 scripts/build-sherpa.sh <output-dir>
set -euo pipefail

VERSION="${SHERPA_VERSION:-v1.13.4}"
OUT="${1:?usage: build-sherpa.sh <output-dir>}"
OUT="$(mkdir -p "$OUT" && cd "$OUT" && pwd)"

if [ -f "$OUT/build/lib/libsherpa-onnx-core.a" ]; then
  echo "sherpa-onnx already built at $OUT — skipping."
  exit 0
fi

echo "==> Fetching sherpa-onnx $VERSION"
curl -fsSL "https://github.com/k2-fsa/sherpa-onnx/archive/refs/tags/${VERSION}.tar.gz" \
  | tar xz -C "$OUT" --strip-components=1

echo "==> Configuring (static, C API, no portaudio/python/tests)"
cmake -S "$OUT" -B "$OUT/build" \
  -DCMAKE_BUILD_TYPE=Release \
  -DBUILD_SHARED_LIBS=OFF \
  -DSHERPA_ONNX_ENABLE_BINARY=OFF \
  -DSHERPA_ONNX_ENABLE_C_API=ON \
  -DSHERPA_ONNX_ENABLE_PYTHON=OFF \
  -DSHERPA_ONNX_ENABLE_TESTS=OFF \
  -DSHERPA_ONNX_ENABLE_CHECK=OFF \
  -DSHERPA_ONNX_ENABLE_PORTAUDIO=OFF \
  -DSHERPA_ONNX_ENABLE_WEBSOCKET=OFF \
  -DSHERPA_ONNX_ENABLE_JNI=OFF

echo "==> Building"
cmake --build "$OUT/build" --config Release -j"$(sysctl -n hw.ncpu)"

echo "==> Done. Libraries:"
ls "$OUT/build/lib"/*.a
ls "$OUT/build/_deps/onnxruntime-src/lib/libonnxruntime.a"
