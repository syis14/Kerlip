#!/bin/bash
# Build the same self-contained Universal app on either Apple silicon or Intel.
set -euo pipefail
cd "$(dirname "$0")"
destination="${1:-$PWD/build}"
mkdir -p "$destination"
destination="$(cd "$destination" && pwd)"
target="$destination/Kerlip.app"
if [[ -L "$target" ]] || { [[ -e "$target" ]] &&
  [[ "$(plutil -extract CFBundleIdentifier raw "$target/Contents/Info.plist" 2>/dev/null || true)" != "my.kerlip.gazecontrol" ]]; }; then
    echo "Choose a different folder. An unrelated item already exists." >&2
    exit 1
fi

# Sign outside sync-managed folders before Finder or iCloud attaches metadata.
scratch="$(mktemp -d -t KerlipBuild)"
trap 'rm -r "$scratch"' EXIT
bundle="$scratch/Kerlip.app"
contents="$bundle/Contents"
mkdir -p "$contents/MacOS" "$contents/Resources"
plutil -lint Info.plist
cp -X Info.plist "$contents/Info.plist"
cp -X Resources/* "$contents/Resources/"
xcrun coremlcompiler compile Model/Mesh.mlpackage "$contents/Resources" \
    --platform macOS --deployment-target 14.0 >/dev/null
for arch in arm64 x86_64; do
    xcrun swiftc -swift-version 5 -target "$arch-apple-macosx14.0" \
        -parse-as-library -O -whole-module-optimization -module-name Kerlip \
        Sources/*.swift -o "$scratch/Kerlip-$arch"
done
xcrun lipo -create "$scratch/Kerlip-arm64" "$scratch/Kerlip-x86_64" -output "$contents/MacOS/Kerlip"
xcrun lipo "$contents/MacOS/Kerlip" -verify_arch arm64
xcrun lipo "$contents/MacOS/Kerlip" -verify_arch x86_64
codesign --force --sign - --timestamp=none "$bundle"
codesign --verify --deep --strict --all-architectures "$bundle"
if [[ -e "$target" ]]; then mv "$target" "$scratch/previous.app"; fi
if ! mv "$bundle" "$destination/"; then
    if [[ -d "$scratch/previous.app" ]] && ! mv "$scratch/previous.app" "$target"; then
        trap - EXIT
        printf 'Previous build kept at %s/previous.app\n' "$scratch" >&2
    fi
    exit 1
fi
printf 'Built %s (arm64 + x86_64, macOS 14+)\n' "$target"
