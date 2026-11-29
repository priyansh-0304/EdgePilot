#!/bin/bash
set -euo pipefail

project_root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$project_root"

swift build --disable-sandbox
app="$project_root/build/EdgePilot.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp .build/debug/EdgePilot "$app/Contents/MacOS/EdgePilot"
cp Resources/Info.plist "$app/Contents/Info.plist"
iconset="$project_root/build/EdgePilot.iconset"
rm -rf "$iconset"
mkdir -p "$iconset"
swift Scripts/make-icon.swift "$project_root/build/EdgePilot-icon.png"
for size in 16 32 128 256 512; do
    sips -z "$size" "$size" "$project_root/build/EdgePilot-icon.png" --out "$iconset/icon_${size}x${size}.png" >/dev/null
    double_size=$((size * 2))
    sips -z "$double_size" "$double_size" "$project_root/build/EdgePilot-icon.png" --out "$iconset/icon_${size}x${size}@2x.png" >/dev/null
done
python3 Scripts/make-icns.py "$iconset" Resources/EdgePilotMark.icns
cp Resources/EdgePilotMark.icns "$app/Contents/Resources/EdgePilotMark.icns"
printf 'APPL????' > "$app/Contents/PkgInfo"
codesign --force --deep --sign - "$app"
echo "Built $app"
