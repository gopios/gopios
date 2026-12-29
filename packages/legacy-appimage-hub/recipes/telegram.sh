#!/usr/bin/env bash
# Recipe: Telegram Desktop
# Builds an AppImage directly from official Telegram Linux 64-bit release

RECIPE_NAME="Telegram Desktop"
RECIPE_DESC="Fast and secure cloud-based mobile and desktop messaging app"
APP_NAME="Telegram"

build_recipe() {
    local work_dir="$1"
    local appdir="$2"
    local tar_path="${work_dir}/tsetup.tar.xz"
    local dl_url="https://telegram.org/dl/desktop/linux"

    if [[ -f "${tar_path}" ]] && tar -tf "${tar_path}" >/dev/null 2>&1; then
        echo "==> [telegram] Existing archive verified in cache, skipping download."
    else
        echo "==> [telegram] Downloading latest release from Telegram CDN..."
        curl -fL --retry 3 --retry-delay 2 -o "${tar_path}" "${dl_url}"
    fi

    echo "==> [telegram] Unpacking into AppDir..."
    mkdir -p "${appdir}/opt/telegram"
    tar -xf "${tar_path}" --strip-components=1 -C "${appdir}/opt/telegram"

    # Version extraction
    local ver
    ver=$(curl -sL "https://api.github.com/repos/telegramdesktop/tdesktop/releases/latest" 2>/dev/null | grep -oE '"tag_name": "v[^"]+"' | head -n1 | cut -d'"' -f4 | sed 's/^v//')
    VERSION="${ver:-latest}"
    echo "==> [telegram] Detected version: ${VERSION}"

    # Setup AppRun
    echo "==> [telegram] Configuring AppRun entrypoint..."
    cat << 'EOF' > "${appdir}/AppRun"
#!/usr/bin/env bash
set -e

HERE="$(dirname "$(readlink -f "${0}")")"
exec "${HERE}/opt/telegram/Telegram" "$@"
EOF
    chmod +x "${appdir}/AppRun"

    # Setup Desktop File & Icon
    echo "==> [telegram] Configuring desktop file and icons..."
    cat << 'EOF' > "${appdir}/telegramdesktop.desktop"
[Desktop Entry]
Version=1.0
Name=Telegram Desktop
Comment=Official desktop version of Telegram messaging app
Exec=AppRun -- %u
Icon=telegram
Terminal=false
StartupWMClass=TelegramDesktop
Type=Application
Categories=Network;InstantMessaging;Qt;
MimeType=x-scheme-handler/tg;
Keywords=tg;chat;im;messaging;messenger;sms;tdesktop;
EOF

    # Extract icon or download high-res icon
    curl -sL -o "${appdir}/telegram.png" "https://raw.githubusercontent.com/telegramdesktop/tdesktop/dev/Telegram/Resources/art/icon256.png"
    ln -sf telegram.png "${appdir}/.DirIcon"

    echo "==> [telegram] AppDir preparation complete."
}
