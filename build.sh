#!/bin/bash
# Build SpeechFlow.app — a native macOS menu-bar dictation app linking directly
# against the sherpa-onnx C API (static libs already built under ../sherpa-onnx/build).
set -e

ROOT="$(cd "$(dirname "$0")" && pwd)"
# SHERPA_ROOT points at a built sherpa-onnx checkout (containing build/lib and
# build/_deps/onnxruntime-src/lib). Defaults to a sibling ../sherpa-onnx for
# local dev; CI sets it explicitly.
SHERPA="${SHERPA_ROOT:-$ROOT/../sherpa-onnx}"
LIB="$SHERPA/build/lib"
ORT="$SHERPA/build/_deps/onnxruntime-src/lib"
APP="$ROOT/SpeechFlow.app"
# Optional signing identity override (CI uses ad-hoc "-").
SIGN_IDENTITY="${SPEECHFLOW_SIGN_IDENTITY:-}"

if [ ! -f "$LIB/libsherpa-onnx-core.a" ]; then
  echo "error: sherpa-onnx static libs not found at $LIB"
  echo "Build sherpa-onnx first (its build/ directory)."
  exit 1
fi

echo "==> Assembling app bundle"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp "$ROOT/Info.plist" "$APP/Contents/Info.plist"

echo "==> Compiling Swift sources"
swiftc \
  -O \
  -lc++ \
  -I "$SHERPA" \
  -import-objc-header "$SHERPA/swift-api-examples/SherpaOnnx-Bridging-Header.h" \
  "$SHERPA/swift-api-examples/SherpaOnnx.swift" \
  "$ROOT"/Sources/App/*.swift \
  "$ROOT"/Sources/Audio/*.swift \
  "$ROOT"/Sources/STT/*.swift \
  "$ROOT"/Sources/Typing/*.swift \
  "$ROOT"/Sources/Overlay/*.swift \
  "$ROOT"/Sources/Hotkey/*.swift \
  "$LIB/libsherpa-onnx-c-api.a" \
  "$LIB/libsherpa-onnx-core.a" \
  "$LIB/libkaldi-native-fbank-core.a" \
  "$LIB/libkissfft-float.a" \
  "$LIB/libsherpa-onnx-fstfar.a" \
  "$LIB/libsherpa-onnx-fst.a" \
  "$LIB/libsherpa-onnx-kaldifst-core.a" \
  "$LIB/libkaldi-decoder-core.a" \
  "$LIB/libucd.a" \
  "$LIB/libpiper_phonemize.a" \
  "$LIB/libespeak-ng.a" \
  "$LIB/libssentencepiece_core.a" \
  "$ORT/libonnxruntime.a" \
  -o "$APP/Contents/MacOS/SpeechFlow"

echo "==> Code signing"
# Priority: explicit SPEECHFLOW_SIGN_IDENTITY, then a local stable self-signed
# "SpeechFlow Dev" identity (so TCC grants survive local rebuilds), else ad-hoc.
if [ -n "$SIGN_IDENTITY" ]; then
  echo "    using identity: $SIGN_IDENTITY"
  codesign --force --deep --sign "$SIGN_IDENTITY" "$APP"
elif security find-identity -v -p codesigning 2>/dev/null | grep -q "SpeechFlow Dev" \
   || security find-certificate -c "SpeechFlow Dev" >/dev/null 2>&1; then
  echo "    using stable identity: SpeechFlow Dev"
  codesign --force --deep --sign "SpeechFlow Dev" "$APP"
else
  echo "    using ad-hoc signature"
  codesign --force --deep --sign - "$APP" >/dev/null 2>&1 || codesign --force --sign - "$APP"
fi

echo "==> Done: $APP"
