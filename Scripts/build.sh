#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

if [[ -z "${DEVELOPER_DIR:-}" && -d /Applications/Xcode.app/Contents/Developer ]]; then
    export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
fi
configuration="${CONFIGURATION:-release}"
swift build -c "$configuration"
binary="$(swift build -c "$configuration" --show-bin-path)/Clipdeck"

app="$PWD/dist/Clipdeck.app"
icons="$PWD/.build/Clipdeck.iconset"
mkdir -p "$icons" "$app/Contents/MacOS" "$app/Contents/Resources"
swift Scripts/Icon.swift "$icons"
iconutil -c icns "$icons" -o "$app/Contents/Resources/Clipdeck.icns"
cp Resources/Info.plist "$app/Contents/Info.plist"
cp LICENSE "$app/Contents/Resources/LICENSE"
install -m 755 "$binary" "$app/Contents/MacOS/Clipdeck"
# A new ad hoc code hash on every rebuild can invalidate macOS privacy grants.
# Use a stable local development identity when there is exactly one choice.
identity="${SIGN_IDENTITY:-}"
if [[ -z "$identity" ]]; then
    identity="$(security find-identity -v -p codesigning | awk '/"Apple Development: / { id=$2; count++ } END { if (count == 1) print id }')"
fi
if [[ -z "$identity" ]]; then
    echo "No unique Apple Development identity. Using ad hoc signing. Set SIGN_IDENTITY for stable permissions." >&2
    identity="-"
fi
codesign --force --sign "$identity" --options runtime "$app"
codesign --verify --strict "$app"
printf 'Built %s\n' "$app"
