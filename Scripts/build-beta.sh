#!/bin/bash
# Builds a shareable beta zip: release Universal binary (arm64 + x86_64),
# locally signed like the main script, plus the friends' install README.
# NOT notarized: recipients must clear quarantine (see README-BETA.txt).
set -euo pipefail

project_root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$project_root"
sign_identity="${EDGEPILOT_SIGN_IDENTITY:-EdgePilot Local}"
destination="${1:-$HOME/Desktop/EdgePilot-beta.zip}"

slice_dir="$(mktemp -d -t edgepilot-slices)"
trap 'rm -rf "$slice_dir"' EXIT

echo "Building release (arm64)..."
swift build -c release --arch arm64
arm_bin="$(swift build -c release --arch arm64 --show-bin-path)/EdgePilot"
cp "$arm_bin" "$slice_dir/arm64"

echo "Building release (x86_64)..."
swift build -c release --arch x86_64
intel_bin="$(swift build -c release --arch x86_64 --show-bin-path)/EdgePilot"
cp "$intel_bin" "$slice_dir/x86_64"

staging="$project_root/build/beta-staging"
rm -rf "$staging"
app="$staging/EdgePilot.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
lipo -create "$slice_dir/arm64" "$slice_dir/x86_64" -output "$app/Contents/MacOS/EdgePilot"
chmod +x "$app/Contents/MacOS/EdgePilot"
cp Resources/Info.plist "$app/Contents/Info.plist"
cp Resources/EdgePilotMark.icns "$app/Contents/Resources/EdgePilotMark.icns"
printf 'APPL????' > "$app/Contents/PkgInfo"
codesign --force --deep --sign "$sign_identity" "$app"
codesign --verify --deep --strict "$app"
cp README-BETA.txt "$staging/README-BETA.txt"

rm -f "$destination"
ditto -c -k --keepParent "$staging" "$destination"
echo "Universal binary:"
lipo -info "$app/Contents/MacOS/EdgePilot"
echo "Beta zip: $destination"
