#!/bin/bash
# Runs the app's real logic on Mac voices, start to finish. No microphone, no sound, and Claude is never opened.
# Needs the Mac voices Rishi, Tara, Aman, Daniel, Samantha and Kathy (System Settings > Accessibility > Read & Speak).
set -euo pipefail
cd "$(dirname "$0")/.."
W=.cache/test-voices; mkdir -p $W .cache/test
speak() { [ -s "$W/$3.wav" ] || say -v "$1" -r "$2" -o "$W/$3.wav" --file-format=WAVE --data-format=LEI16@16000 "$4"; }
for r in 130 150 165 175 190 205 220; do speak Rishi $r wake_Rishi_$r "Hey Claude"; done
for v in Kathy Daniel Samantha Tara Aman; do speak $v 175 wake_${v}_175 "Hey Claude"; done
for r in 155 195; do speak Rishi $r teach_last_${r}_Rishi "last session"; speak Rishi $r teach_new_${r}_Rishi "new session"; done
speak Rishi 175 neg_2_Rishi "The cloud service is down again today"
speak Rishi 175 ans_last_0_Rishi "last session"
speak Rishi 175 ans_new_4_Rishi "new session"
speak Rishi 175 ans_cancel_8_Rishi "never mind"
for v in heart bella emma michael; do afconvert -f WAVE -d LEI16@16000 -c 1 Resources/voice/$v-ask.m4a $W/own_${v}_ask.wav; done
swift build -c release --product HeyClaude --scratch-path .build/rehearsal -Xswiftc -DREHEARSAL
rm -f .cache/test/voiceprint.json   # the test's own voiceprint, never yours
DYLD_LIBRARY_PATH="$PWD/Vendor/lib" .build/rehearsal/release/HeyClaude $W .cache/test
