#!/bin/bash
# Records the spoken lines again, for example after changing the words below. Downloads about 380 MB once.
set -euo pipefail
cd "$(dirname "$0")/.."
ASK="Hi! Continue your last session, or start a new one?"
AGAIN="Last session, or a new one?"
SPEED=1.15

FROM=https://github.com/k2-fsa/sherpa-onnx/releases/download; T=.cache/tts; K=.cache/kokoro
fetch() { [ -d "$1" ] || { mkdir -p "$1.part"; curl -fL --retry 3 --progress-bar "$FROM/$2" | tar -xjf - -C "$1.part" --strip-components 1; mv "$1.part" "$1"; }; }
fetch $T v2.0.4/sherpa-onnx-v2.0.4-osx-arm64-shared.tar.bz2
fetch $K tts-models/kokoro-multi-lang-v1_0.tar.bz2
mkdir -p .cache/lines
line() {   # voice, Kokoro voice number, accent, line name, text
  $T/bin/sherpa-onnx-offline-tts --kokoro-model=$K/model.onnx --kokoro-voices=$K/voices.bin --kokoro-tokens=$K/tokens.txt \
    --kokoro-data-dir=$K/espeak-ng-data --kokoro-lexicon=$K/lexicon-$3-en.txt --kokoro-lang=en --sid=$2 --speed=$SPEED \
    --output-filename=.cache/lines/$1-$4.wav "$5" >/dev/null 2>&1
  python3 scripts/polish.py .cache/lines/$1-$4.wav .cache/lines/$1-$4-done.wav
  afconvert -f m4af -d alac .cache/lines/$1-$4-done.wav Resources/voice/$1-$4.m4a
  echo "✓ $1-$4"
}
for v in "heart 3 us" "bella 2 us" "emma 21 gb" "michael 16 us"; do
  set -- $v
  line $1 $2 $3 ask "$ASK"; line $1 $2 $3 again "$AGAIN"
done
