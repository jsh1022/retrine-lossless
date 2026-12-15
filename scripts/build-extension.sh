#!/usr/bin/env bash
# Builds the Live Activity and Open in Retrine extensions without an Xcode project, and the App Intents metadata
# the host app needs for the widget's taps.
#
#   scripts/build-extension.sh <host Info.plist> <out dir>
#
# Writes <out dir>/{SpotifyGlassLiveActivity,OpenInRetrine,OpenInRetrineSafari}.appex and <out dir>/app/Metadata.appintents,
# whose actions pipeline.sh merges into Spotify's own. Needs Xcode (xcode-select or DEVELOPER_DIR): the metadata
# processor ships only with it.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
HOST_PLIST="${1:?usage: $0 <host Info.plist> <out dir>}"
OUT="${2:?usage: $0 <host Info.plist> <out dir>}"
MODULE_CACHE="${SWIFT_MODULE_CACHE_PATH:-$OUT/.swift-module-cache}"
NAME=SpotifyGlassLiveActivity
APPEX="$OUT/$NAME.appex"
SHARED="$ROOT/tweak/Sources/Shared/LiveActivity/LiveActivityShared.swift"
WIDGET=("$ROOT/extension/LiveActivity/LiveActivityWidget.swift" "$ROOT/extension/LiveActivity/Controls.swift")
# Spotify's App Shortcuts, which only the app's metadata may carry.
SHORTCUTS="$ROOT/tweak/Sources/Shared/LiveActivity/AppShortcuts.swift"

SDK="$(xcrun --sdk iphoneos --show-sdk-path)"
TOOLCHAIN="$(dirname "$(dirname "$(dirname "$(xcrun --find swiftc)")")")"
XCODE_BUILD="$(xcodebuild -version | sed -n 's/^Build version //p')"
PROCESSOR="$(xcrun --find appintentsmetadataprocessor)"

WORK="$OUT/.build"
rm -rf "$APPEX" "$OUT/app" "$WORK"
mkdir -p "$APPEX" "$OUT/app" "$WORK" "$MODULE_CACHE/clang"

# The protocols Xcode has swiftc record constant values for (SWIFT_EMIT_CONST_VALUE_PROTOCOLS in
# Xcode's App Intents build rules); the metadata processor reads the intents out of those values.
printf '%s\n' '["AppIntent","EntityQuery","AppEntity","TransientEntity","AppEnum","AppShortcutProviding","AppShortcutsProvider","AnyResolverProviding","AppIntentsPackage","DynamicOptionsProvider","_IntentValueRepresentable","_AssistantIntentsProvider","_GenerativeFunctionExtractable","IntentValueQuery","Resolver"]' > "$WORK/protocols.json"

# metadata <module> <deployment target> <bundle dir> <sources...>
metadata() {
  local module="$1" deploy="$2" bundle="$3"; shift 3
  local triple="arm64-apple-ios$deploy" dir="$WORK/$module"
  mkdir -p "$dir"
  printf '%s\n' "$@" > "$dir/sources.txt"
  echo "$dir/$module.swiftconstvalues" > "$dir/constvals.txt"
  xcrun --sdk iphoneos swiftc -typecheck -wmo -parse-as-library -module-cache-path "$MODULE_CACHE" -Xcc "-fmodules-cache-path=$MODULE_CACHE/clang" -target "$triple" -module-name "$module" \
    -emit-const-values-path "$dir/$module.swiftconstvalues" -Xfrontend -const-gather-protocols-file -Xfrontend "$WORK/protocols.json" "$@"
  "$PROCESSOR" --output "$bundle" --toolchain-dir "$TOOLCHAIN" --module-name "$module" --sdk-root "$SDK" \
    --xcode-version "$XCODE_BUILD" --platform-family iOS --deployment-target "$deploy" --target-triple "$triple" \
    --source-file-list "$dir/sources.txt" --swift-const-vals-list "$dir/constvals.txt" --force >/dev/null
}

