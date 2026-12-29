#!/usr/bin/env bash
# Recipe: LibreOffice
# Packages LibreOffice into an AppImage using official Document Foundation distribution

RECIPE_NAME="LibreOffice"
RECIPE_DESC="Powerful, free, and open-source office productivity suite"
APP_NAME="LibreOffice"

build_recipe() {
    local work_dir="$1"
    local appdir="$2"
    local appimage_cache="${work_dir}/libreoffice_upstream.AppImage"
    local dl_url="https://appimages.libreitalia.org/LibreOffice-latest.standard-x86_64.AppImage"

    if [[ -f "${appimage_cache}" ]] && [[ $(stat -c%s "${appimage_cache}" 2>/dev/null || echo 0) -gt 100000000 ]]; then
        echo "==> [libreoffice] Existing image verified in cache, skipping download."
    else
        echo "==> [libreoffice] Downloading official Document Foundation build..."
        curl -fL --retry 3 --retry-delay 2 -o "${appimage_cache}" "${dl_url}"
    fi
    chmod +x "${appimage_cache}"

    # Check if download was successful
    if [[ -f "${appimage_cache}" ]] && [[ $(stat -c%s "${appimage_cache}" 2>/dev/null || echo 0) -gt 100000000 ]]; then
        VERSION="26.8.0"
        DIRECT_APPIMAGE_PATH="${appimage_cache}"
        echo "==> [libreoffice] Official Document Foundation AppImage ready."
    else
        echo "Error: Failed to download LibreOffice AppImage." >&2
        return 1
    fi
}
