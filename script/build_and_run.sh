#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."
mode="${1:-run}"
if [[ $# -gt 0 ]]; then shift; fi
name="PresentationMeld"
version=$(cat VERSION)
description=$(cat DESCRIPTION)
if [[ "$(/bin/date -j -f "%Y.%m.%d" "$version" "+%Y.%m.%d" 2>/dev/null)" != "$version" ]]; then
  echo "VERSION must be a date in YYYY.MM.DD format." >&2
  exit 2
fi
target="dist/$name.app"
bundle_id="org.presentationmeld.app"

case "$mode" in
  run|--build|--distribution-build|--debug|--logs|--telemetry|--verify) ;;
  *) echo "Usage: $0 [run|--build|--distribution-build|--debug|--logs|--telemetry|--verify] [--file path --asset-root folder]" >&2; exit 2 ;;
esac

if [[ "$mode" != "--distribution-build" ]]; then swift build; fi
mkdir -p dist
staging=$(mktemp -d "dist/.bundle.XXXXXX")
trap 'rm -rf "$staging"' EXIT
bundle="$staging/$name.app"
contents="$bundle/Contents"
binary="$contents/MacOS/$name"
mkdir -p "$contents/MacOS" "$contents/Resources"
if [[ "$mode" == "--distribution-build" ]]; then
  slices=()
  for arch in arm64 x86_64; do
    triple="$arch-apple-macosx14.0"
    options=(--configuration release --triple "$triple" --scratch-path ".build/distribution-$arch")
    swift build "${options[@]}"
    slices+=("$(swift build "${options[@]}" --show-bin-path)/$name")
  done
  lipo -create "${slices[@]}" -output "$binary"
else
  cp "$(swift build --show-bin-path)/$name" "$binary"
fi
cp LICENSE docs/ASSETS.md "$contents/Resources/"
cp examples/slide-deck.html "$contents/Resources/Getting Started.html"
cp Resources/AppIcon.icns "$contents/Resources/"
mkdir -p "$contents/Resources/About"
cp Resources/About/*.png "$contents/Resources/About/"
cat > "$contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleExecutable</key><string>$name</string>
  <key>CFBundleIdentifier</key><string>$bundle_id</string>
  <key>CFBundleName</key><string>$name</string>
  <key>CFBundleDisplayName</key><string>$name</string>
  <key>PresentationMeldDescription</key><string>$description</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$version</string>
  <key>CFBundleVersion</key><string>$version</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>NSPrincipalClass</key><string>NSApplication</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>CFBundleDocumentTypes</key>
  <array><dict>
    <key>CFBundleTypeName</key><string>HTML presentation</string>
    <key>CFBundleTypeRole</key><string>Viewer</string>
    <key>LSHandlerRank</key><string>Alternate</string>
    <key>LSItemContentTypes</key><array><string>public.html</string></array>
  </dict></array>
</dict>
</plist>
PLIST
codesign --force --sign - "$bundle"
if [[ "$mode" != "--build" && "$mode" != "--distribution-build" ]]; then pkill -x "$name" >/dev/null 2>&1 || true; fi
if [[ -d "$target" ]]; then mv "$target" "$staging/previous.app"; fi
if ! mv "$bundle" "$target"; then
  if [[ -d "$staging/previous.app" ]]; then mv "$staging/previous.app" "$target"; fi
  exit 1
fi
bundle="$target"
binary="$bundle/Contents/MacOS/$name"
if [[ "$mode" == "--build" || "$mode" == "--distribution-build" ]]; then exit 0; fi

case "$mode" in
  run) open -n "$bundle" --args "$@" ;;
  --debug) lldb -- "$binary" "$@" ;;
  --logs|--telemetry)
    open -n "$bundle" --args "$@"
    /usr/bin/log stream --info --style compact --predicate 'process == "PresentationMeld"'
    ;;
  --verify)
    rm -f dist/verification.txt
    open -n "$bundle" --args --verify-deck "$@"
    for attempt in {1..25}; do
      if [[ -s dist/verification.txt ]]; then
        cat dist/verification.txt
        /usr/bin/grep -q '"viewport":\[1920,1080\]' dist/verification.txt
        /usr/bin/grep -q '^Maximize and restore: true$' dist/verification.txt
        /usr/bin/grep -q '^Borderless drag geometry and viewport: true$' dist/verification.txt
        /usr/bin/grep -q '^Custom resolution: true$' dist/verification.txt
        exit 0
      fi
      sleep 1
    done
    echo "The presenter did not produce a verification report." >&2
    exit 1
    ;;
esac
