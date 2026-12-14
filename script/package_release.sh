#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

mode="${1:---local}"
case "$mode" in
  --local) ;;
  --signed|--release)
    : "${PRESENTATIONMELD_SIGNING_IDENTITY:?Set the Developer ID Application identity}"
    ;;
  --staple) ;;
  *) echo "Usage: $0 [--local|--signed|--release|--staple]" >&2; exit 2 ;;
esac
if [[ "$mode" == "--release" || "$mode" == "--staple" ]]; then
    : "${PRESENTATIONMELD_REPO:?Set the GitHub owner/repository for the release}"
    [[ "$PRESENTATIONMELD_REPO" =~ ^[A-Za-z0-9._-]+/[A-Za-z0-9._-]+$ ]] || exit 2
fi
if [[ "$mode" == "--release" ]]; then
  : "${PRESENTATIONMELD_NOTARY_PROFILE:?Set a notarytool keychain profile}"
fi

version=$(cat VERSION)
description=$(cat DESCRIPTION)
app="$PWD/dist/PresentationMeld.app"
filename="PresentationMeld-$version-mac.zip"
signed_dir="$PWD/dist/signed/$version"
release_dir="$PWD/dist/release/$version"
tap_dir="$PWD/dist/homebrew-presentationmeld"

case "$mode" in
  --local) ./script/build_and_run.sh --build ;;
  --signed|--release)
    ./script/build_and_run.sh --distribution-build
    codesign --force --options runtime --timestamp --sign "$PRESENTATIONMELD_SIGNING_IDENTITY" "$app"
    ;;
  --staple)
    working=$(mktemp -d)
    trap 'rm -rf "$working"' EXIT
    (cd "$signed_dir" && shasum -a 256 -c "$filename.sha256")
    ditto -x -k "$signed_dir/$filename" "$working"
    app="$working/PresentationMeld.app"
    ;;
esac

if [[ "$mode" == "--local" ]]; then
  release_dir="$PWD/dist/local-release/$version"
  tap_dir="$PWD/dist/homebrew-presentationmeld-local"
fi

make_zip() {
  local output_dir="$1" scratch
  mkdir -p "$output_dir"
  scratch=$(mktemp -d "$output_dir/.archive.XXXXXX")
  if ! ditto -c -k --sequesterRsrc --keepParent "$app" "$scratch/$filename"; then
    rmdir "$scratch" 2>/dev/null || true
    return 1
  fi
  mv "$scratch/$filename" "$output_dir/$filename"
  rmdir "$scratch"
}

codesign --verify --deep --strict "$app"
if [[ "$mode" == "--signed" || "$mode" == "--release" ]]; then
  make_zip "$signed_dir"
  (cd "$signed_dir" && shasum -a 256 "$filename" > "$filename.sha256")
  printf 'Developer ID archive %s\n' "$signed_dir/$filename"
  if [[ "$mode" == "--signed" ]]; then exit 0; fi
  xcrun notarytool submit "$signed_dir/$filename" --keychain-profile "$PRESENTATIONMELD_NOTARY_PROFILE" \
    --wait --timeout 20m --output-format json > "$signed_dir/notarization.json"
  status=$(/usr/bin/plutil -extract status raw -o - "$signed_dir/notarization.json")
  if [[ "$status" != "Accepted" ]]; then
    printf 'Apple returned notarization status %s. See %s.\n' "$status" "$signed_dir/notarization.json" >&2
    exit 1
  fi
fi
if [[ "$mode" == "--release" || "$mode" == "--staple" ]]; then
  xcrun stapler staple "$app"
  xcrun stapler validate "$app"
  codesign --verify --deep --strict "$app"
  /usr/sbin/spctl --assess --type execute --verbose=2 "$app"
fi

mkdir -p "$tap_dir/Casks"
make_zip "$release_dir"
archive="$release_dir/$filename"
sha=$(shasum -a 256 "$archive" | awk '{print $1}')
printf '%s  %s\n' "$sha" "$filename" > "$archive.sha256"
case "$(lipo -archs "$app/Contents/MacOS/PresentationMeld")" in
  arm64) arch='depends_on arch: :arm64' ;;
  x86_64) arch='depends_on arch: :x86_64' ;;
  *arm64*x86_64*|*x86_64*arm64*) arch='' ;;
  *) echo "Unsupported build architecture." >&2; exit 1 ;;
esac
if [[ "$mode" != "--local" ]]; then
  homepage="https://github.com/$PRESENTATIONMELD_REPO"
  url="$homepage/releases/download/v$version/$filename"
else
  homepage="https://bradgroux.com/"
  url=$(python3 -c 'from pathlib import Path; import sys; print(Path(sys.argv[1]).as_uri())' "$archive")
fi
sed -e "s|@DESCRIPTION@|$description|g" -e "s|@VERSION@|$version|g" -e "s|@SHA256@|$sha|g" -e "s|@URL@|$url|g" \
    -e "s|@HOMEPAGE@|$homepage|g" -e "s|  @ARCH@|${arch:+  $arch}|g" \
    packaging/presentationmeld.rb.in > "$tap_dir/Casks/presentationmeld.rb"

if [[ "$mode" == "--local" ]]; then
  git -C "$tap_dir" init -q
  git -C "$tap_dir" add Casks/presentationmeld.rb
  if ! git -C "$tap_dir" diff --cached --quiet; then
    git -C "$tap_dir" -c user.name="PresentationMeld packaging" -c user.email="packaging@localhost" \
      commit -qm "Package PresentationMeld $version"
  fi
fi
printf 'Archive %s\nCask %s\n' "$archive" "$tap_dir/Casks/presentationmeld.rb"
