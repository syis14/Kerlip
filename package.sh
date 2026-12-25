#!/bin/bash
# ./package.sh [destination] [path-to-built-Kerlip.app]
# Builds from source unless a previously verified universal bundle is supplied.
# For a ZIP instead of a DMG run KERLIP_FORMAT=zip ./package.sh
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
destination="${1:-$here/build}"
mkdir -p "$destination"
destination="$(cd "$destination" && pwd)"
scratch="$(mktemp -d -t KerlipPackage)"
volume="$scratch/volume"
image="$scratch/Kerlip-Universal.dmg"
archive="$scratch/Kerlip-Universal.zip"
guide="$here/Resources/Pasang.txt"
mounted=0

detach_kerlip_image() {
    if [[ "$mounted" -eq 1 ]]; then
        hdiutil detach -quiet "$volume" || { sleep 2; hdiutil detach -quiet "$volume"; } || return 1
        mounted=0
    fi
}
finish_kerlip_package() {
    if ! detach_kerlip_image; then
        echo "Could not detach $volume. Keeping temporary files." >&2
        return 1
    fi
    if [[ -d "$volume" ]] && ! rmdir "$volume"; then
        echo "Keeping nonempty scratch mount point $volume." >&2
        return 1
    fi
    rm -r "$scratch"
}
trap finish_kerlip_package EXIT
trap 'exit 1' INT TERM HUP

if [[ ! -s "$guide" ]]; then echo "Missing Resources/Pasang.txt." >&2; exit 1; fi
if [[ -n "${2:-}" ]]; then
    # Finder/iCloud can attach metadata to a synced .app after signing.
    # Stage a clean copy, without touching the supplied bundle.
    bundle="$scratch/Kerlip.app"
    ditto --norsrc "$2" "$bundle"
else
    bash "$here/build.sh" "$scratch"
    bundle="$scratch/Kerlip.app"
fi

verify_kerlip_app() {
    local app="$1" executable="$1/Contents/MacOS/Kerlip"
    [[ -x "$executable" && -f "$app/Contents/Resources/Mesh.mlmodelc/coremldata.bin" ]] || return 1
    [[ "$(plutil -extract CFBundleIdentifier raw "$app/Contents/Info.plist")" == "my.kerlip.gazecontrol" ]] || return 1
    [[ "$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")" == "$(plutil -extract CFBundleShortVersionString raw "$here/Info.plist")" ]] || return 1
    xcrun lipo "$executable" -verify_arch arm64 || return 1
    xcrun lipo "$executable" -verify_arch x86_64 || return 1
    codesign --verify --deep --strict --all-architectures "$app"
}

make_kerlip_dmg() {
    local rw="$scratch/writable.dmg"
    xcrun swiftc -swift-version 5 "$here/Tools/InstallerLayout.swift" -o "$scratch/layout" || return 1
    hdiutil create -size 32m -fs HFS+ -volname Kerlip -nospotlight -quiet "$rw" || return 1
    mkdir -p "$volume" || return 1
    hdiutil attach -quiet -nobrowse -noautoopen -mountpoint "$volume" "$rw" || return 1
    mounted=1
    ditto --norsrc "$bundle" "$volume/Kerlip.app" || return 1
    ln -s /Applications "$volume/Applications" || return 1
    cp -X "$guide" "$volume/Pasang.txt" || return 1
    cp -X "$bundle/Contents/Resources/Kerlip.icns" "$volume/.VolumeIcon.icns" || return 1
    xcrun SetFile -a C "$volume" || return 1
    "$scratch/layout" "$volume" || return 1
    detach_kerlip_image || return 1
    hdiutil convert "$rw" -format UDZO -o "$image" -quiet || return 1
    hdiutil verify "$image" -quiet || return 1

    # Check the actual compressed read-only volume before shipping it.
    mkdir -p "$volume" || return 1
    hdiutil attach -quiet -readonly -nobrowse -noautoopen -mountpoint "$volume" "$image" || return 1
    mounted=1
    [[ "$(readlink "$volume/Applications")" == /Applications ]] || return 1
    [[ -s "$volume/.DS_Store" && -s "$volume/.Kerlip.tiff" ]] || return 1
    [[ "$(xcrun GetFileInfo -a "$volume")" == *C* ]] || return 1
    cmp "$guide" "$volume/Pasang.txt" || return 1
    cmp "$bundle/Contents/MacOS/Kerlip" "$volume/Kerlip.app/Contents/MacOS/Kerlip" || return 1
    verify_kerlip_app "$volume/Kerlip.app" || return 1
    detach_kerlip_image
}

make_kerlip_zip() {
    mkdir "$scratch/fallback"
    ditto --norsrc "$bundle" "$scratch/fallback/Kerlip.app"
    cp -X "$guide" "$scratch/fallback/Pasang.txt"
    ditto -c -k --norsrc "$scratch/fallback" "$archive"
    unzip -tq "$archive"
    ditto -x -k "$archive" "$scratch/check"
    verify_kerlip_app "$scratch/check/Kerlip.app"
    cmp "$guide" "$scratch/check/Pasang.txt"
    mv "$archive" "$destination/"
    printf 'Created %s/Kerlip-Universal.zip\n' "$destination"
}

if ! verify_kerlip_app "$bundle"; then
    echo "Bundle failed verification. Rebuild using ./build.sh." >&2
    exit 1
fi
case "${KERLIP_FORMAT:-dmg}" in
    dmg)
        if make_kerlip_dmg; then
            mv "$image" "$destination/"
            printf 'Created %s/Kerlip-Universal.dmg\n' "$destination"
        else
            echo "DMG creation or validation failed. Providing the ZIP fallback." >&2
            detach_kerlip_image
            make_kerlip_zip
        fi ;;
    zip) make_kerlip_zip ;;
    *) echo "KERLIP_FORMAT must be dmg or zip." >&2; exit 1 ;;
esac
