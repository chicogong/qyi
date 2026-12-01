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
install -m 644 LICENSE "$bundle/Contents/Resources/LICENSE.txt"
icon="$bundle/Contents/Resources/Qyi.icns"
master="Resources/AppIcon.png"
if [[ ! -f "$icon" || "$master" -nt "$icon" || "$0" -nt "$icon" ]]; then
    iconset=".build/Qyi.iconset"
    mkdir -p "$iconset"
    for size in 16 32 128 256 512; do
        sips -z "$size" "$size" "$master" --out "$iconset/icon_${size}x${size}.png" >/dev/null
        pixels=$((2 * size))
        sips -z "$pixels" "$pixels" "$master" --out "$iconset/icon_${size}x${size}@2x.png" >/dev/null
    done
    iconutil -c icns "$iconset" -o "$icon"
fi
codesign --force --sign - "$bundle"
codesign --verify --strict "$bundle"
echo "$PWD/$bundle"
