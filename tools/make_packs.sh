#!/usr/bin/env bash
# Only for Google Play (STORE_BUILD=1). Run it from the app folder, after make_android.sh and get_voice.sh.
# English stays in the app, and so does the voice that 28 languages share. Everything else becomes a pack that Google Play brings when it is needed.
# One loop makes all packs. A new voice named voice-xx.onnx becomes a pack by itself.
set -euo pipefail
[ "${STORE_BUILD:-}" = 1 ] || { echo "Only for a store version. Every other copy keeps all voices inside."; exit 1; }
voice=assets/voice
packs=()
pack() { # name, files
  local name=$1 into="android/$1/src/main/assets"; shift
  mkdir -p "$into"
  mv "$@" "$into/"
  cat > "android/$name/build.gradle.kts" <<END
plugins { id("com.android.asset-pack") }
assetPack {
    packName.set("$name")
    dynamicDelivery { deliveryType.set("on-demand") }
}
END
  echo "include(\":$name\")" >> android/settings.gradle.kts
  packs+=("$name")
}
[ -f $voice/world-ear.onnx ] && pack ear_world $voice/world-*
[ -f $voice/bengali-ear-encoder.onnx ] && pack ear_bengali $voice/bengali-ear-*
for tokens in $voice/voice-??-tokens.txt; do
  [ -f "$tokens" ] || continue
  language=$(basename "$tokens" -tokens.txt); language=${language#voice-}
  pack "voice_$language" $voice/voice-"$language"[.-]*
done
[ ${#packs[@]} -gt 0 ] || { echo "No voices to pack. Run get_voice.sh first."; exit 1; }
# The app reads here which packs there are.
printf '%s\n' "${packs[@]}" > $voice/packs.txt
{
  echo
  echo "android { assetPacks += listOf($(printf '":%s", ' "${packs[@]}" | sed 's/, $//')) }"
} >> android/app/build.gradle.kts
for p in "${packs[@]}"; do du -sm "android/$p/src/main/assets" | awk -v p="$p" '{print p": "$1" MB"}'; done
echo "in the app: $(du -sm $voice | cut -f1) MB"
