#!/usr/bin/env bash
# Recipe: WhatsApp (Whatsie Desktop Client)
# Builds an AppImage directly from official Whatsie GitHub releases

RECIPE_NAME="WhatsApp"
RECIPE_DESC="Feature-rich WhatsApp Web desktop client"
APP_NAME="WhatsApp"

build_recipe() {
    local work_dir="$1"
    local appdir="$2"
    local appimage_path="${work_dir}/whatsie.AppImage"

    echo "==> [whatsapp] Fetching latest release info from GitHub..."
    local release_json
    release_json=$(curl -sL "https://api.github.com/repos/keshavbhatt/whatsie/releases/latest")

    local dl_url
    dl_url=$(echo "${release_json}" | grep -oE '"browser_download_url": "[^"]+x86_64\.AppImage"' | head -n1 | cut -d'"' -f4)

    local ver
    ver=$(echo "${release_json}" | grep -oE '"tag_name": "v[^"]+"' | head -n1 | cut -d'"' -f4 | sed 's/^v//')
    VERSION="${ver:-6.1.1}"

    if [[ -z "${dl_url}" ]]; then
        dl_url="https://github.com/keshavbhatt/whatsie/releases/download/v${VERSION}/whatsie-${VERSION}-x86_64.AppImage"
    fi

    echo "==> [whatsapp] Detected version: ${VERSION}"

    if [[ -f "${appimage_path}" ]] && [[ $(stat -c%s "${appimage_path}" 2>/dev/null || echo 0) -gt 50000000 ]]; then
        echo "==> [whatsapp] Existing archive verified in cache, skipping download."
    else
        echo "==> [whatsapp] Downloading release from: ${dl_url}..."
        curl -fLC - --retry 3 --retry-delay 2 -o "${appimage_path}" "${dl_url}"
    fi

    chmod +x "${appimage_path}"

    echo "==> [whatsapp] Extracting upstream AppImage..."
    cd "${work_dir}"
    rm -rf "${work_dir}/squashfs-root"
    "${appimage_path}" --appimage-extract >/dev/null

    echo "==> [whatsapp] Assembling AppDir..."
    cp -a "${work_dir}/squashfs-root"/* "${appdir}/"

    # Configure AppRun
    echo "==> [whatsapp] Configuring AppRun entrypoint..."
    cat << 'EOF' > "${appdir}/AppRun"
#!/usr/bin/env bash
set -e

HERE="$(dirname "$(readlink -f "${0}")")"

export PATH="${HERE}/usr/bin:${PATH}"
export LD_LIBRARY_PATH="${HERE}/usr/lib:${LD_LIBRARY_PATH}"
export QT_PLUGIN_PATH="${HERE}/usr/plugins:${QT_PLUGIN_PATH}"
export QML2_IMPORT_PATH="${HERE}/usr/qml:${QML2_IMPORT_PATH}"

# Source any bundled AppRun hooks
if [[ -d "${HERE}/apprun-hooks" ]]; then
    for hook in "${HERE}/apprun-hooks"/*; do
        if [[ -r "${hook}" ]]; then
            source "${hook}"
        fi
    done
fi

EXTRA_ARGS=()
if ! unshare --user true 2>/dev/null; then
    EXTRA_ARGS+=("--no-sandbox")
fi

exec "${HERE}/usr/bin/whatsie" "${EXTRA_ARGS[@]}" "$@"
EOF
    chmod +x "${appdir}/AppRun"

    # Setup Desktop File & Icon
    echo "==> [whatsapp] Configuring desktop file and icons..."
    rm -f "${appdir}/com.ktechpit.whatsie.desktop" "${appdir}/usr/share/applications/com.ktechpit.whatsie.desktop"
    rm -rf "${appdir}/usr/share/metainfo"

    cat << 'EOF' > "${appdir}/whatsapp.desktop"
[Desktop Entry]
Name=WhatsApp
GenericName=WhatsApp Desktop
Comment=Feature-rich WhatsApp Web desktop client
Icon=whatsapp
Exec=AppRun %u
Terminal=false
Type=Application
Categories=Network;InstantMessaging;Chat;
Keywords=WhatsApp;Whatsie;Chat;Messaging;
StartupWMClass=whatsie
StartupNotify=true
MimeType=x-scheme-handler/whatsapp;
X-GNOME-UsesNotifications=true
Actions=NewChat;Settings;

[Desktop Action NewChat]
Name=New chat
Exec=AppRun --new-chat

[Desktop Action Settings]
Name=Settings
Exec=AppRun --settings
EOF

    local script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
    if [[ -f "${script_dir}/icons/whatsapp.png" ]]; then
        cp "${script_dir}/icons/whatsapp.png" "${appdir}/whatsapp.png"
    elif [[ -f "${appdir}/usr/share/icons/hicolor/256x256/apps/com.ktechpit.whatsie.png" ]]; then
        cp "${appdir}/usr/share/icons/hicolor/256x256/apps/com.ktechpit.whatsie.png" "${appdir}/whatsapp.png"
    fi
    ln -sf whatsapp.png "${appdir}/.DirIcon"

    echo "==> [whatsapp] AppDir preparation complete."
}
