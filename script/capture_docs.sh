#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."
./script/build_and_run.sh --build
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
bundle="$scratch/PresentationMeld.app"
frames="$scratch/screenshots"
mkdir "$frames"
ditto dist/PresentationMeld.app "$bundle"
/usr/libexec/PlistBuddy -c 'Set :CFBundleIdentifier org.presentationmeld.documentation' "$bundle/Contents/Info.plist"
codesign --force --sign - "$bundle"
open -g -n "$bundle" --args --capture-docs "$frames"
for attempt in {1..30}; do
  if [[ -e "$frames/.done" ]]; then
    mkdir -p docs/screenshots
    cp "$frames"/*.png docs/screenshots/
    exit 0
  fi
  sleep 1
done
echo "PresentationMeld did not generate the documentation screenshots." >&2
exit 1
