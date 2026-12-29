#!/usr/bin/env bash
# Recipe: Mozilla Firefox
# Builds an AppImage directly from official Mozilla Linux 64-bit release

RECIPE_NAME="Mozilla Firefox"
RECIPE_DESC="Fast, private and independent web browser by Mozilla"
APP_NAME="Firefox"

build_recipe() {
    local work_dir="$1"
    local appdir="$2"
    local tar_path="${work_dir}/firefox.tar.xz"
    local dl_url="https://download.mozilla.org/?product=firefox-latest-ssl&os=linux64&lang=en-US"

    if [[ -f "${tar_path}" ]] && tar -tf "${tar_path}" >/dev/null 2>&1; then
        echo "==> [firefox] Existing archive verified in cache, skipping download."
    else
        echo "==> [firefox] Downloading latest release from Mozilla CDN..."
        curl -fL --retry 3 --retry-delay 2 -o "${tar_path}" "${dl_url}"
    fi

    echo "==> [firefox] Unpacking into AppDir..."
    mkdir -p "${appdir}/usr/lib" "${appdir}/usr/bin"
    tar -xf "${tar_path}" -C "${appdir}/usr/lib/"

    # Version extraction
    local ver
    if [[ -f "${appdir}/usr/lib/firefox/application.ini" ]]; then
        ver=$(grep -E '^Version=' "${appdir}/usr/lib/firefox/application.ini" | cut -d'=' -f2)
    fi
    VERSION="${ver:-latest}"
    echo "==> [firefox] Detected version: ${VERSION}"

    # Setup AppRun
    echo "==> [firefox] Configuring AppRun entrypoint..."
    cat << 'EOF' > "${appdir}/AppRun"
#!/usr/bin/env bash
set -e

HERE="$(dirname "$(readlink -f "${0}")")"

export PATH="${HERE}/usr/lib/firefox:${HERE}/usr/bin:${PATH}"
export LD_LIBRARY_PATH="${HERE}/usr/lib/firefox:${LD_LIBRARY_PATH}"
export MOZ_APP_LAUNCHER="${HERE}/AppRun"

exec "${HERE}/usr/lib/firefox/firefox" "$@"
EOF
    chmod +x "${appdir}/AppRun"

    # Setup Desktop File
    echo "==> [firefox] Configuring desktop file and icons..."
    cat << 'EOF' > "${appdir}/firefox.desktop"
[Desktop Entry]
Version=1.0
Name=Firefox Web Browser
Comment=Browse the World Wide Web
GenericName=Web Browser
Exec=AppRun %u
Terminal=false
X-MultipleArgs=false
Type=Application
Icon=firefox
Categories=GNOME;GTK;Network;WebBrowser;
MimeType=text/html;text/xml;application/xhtml+xml;application/xml;application/rss+xml;application/rdf+xml;image/gif;image/jpeg;image/png;x-scheme-handler/http;x-scheme-handler/https;
StartupNotify=true
StartupWMClass=firefox
Actions=new-window;new-private-window;

[Desktop Action new-window]
Name=Open a New Window
Exec=AppRun --new-window %u

[Desktop Action new-private-window]
Name=Open a New Private Window
Exec=AppRun --private-window %u
EOF

    # Setup Icon
    local icon_src="${appdir}/usr/lib/firefox/browser/chrome/icons/default/default128.png"
    if [[ -f "${icon_src}" ]]; then
        cp "${icon_src}" "${appdir}/firefox.png"
        ln -sf firefox.png "${appdir}/.DirIcon"
        mkdir -p "${appdir}/usr/share/icons/hicolor/128x128/apps"
        cp "${icon_src}" "${appdir}/usr/share/icons/hicolor/128x128/apps/firefox.png"
    fi

    echo "==> [firefox] AppDir preparation complete."
}
