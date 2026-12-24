#!/usr/bin/env bash
# Builds the Live Activity and Open in Retrine extensions without an Xcode project, and the App Intents metadata
# the host app needs for the widget's taps.
#
#   scripts/build-extension.sh <host Info.plist|--template> <out dir>
#
# Writes <out dir>/{SpotifyGlassLiveActivity,OpenInRetrine,OpenInRetrineSafari}.appex and <out dir>/app/Metadata.appintents,
# whose actions pipeline.sh merges into Spotify's own. Needs Xcode (xcode-select or DEVELOPER_DIR): the metadata
# processor ships only with it.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
HOST_PLIST="${1:?usage: $0 <host Info.plist|--template> <out dir>}"
OUT="${2:?usage: $0 <host Info.plist|--template> <out dir>}"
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
mkdir -p "$APPEX" "$OUT/app" "$WORK"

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
  xcrun --sdk iphoneos swiftc -typecheck -wmo -parse-as-library -target "$triple" -module-name "$module" \
    -emit-const-values-path "$dir/$module.swiftconstvalues" -Xfrontend -const-gather-protocols-file -Xfrontend "$WORK/protocols.json" "$@"
  "$PROCESSOR" --output "$bundle" --toolchain-dir "$TOOLCHAIN" --module-name "$module" --sdk-root "$SDK" \
    --xcode-version "$XCODE_BUILD" --platform-family iOS --deployment-target "$deploy" --target-triple "$triple" \
    --source-file-list "$dir/sources.txt" --swift-const-vals-list "$dir/constvals.txt" --force >/dev/null
}

echo "==> building $NAME.appex"
xcrun --sdk iphoneos swiftc -O -wmo -parse-as-library -target arm64-apple-ios17.0 -module-name "$NAME" \
  -Xlinker -e -Xlinker _NSExtensionMain -o "$APPEX/$NAME" "$SHARED" "${WIDGET[@]}"
metadata "$NAME" 17.0 "$APPEX" "$SHARED" "${WIDGET[@]}"

extension_plist() {
  if [[ "$HOST_PLIST" == --template ]]; then
    cp "$1/Info.plist" "$2/Info.plist"
    return
  fi
  python3 -B "$ROOT/scripts/extension-plist.py" "$HOST_PLIST" "$1/Info.plist" "$2/Info.plist"
}
sign_extension() {
  [[ "$HOST_PLIST" == --template ]] && return 0
  # Finder metadata and resource forks are not allowed in signed bundles.
  # Clean only the generated extension, not the sources or input IPA (Apple QA1940).
  /usr/bin/find "$1" -type f \( -name '.DS_Store' -o -name '._*' \) -delete
  /usr/bin/xattr -cr "$1"
  if ! /usr/bin/codesign -f -s - "$1"; then
    echo "==> Remaining extended attributes in $1:" >&2
    /usr/bin/xattr -r "$1" >&2 || true
    return 1
  fi
}
extension_plist "$ROOT/extension/LiveActivity" "$APPEX"

# The taps', the shortcuts' and the controls' intents run inside Spotify, so Spotify's metadata has to
# name them too, under the module the tweak compiles them in (Theos names it after the tweak instance).
metadata spotifyglass 16.0 "$OUT/app" "$SHARED" "$SHORTCUTS"

sign_extension "$APPEX"

ACTION_OUTPUT="$OUT/OpenInRetrine.appex"
rm -rf "$ACTION_OUTPUT" "$OUT/OpenInVitrine.appex"
# Build and sign the resource-heavy extensions outside the project folder,
# which may be backed by iCloud Drive or another file provider.
ACTION_WORK="$(mktemp -d "${TMPDIR:-/tmp}/retrine-extensions.XXXXXX")"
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
  /bin/cp -RX "$locale" "$ACTION/"
done
sign_extension "$ACTION"
mv "$ACTION" "$ACTION_OUTPUT"
SAFARI_NAME=OpenInRetrineSafari
SAFARI_SRC="$ROOT/extension/$SAFARI_NAME"
SAFARI="$ACTION_WORK/$SAFARI_NAME.appex"
echo "==> building $SAFARI_NAME.appex"
/bin/cp -RX "$SAFARI_SRC/Resources" "$SAFARI"
mkdir "$SAFARI/icons"
/bin/cp -X "$ROOT/icons/Retrine.png" "$ACTION_WORK/Retrine.png"
sips -z 128 128 "$ACTION_WORK/Retrine.png" --out "$SAFARI/icons/retrine.png" >/dev/null
xcrun --sdk iphoneos clang -target arm64-apple-ios16.1 -fobjc-arc -fapplication-extension -Os \
  -framework Foundation -Xlinker -e -Xlinker _NSExtensionMain -o "$SAFARI/$SAFARI_NAME" "$SAFARI_SRC/RetrineSafariHandler.m"
extension_plist "$SAFARI_SRC" "$SAFARI"
sign_extension "$SAFARI"
rm -rf "$OUT/$SAFARI_NAME.appex"
mv "$SAFARI" "$OUT/"
rm -rf "$WORK"
echo "    $APPEX"
echo "    $ACTION_OUTPUT"
echo "    $OUT/$SAFARI_NAME.appex"
