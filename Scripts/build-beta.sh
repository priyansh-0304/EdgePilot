#!/bin/bash
# Builds a shareable beta zip: release Apple silicon (arm64) binary, locally
# signed like the main script, plus the friends' install README.
#
# Notarized release build:
#   EDGEPILOT_SIGN_IDENTITY="Developer ID Application: Name (TEAMID)" \
#   EDGEPILOT_NOTARY_PROFILE="edgepilot-notary" \
#   bash Scripts/build-beta.sh [destination.zip]
# A Developer ID identity enables hardened runtime + Apple Events entitlement;
# setting EDGEPILOT_NOTARY_PROFILE submits to Apple, waits, and staples the
# ticket. Without a Developer ID it is locally signed and recipients must
# clear quarantine (see README-BETA.txt).
set -euo pipefail

project_root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$project_root"
sign_identity="${EDGEPILOT_SIGN_IDENTITY:-EdgePilot Local}"
notary_profile="${EDGEPILOT_NOTARY_PROFILE:-}"
destination="${1:-$HOME/Desktop/EdgePilot-beta.zip}"
entitlements="$project_root/Resources/EdgePilot.entitlements"

developer_id=0
case "$sign_identity" in
    "Developer ID Application:"*) developer_id=1 ;;
esac
if [ -n "$notary_profile" ] && [ "$developer_id" -eq 0 ]; then
    echo "EDGEPILOT_NOTARY_PROFILE requires a Developer ID Application signing identity." >&2
    echo "Set EDGEPILOT_SIGN_IDENTITY to a Developer ID Application certificate." >&2
    exit 1
fi

echo "Building release (arm64)..."
swift build -c release --arch arm64
arm_bin="$(swift build -c release --arch arm64 --show-bin-path)/EdgePilot"

staging="$project_root/build/EdgePilot"
rm -rf "$staging"
app="$staging/EdgePilot.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$arm_bin" "$app/Contents/MacOS/EdgePilot"
chmod +x "$app/Contents/MacOS/EdgePilot"
cp Resources/Info.plist "$app/Contents/Info.plist"
cp Resources/EdgePilotMark.icns "$app/Contents/Resources/EdgePilotMark.icns"
printf 'APPL????' > "$app/Contents/PkgInfo"
if [ "$developer_id" -eq 1 ]; then
    echo "Signing with Developer ID + hardened runtime: $sign_identity"
    codesign --force --options runtime --timestamp --entitlements "$entitlements" --sign "$sign_identity" "$app"
else
    codesign --force --deep --sign "$sign_identity" "$app"
fi
codesign --verify --deep --strict "$app"
cp README-BETA.txt "$staging/README-BETA.txt"

if [ -n "$notary_profile" ]; then
    echo "Submitting to Apple notary service (profile: $notary_profile)..."
    submit_dir="$(mktemp -d -t edgepilot-notarize)"
    trap 'rm -rf "$submit_dir"' EXIT
    submit_zip="$submit_dir/EdgePilot.zip"
    ditto -c -k --keepParent "$app" "$submit_zip"
    xcrun notarytool submit "$submit_zip" --keychain-profile "$notary_profile" --wait
    xcrun stapler staple "$app"
    xcrun stapler validate "$app"
    spctl -a -vv "$app"
fi

rm -f "$destination"
ditto -c -k --keepParent "$staging" "$destination"
echo "Architecture:"
lipo -info "$app/Contents/MacOS/EdgePilot"
echo "Beta zip: $destination"
