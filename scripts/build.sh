#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

./scripts/swiftpm build -c release --product Qyi
binary_dir="$(./scripts/swiftpm build -c release --show-bin-path)"
bundle=".build/轻译.app"
mkdir -p "$bundle/Contents/MacOS" "$bundle/Contents/Resources"
install -m 755 "$binary_dir/Qyi" "$bundle/Contents/MacOS/Qyi"
strip -S -x "$bundle/Contents/MacOS/Qyi"
install -m 644 Resources/Info.plist "$bundle/Contents/Info.plist"
icon="$bundle/Contents/Resources/Qyi.icns"
if [[ ! -f "$icon" || scripts/make-icon.swift -nt "$icon" ]]; then
    swift scripts/make-icon.swift .build/Qyi.iconset
    iconutil -c icns .build/Qyi.iconset -o "$icon"
fi
codesign --force --sign - "$bundle"
codesign --verify --strict "$bundle"
echo "$PWD/$bundle"
