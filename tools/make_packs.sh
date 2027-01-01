#!/usr/bin/env bash
# Makes a store's copy small. The English ear stays in the app, and so does the voice that 28 languages share. Everything else becomes a pack,
# and a device only fetches the packs of the languages it uses. One loop makes all packs, for every store. A new voice named voice-xx.onnx becomes a pack by itself.
# Run it from the app folder, after get_voice.sh and, for Android, make_android.sh.
#   Google Play:       STORE_BUILD=1               Google Play brings the packs.
#   All other stores:  PACKS_FROM=https://...      The app fetches them itself from that address. The pieces to put there are in voice-packs, or in PACKS_TO.
set -euo pipefail
voice=assets/voice
version=2 # The same number as the folder in voice.dart. An older app must still find its own packs, so old numbers stay online.
if [ -n "${PACKS_FROM:-}" ]; then
  case $PACKS_FROM in https://*) ;; *) echo "PACKS_FROM must start with https://"; exit 1 ;; esac
  online=${PACKS_TO:-../voice-packs}/$version
  rm -rf "$online"
  echo "from ${PACKS_FROM%/}/$version" > $voice/packs.txt
elif [ "${STORE_BUILD:-}" = 1 ]; then
  online=
  : > $voice/packs.txt
else
  echo "Set STORE_BUILD=1 for Google Play, or PACKS_FROM for any other store. Every other copy keeps all voices inside."; exit 1
fi
packs=()
print() { if command -v sha256sum > /dev/null; then sha256sum "$1"; else shasum -a 256 "$1"; fi | cut -d ' ' -f 1; }
pack() { # name, files
  local name=$1 into f p; shift
  if [ -n "$online" ]; then
    into="$online/$name"
    mkdir -p "$into"
    for f in "$@"; do
      # Pieces of 24 MB: small enough for every free place to keep them, and a broken connection only costs one.
      split -b 24000000 -a 3 "$f" "$into/$(basename "$f")."
      for p in "$into/$(basename "$f")".???; do
        echo "$name/$(basename "$p") $(wc -c < "$p" | tr -d ' ') $(print "$p")" >> $voice/packs.txt
      done
      rm "$f"
    done
  else
    into="android/$name/src/main/assets"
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
    echo "$name $(du -sm "$into" | cut -f 1)" >> $voice/packs.txt # With its size, so the app can ask before it comes.
  fi
  packs+=("$name $into")
}
[ -f $voice/world-ear.onnx ] && pack ear_world $voice/world-*
[ -f $voice/bengali-ear-encoder.onnx ] && pack ear_bengali $voice/bengali-ear-*
for tokens in $voice/voice-??-tokens.txt; do
  [ -f "$tokens" ] || continue
  language=$(basename "$tokens" -tokens.txt); language=${language#voice-}
  pack "voice_$language" $voice/voice-"$language"[.-]*
done
[ ${#packs[@]} -gt 0 ] || { echo "No voices to pack. Run get_voice.sh first."; exit 1; }
if [ -z "$online" ]; then
  {
    echo
    echo "android { assetPacks += listOf($(printf '":%s", ' "${packs[@]%% *}" | sed 's/, $//')) }"
  } >> android/app/build.gradle.kts
fi
for p in "${packs[@]}"; do echo "${p%% *}: $(du -sm "${p#* }" | cut -f 1) MB"; done
echo "in the app: $(du -sm $voice | cut -f 1) MB"
