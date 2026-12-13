#!/bin/bash
# Package only committed files and keep the local app and its signing identity intact.
set -euo pipefail
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
cd "$(dirname "$0")/.."
commit=$(git rev-parse --verify "${1:-HEAD}^{commit}")
work=$(mktemp -d "${TMPDIR:-/tmp}/clipdeck-release.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
mkdir "$work/source"
git archive "$commit" | tar -x -C "$work/source"
(
    cd "$work/source"
    SIGN_IDENTITY=- CONFIGURATION=release ./Scripts/build.sh
)

app="$work/source/dist/Clipdeck.app"
binary="$app/Contents/MacOS/Clipdeck"
version=$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")
arch=$(lipo -archs "$binary")
name="Clipdeck-$version-macOS-$arch.zip"

# Strip local debug paths before signing the final bundle for ad hoc distribution.
codesign --remove-signature "$app"
xcrun strip -S -x "$binary"
# The demo references a fictional document in /Users/Shared. Check the actual build paths.
if LC_ALL=C grep -aqF -e "$HOME/" -e "$work/" "$binary"; then
    echo "The executable contains a local build path. Check the build before publishing." >&2
    exit 1
fi
cmp "$work/source/LICENSE" "$app/Contents/Resources/LICENSE"
codesign --force --sign - --options runtime "$app"
codesign --verify --strict "$app"

ditto -c -k --norsrc --noextattr --noacl --keepParent "$app" "$work/$name"
ditto -x -k "$work/$name" "$work/check"
codesign --verify --strict --verbose=2 "$work/check/Clipdeck.app"
diff -qr "$app" "$work/check/Clipdeck.app"
mkdir -p dist
mv "$work/$name" "dist/$name"
(
    cd dist
    shasum -a 256 "$name" > "$name.sha256"
    shasum -a 256 -c "$name.sha256"
)
echo "Packaged $commit in dist/$name"
