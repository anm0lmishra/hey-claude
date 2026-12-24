#!/bin/bash
# From a fresh copy to a working app.
#   scripts/setup.sh             fetch the engine and models, then build
#   scripts/setup.sh --install   also put it in ~/Applications and open it
set -euo pipefail
cd "$(dirname "$0")/.."
fail() { echo "✗ $1" >&2; exit 1; }

[ "$(uname -m)" = arm64 ] || fail "This needs a Mac with Apple silicon."
[ "$(sw_vers -productVersion | cut -d. -f1)" -ge 26 ] || fail "This needs macOS 26 or later."
SDK=$(xcrun --sdk macosx --show-sdk-version 2>/dev/null) || fail "Install Apple's developer tools first: xcode-select --install"
[ "${SDK%%.*}" -ge 26 ] || fail "Your developer tools are too old (SDK $SDK). Update Xcode or the Command Line Tools to 26 or later."

FROM=https://github.com/k2-fsa/sherpa-onnx/releases/download
matches() { [ "$(shasum -a 256 "$1" 2>/dev/null | cut -d' ' -f1)" = "$2" ]; }
get() {   # name, path, sha256. Anything that doesn't match its checksum is refused.
  matches ".cache/$1" "$3" && { echo "✓ $1"; return; }
  echo "↓ $1"
  curl -fL --retry 3 --progress-bar -o ".cache/$1.part" "$FROM/$2"
  matches ".cache/$1.part" "$3" || fail "$1 doesn't match its expected checksum."
  mv ".cache/$1.part" ".cache/$1"
}
mkdir -p .cache/engine .cache/kws Vendor/lib Resources/models
get engine.tar.bz2 v2.0.4/sherpa-onnx-v2.0.4-osx-arm64-shared-no-tts-lib.tar.bz2 2862e2cbd00c5a94e1a939b48f56b9d15f3a7361535e63deb92937d1928539b5
get kws.tar.bz2 kws-models/sherpa-onnx-kws-zipformer-gigaspeech-3.3M-2024-01-01.tar.bz2 f170013b4716e41b62b9bfd809687c207cef798ef9bc6534d524e17af9b6561a
get speaker.onnx speaker-recongition-models/3dspeaker_speech_campplus_sv_en_voxceleb_16k.onnx 98daf9bcf1c8abf3db374fec4c27a5eda7c58705bb3f180d057b085a72a88bb5

tar -xjf .cache/engine.tar.bz2 -C .cache/engine --strip-components 1
tar -xjf .cache/kws.tar.bz2 -C .cache/kws --strip-components 1
cp .cache/engine/lib/{libonnxruntime,libsherpa-onnx-c-api}.dylib Vendor/lib/
V=epoch-12-avg-2-chunk-16-left-64
cp .cache/kws/encoder-$V.int8.onnx Resources/models/kws-encoder.onnx
cp .cache/kws/decoder-$V.onnx Resources/models/kws-decoder.onnx
cp .cache/kws/joiner-$V.int8.onnx Resources/models/kws-joiner.onnx
cp .cache/kws/tokens.txt .cache/speaker.onnx Resources/models/

scripts/build.sh
[ "${1:-}" = --install ] || { echo "Next: scripts/setup.sh --install"; exit 0; }

APP="$HOME/Applications/Hey Claude.app"
pkill -f "^$APP/Contents/MacOS/HeyClaude" && sleep 1 || true
mkdir -p "$HOME/Applications"
rm -rf "$APP"
ditto "build/Hey Claude.app" "$APP"
open "$APP"
echo "Installed. Finish the steps in the Hey Claude window."
