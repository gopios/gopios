#!/usr/bin/env bash
# Recipe: Twitch (Streamlink Twitch GUI)
# Builds an AppImage directly from official Streamlink releases

RECIPE_NAME="Twitch"
RECIPE_DESC="Desktop application and stream browser for Twitch.tv"
APP_NAME="Twitch"

build_recipe() {
    local work_dir="$1"
    local appdir="$2"
    local appimage_path="${work_dir}/streamlink-twitch-gui.AppImage"

    echo "==> [twitch] Fetching latest release info from GitHub..."
    local release_json
    release_json=$(curl -sL "https://api.github.com/repos/streamlink/streamlink-twitch-gui/releases/latest")

    local dl_url
    dl_url=$(echo "${release_json}" | grep -oE '"browser_download_url": "[^"]+x86_64\.AppImage"' | head -n1 | cut -d'"' -f4)

    local ver
    ver=$(echo "${release_json}" | grep -oE '"tag_name": "v[^"]+"' | head -n1 | cut -d'"' -f4 | sed 's/^v//')
    VERSION="${ver:-2.5.3}"

    if [[ -z "${dl_url}" ]]; then
        dl_url="https://github.com/streamlink/streamlink-twitch-gui/releases/download/v${VERSION}/streamlink-twitch-gui-v${VERSION}-x86_64.AppImage"
    fi

    echo "==> [twitch] Detected version: ${VERSION}"

    if [[ -f "${appimage_path}" ]] && [[ $(stat -c%s "${appimage_path}" 2>/dev/null || echo 0) -gt 50000000 ]]; then
        echo "==> [twitch] Existing archive verified in cache, skipping download."
    else
        echo "==> [twitch] Downloading release from: ${dl_url}..."
        curl -fLC - --retry 3 --retry-delay 2 -o "${appimage_path}" "${dl_url}"
    fi

    chmod +x "${appimage_path}"

    echo "==> [twitch] Extracting upstream AppImage..."
    cd "${work_dir}"
    rm -rf "${work_dir}/squashfs-root"
    "${appimage_path}" --appimage-extract >/dev/null

    echo "==> [twitch] Assembling AppDir..."
    cp -a "${work_dir}/squashfs-root"/* "${appdir}/"

    # Configure AppRun
    echo "==> [twitch] Configuring AppRun entrypoint..."
    cat << 'EOF' > "${appdir}/AppRun"
#!/usr/bin/env bash
set -e

HERE="$(dirname "$(readlink -f "${0}")")"
TWITCH_DIR="${HERE}/opt/streamlink-twitch-gui"

export PATH="${TWITCH_DIR}:${HERE}/usr/bin:${PATH}"
export LD_LIBRARY_PATH="${TWITCH_DIR}:${HERE}/usr/lib:${LD_LIBRARY_PATH}"

EXTRA_ARGS=("--no-sandbox")

if [[ -x "${TWITCH_DIR}/streamlink-twitch-gui" ]]; then
    exec "${TWITCH_DIR}/streamlink-twitch-gui" "${EXTRA_ARGS[@]}" "$@"
elif [[ -x "${HERE}/usr/bin/streamlink-twitch-gui" ]]; then
    exec "${HERE}/usr/bin/streamlink-twitch-gui" "${EXTRA_ARGS[@]}" "$@"
else
    exec "${HERE}/AppRun.wrapped" "${EXTRA_ARGS[@]}" "$@"
fi
EOF
    chmod +x "${appdir}/AppRun"

    # Setup Desktop File & Icon
    echo "==> [twitch] Configuring desktop file and icons..."
    rm -f "${appdir}/streamlink-twitch-gui.desktop" "${appdir}/usr/share/applications/streamlink-twitch-gui.desktop"
    rm -rf "${appdir}/usr/share/metainfo"

    cat << EOF > "${appdir}/twitch.desktop"
[Desktop Entry]
Type=Application
Name=Twitch
GenericName=Twitch Desktop
Comment=Browse Twitch.tv and watch live streams
Keywords=streamlink;twitch;streaming;gaming;
Categories=AudioVideo;Network;Video;
StartupWMClass=streamlink-twitch-gui
Exec=AppRun %u
Icon=twitch
X-AppImage-Version=${VERSION}
EOF

    local script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
    if [[ -f "${script_dir}/icons/twitch.png" ]]; then
        cp "${script_dir}/icons/twitch.png" "${appdir}/twitch.png"
    elif [[ -f "${appdir}/usr/share/icons/hicolor/256x256/apps/streamlink-twitch-gui.png" ]]; then
        cp "${appdir}/usr/share/icons/hicolor/256x256/apps/streamlink-twitch-gui.png" "${appdir}/twitch.png"
    fi
    ln -sf twitch.png "${appdir}/.DirIcon"

    echo "==> [twitch] AppDir preparation complete."
}
