#!/usr/bin/env bash
# Fetches CollabRater's own ear and voice into app/assets/voice. A build runs it first. With a folder's name it puts them there instead.
# The fingerprints make sure that nobody has swapped the files.
set -euo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
to=${1:-$here/app/assets/voice}
from=https://github.com/k2-fsa/sherpa-onnx/releases/download
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir -p "$to"
fetch() { # name, folder, fingerprint
  curl -fsSL --retry 4 "$from/$2/$1.tar.bz2" -o "$work/$1.tar.bz2"
  if command -v sha256sum > /dev/null; then sum=$(sha256sum "$work/$1.tar.bz2"); else sum=$(shasum -a 256 "$work/$1.tar.bz2"); fi
  [ "${sum%% *}" = "$3" ] || { echo "$1 is not the file it should be"; exit 1; }
  tar xjf "$work/$1.tar.bz2" -C "$work"
}
ear=sherpa-onnx-moonshine-base-en-quantized-2026-02-27
voice=sherpa-onnx-supertonic-3-tts-int8-2026-05-11
# The app listens itself on Android and Linux. EARS=0 leaves the ears out of the Windows and Apple copies, which makes them about 580 MB smaller.
[ "${EARS:-1}" = 1 ] || WORLD_EAR=0
if [ "${EARS:-1}" = 1 ]; then fetch $ear asr-models 43232c1d13013d37317163baec3135bd771a186a4356f28c889bab453bb0e891; fi
fetch $voice tts-models 82fa96f91c4ef8abaae3a14a3f4153facf88bed821d1f7331cec2700f432c427
if [ "${EARS:-1}" = 1 ]; then
  cp "$work/$ear/encoder_model.ort" "$to/ear-encoder.ort"
  cp "$work/$ear/decoder_model_merged.ort" "$to/ear-decoder.ort"
  cp "$work/$ear/tokens.txt" "$to/ear-tokens.txt"
fi
cp "$work/$voice/duration_predictor.int8.onnx" "$to/voice-duration.onnx"
cp "$work/$voice/text_encoder.int8.onnx" "$to/voice-text.onnx"
cp "$work/$voice/vector_estimator.int8.onnx" "$to/voice-estimator.onnx"
cp "$work/$voice/vocoder.int8.onnx" "$to/voice-vocoder.onnx"
cp "$work/$voice/tts.json" "$to/voice-tts.json"
cp "$work/$voice/unicode_indexer.bin" "$to/voice-letters.bin"
cp "$work/$voice/voice.bin" "$to/voice-styles.bin"
# Voices for the languages the first one does not speak. EXTRA_VOICES=0 leaves them out, which makes the app about 400 MB smaller.
if [ "${EXTRA_VOICES:-1}" = 1 ]; then
  bn=vits-coqui-bn-custom_female
  ga=vits-coqui-ga-cv
  mt=vits-coqui-mt-cv
  zh=vits-melo-tts-zh_en
  fetch $bn tts-models a03292d7da03650e892bb1989b40dc2c62574c0d6c34c8bef185fbb3151417a1
  fetch $ga tts-models 947a130bb347d8ffd775514642f8c8948d96411ab6e7aa1a4a41c3147c2b6253
  fetch $mt tts-models c7090a9200828bbb6644ecfda75f3182b819ad667a7f6c8082b2bd72de115b1f
  fetch $zh tts-models 826530766943389dad1512371db97997f51676922039268178105d79b5db8217
  for l in bn ga mt zh; do
    cp "$work/${!l}/model.onnx" "$to/voice-$l.onnx"
    cp "$work/${!l}/tokens.txt" "$to/voice-$l-tokens.txt"
  done
  cp "$work/$zh/lexicon.txt" "$to/voice-zh-words.txt"
  cp "$work/$zh/number.fst" "$to/voice-zh-numbers.fst"
  cp "$work/$zh/date.fst" "$to/voice-zh-dates.fst"
fi
# The ears for the 32 other languages: a second one for 31 of them, and one for Bengali. WORLD_EAR=0 leaves them out, which makes the app about 455 MB smaller.
if [ "${WORLD_EAR:-1}" = 1 ]; then
  world=sherpa-onnx-omnilingual-asr-1600-languages-300M-ctc-int8-2025-11-12
  bengali=sherpa-onnx-streaming-zipformer-bn-vosk-2026-02-09
  fetch $world asr-models cdcd0559c7c73efed54209a926e321afc914d046c5fdbf3665f00dc78180e5ed
  fetch $bengali asr-models 1bc89d81ee33ba7ddef8454736aeeb55e3cc1593274272485c6da342202b4b18
  cp "$work/$world/model.int8.onnx" "$to/world-ear.onnx"
  cp "$work/$world/tokens.txt" "$to/world-tokens.txt"
  for p in letters-normal.bin letters-hindi.bin traditional.txt; do cp "$here/tools/world/$p" "$to/world-$p"; done
  for p in encoder decoder joiner; do cp "$work/$bengali/$p.onnx" "$to/bengali-ear-$p.onnx"; done
  cp "$work/$bengali/tokens.txt" "$to/bengali-ear-tokens.txt"
fi
du -sh "$to"
