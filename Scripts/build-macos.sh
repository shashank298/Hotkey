#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
[[ "$(uname -s)" == Darwin ]] || { echo "A Mac with Xcode is required." >&2; exit 1; }

mode="${1:---release}"
if [[ $# -gt 1 || ( "$mode" != --dev && "$mode" != --profile && "$mode" != --release ) ]]; then
  echo "Usage: bash Scripts/build-macos.sh [--dev|--profile|--release]" >&2
  exit 2
fi

version="${HOTKEY_VERSION:-0.1.0}"
build_dir="$(pwd)/.build"
out="$(pwd)/dist"
export MACOSX_DEPLOYMENT_TARGET=13.0

# Generate the native multi-resolution icon once from the optimized brand artwork.
icon_tmp="$(mktemp -d)"
trap 'rm -rf "$icon_tmp"' EXIT
iconset="$icon_tmp/Hotkey.iconset"
mkdir -p "$iconset"
for size in 16 32 128 256 512; do
  sips -z "$size" "$size" Artwork/Hotkey.png --out "$iconset/icon_${size}x${size}.png" >/dev/null
  double=$((size * 2))
  sips -z "$double" "$double" Artwork/Hotkey.png --out "$iconset/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$iconset" -o "$icon_tmp/Hotkey.icns"

package_app() {
  local binary="$1" app="$2"
  mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
  cp "$icon_tmp/Hotkey.icns" "$app/Contents/Resources/Hotkey.icns"
  cp "$binary" "$app/Contents/MacOS/Hotkey"
  chmod +x "$app/Contents/MacOS/Hotkey"
  cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>com.shashank.hotkey</string>
<key>CFBundleName</key><string>Hotkey</string>
<key>CFBundleExecutable</key><string>Hotkey</string>
<key>CFBundleIconFile</key><string>Hotkey.icns</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>$version</string>
<key>CFBundleVersion</key><string>${HOTKEY_BUILD_NUMBER:-1}</string>
<key>LSMinimumSystemVersion</key><string>13.0</string>
<key>LSUIElement</key><true/>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
  plutil -lint "$app/Contents/Info.plist"
  if [[ "$mode" == --release && -n "${HOTKEY_SIGN_IDENTITY:-}" ]]; then
    codesign --force --options runtime --timestamp --sign "$HOTKEY_SIGN_IDENTITY" "$app"
  else
    codesign --force --sign - "$app"
  fi
  codesign --verify --strict "$app"
}

if [[ "$mode" == --dev || "$mode" == --profile ]]; then
  # Both local builds use the same bundle path and user's configuration.
  configuration=debug
  if [[ "$mode" == --profile ]]; then configuration=release; fi
  app="$build_dir/dev/Hotkey.app"
  if pgrep -x Hotkey >/dev/null 2>&1; then
    echo "Quit Hotkey from the menu bar before rebuilding." >&2
    exit 1
  fi
  swift build -c "$configuration" --product Hotkey
  bin="$(swift build -c "$configuration" --show-bin-path)/Hotkey"
  package_app "$bin" "$app"
  echo "Native $configuration build ready. Run: open .build/dev/Hotkey.app"
  exit 0
fi

mkdir -p "$out"
for arch in arm64 x86_64; do
  scratch="$build_dir/$arch"
  swift build -c release --arch "$arch" --scratch-path "$scratch"
  bin="$(swift build -c release --arch "$arch" --scratch-path "$scratch" --show-bin-path)/Hotkey"
  cp "$bin" "$out/Hotkey-$arch"
  lipo "$out/Hotkey-$arch" -verify_arch "$arch"
done
lipo -create "$out/Hotkey-arm64" "$out/Hotkey-x86_64" -output "$out/Hotkey-universal"
lipo "$out/Hotkey-universal" -verify_arch arm64 x86_64
for arch in arm64 x86_64 universal; do
  stage="$(mktemp -d)"
  app="$stage/Hotkey.app"
  package_app "$out/Hotkey-$arch" "$app"
  ln -s /Applications "$stage/Applications"
  dmg="$out/Hotkey-$version-$arch.dmg"
  hdiutil create -ov -volname Hotkey -srcfolder "$stage" -format UDZO "$dmg"
  if [[ -n "${HOTKEY_SIGN_IDENTITY:-}" ]]; then
    codesign --force --timestamp --sign "$HOTKEY_SIGN_IDENTITY" "$dmg"
    if [[ -n "${HOTKEY_NOTARY_PROFILE:-}" ]]; then
      xcrun notarytool submit "$dmg" --keychain-profile "$HOTKEY_NOTARY_PROFILE" --wait
      xcrun stapler staple "$dmg"
      xcrun stapler validate "$dmg"
    else
      echo "Signed but not notarized: $dmg" >&2
    fi
  fi
  rm -rf "$stage"
done
rm "$out/Hotkey-arm64" "$out/Hotkey-x86_64" "$out/Hotkey-universal"