echo "==> building $NAME.appex"
xcrun --sdk iphoneos swiftc -O -wmo -parse-as-library -module-cache-path "$MODULE_CACHE" -Xcc "-fmodules-cache-path=$MODULE_CACHE/clang" -target arm64-apple-ios17.0 -module-name "$NAME" \
  -Xlinker -e -Xlinker _NSExtensionMain -o "$APPEX/$NAME" "$SHARED" "${WIDGET[@]}"
metadata "$NAME" 17.0 "$APPEX" "$SHARED" "${WIDGET[@]}"

extension_plist() {
  sed -e "s/HOST_BUNDLE_ID/$(plutil -extract CFBundleIdentifier raw -o - "$HOST_PLIST")/" \
    -e "s/HOST_SHORT_VERSION/$(plutil -extract CFBundleShortVersionString raw -o - "$HOST_PLIST")/" \
    -e "s/HOST_VERSION/$(plutil -extract CFBundleVersion raw -o - "$HOST_PLIST")/" \
    "$1/Info.plist" > "$2/Info.plist"
  plutil -convert binary1 "$2/Info.plist"
}
extension_plist "$ROOT/extension/LiveActivity" "$APPEX"

# The taps', the shortcuts' and the controls' intents run inside Spotify, so Spotify's metadata has to
# name them too, under the module the tweak compiles them in (Theos names it after the tweak instance).
metadata spotifyglass 16.0 "$OUT/app" "$SHARED" "$SHORTCUTS"

 xattr -cr "$APPEX"
codesign -f -s - "$APPEX" >/dev/null 2>&1

ACTION_OUTPUT="$OUT/OpenInRetrine.appex"
rm -rf "$ACTION_OUTPUT" "$OUT/OpenInVitrine.appex"
ACTION_WORK="$(mktemp -d "$OUT/.open-in-retrine.XXXXXX")"
trap 'rm -rf "$ACTION_WORK"' EXIT
ACTION="$ACTION_WORK/OpenInRetrine.appex"
mkdir -p "$ACTION"
echo "==> building OpenInRetrine.appex"
xcrun --sdk iphoneos clang -target arm64-apple-ios16.1 -fobjc-arc -fapplication-extension -Os \
  -I"$ROOT/tweak/Sources/Shared/Navigation" -framework UIKit -framework UniformTypeIdentifiers \
  -Xlinker -e -Xlinker _NSExtensionMain -o "$ACTION/OpenInRetrine" \
  "$ROOT/extension/OpenInRetrine/OpenInRetrine.m" "$ROOT/tweak/Sources/Shared/Navigation/LinkURL.m"
extension_plist "$ROOT/extension/OpenInRetrine" "$ACTION"
for locale in "$ROOT"/extension/OpenInRetrine/*.lproj; do
  cp -R "$locale" "$ACTION/"
done
xattr -cr "$ACTION"
codesign -f -s - "$ACTION"
mv "$ACTION" "$ACTION_OUTPUT"
SAFARI_NAME=OpenInRetrineSafari
SAFARI_SRC="$ROOT/extension/$SAFARI_NAME"
SAFARI="$ACTION_WORK/$SAFARI_NAME.appex"
echo "==> building $SAFARI_NAME.appex"
cp -R "$SAFARI_SRC/Resources" "$SAFARI"
mkdir "$SAFARI/icons"
sips -z 128 128 "$ROOT/icons/Retrine.png" --out "$SAFARI/icons/retrine.png" >/dev/null
xcrun --sdk iphoneos clang -target arm64-apple-ios16.1 -fobjc-arc -fapplication-extension -Os \
  -framework Foundation -Xlinker -e -Xlinker _NSExtensionMain -o "$SAFARI/$SAFARI_NAME" "$SAFARI_SRC/RetrineSafariHandler.m"
extension_plist "$SAFARI_SRC" "$SAFARI"
xattr -cr "$SAFARI"
codesign -f -s - "$SAFARI"
rm -rf "$OUT/$SAFARI_NAME.appex"
mv "$SAFARI" "$OUT/"
rm -rf "$WORK"
echo "    $APPEX"
echo "    $ACTION_OUTPUT"
echo "    $OUT/$SAFARI_NAME.appex"
