#!/bin/bash
set -euo pipefail

project_root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$project_root"

# Single source of truth for the icon resource name; must match
# CFBundleIconFile in Resources/Info.plist.
icon_name="EdgePilotMark"
# A stable local identity keeps macOS TCC grants across rebuilds. Ad-hoc
# signing changes the cdhash every build and drops Accessibility permission.
sign_identity="${EDGEPILOT_SIGN_IDENTITY:-EdgePilot Local}"

swift build --disable-sandbox

app="$project_root/build/EdgePilot.app"
# Rebuild the bundle from scratch so removed resources (for example an old
# AppIcon.icns) cannot linger in the shipped app.
rm -rf "$app"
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
python3 Scripts/make-icns.py "$iconset" "Resources/${icon_name}.icns"
cp "Resources/${icon_name}.icns" "$app/Contents/Resources/${icon_name}.icns"
printf 'APPL????' > "$app/Contents/PkgInfo"
codesign --force --deep --sign "$sign_identity" "$app"
echo "Built $app"

# Install over the running copy, but never leave a stale process behind: an
# app replaced while open keeps executing the old image, which previously made
# fresh builds look broken.
install_dir="/Applications"
destination="$install_dir/EdgePilot.app"
if pgrep -x EdgePilot >/dev/null 2>&1; then
    echo "Quitting running EdgePilot"
    pkill -x EdgePilot 2>/dev/null || true
    for _ in 1 2 3 4 5; do
        pgrep -x EdgePilot >/dev/null 2>&1 || break
        sleep 0.4
    done
fi
mkdir -p "$install_dir"
rm -rf "$destination"
cp -R "$app" "$destination"
codesign --verify --deep --strict "$destination"
echo "Installed $destination"

# Keep the assembled bundle temporary; otherwise Spotlight lists both this
# build product and the installed app as separate EdgePilot applications.
rm -rf "$app"
echo "Removed temporary bundle $app"
