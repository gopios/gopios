#!/usr/bin/env bash
# Recipe: Opera Browser
# Builds an AppImage directly from official Opera debian repository

RECIPE_NAME="Opera Browser"
RECIPE_DESC="Fast and secure web browser with built-in VPN and ad blocker"
APP_NAME="Opera"

build_recipe() {
    local work_dir="$1"
    local appdir="$2"
    local deb_path="${work_dir}/opera.deb"

    echo "==> [opera] Fetching latest package metadata from Opera repository..."
    local rel_path
    rel_path=$(curl -sL "https://deb.opera.com/opera-stable/dists/stable/non-free/binary-amd64/Packages.gz" | zcat | awk '/^Package: opera-stable$/{flag=1} flag && /^Filename:/{print $2; exit}')

    if [[ -z "${rel_path}" ]]; then
        echo "Error: Could not resolve Opera package URL from repository metadata." >&2
        return 1
    fi

    local deb_url="https://deb.opera.com/opera-stable/${rel_path}"
    if [[ -f "${deb_path}" ]] && bsdtar -tf "${deb_path}" >/dev/null 2>&1; then
        echo "==> [opera] Existing package verified in cache, skipping download."
    else
        echo "==> [opera] Downloading: ${deb_url}..."
        curl -fL --retry 3 --retry-delay 2 -o "${deb_path}" "${deb_url}"
    fi

    echo "==> [opera] Extracting package payload..."
    cd "${work_dir}"
    bsdtar -xf "${deb_path}" data.tar.xz control.tar.xz

    echo "==> [opera] Unpacking into AppDir..."
    tar -xf data.tar.xz -C "${appdir}"

    # Extract version
    local ver
    ver=$(tar -xOf control.tar.xz ./control 2>/dev/null | grep -E '^Version:' | awk '{print $2}' | cut -d'-' -f1)
    VERSION="${ver:-latest}"
    echo "==> [opera] Detected version: ${VERSION}"

    # Locate opera binary
    local opera_bin=""
    if [[ -f "${appdir}/usr/lib/x86_64-linux-gnu/opera/opera" ]]; then
        opera_bin="usr/lib/x86_64-linux-gnu/opera/opera"
    elif [[ -f "${appdir}/usr/lib/opera/opera" ]]; then
        opera_bin="usr/lib/opera/opera"
    else
        opera_bin=$(find "${appdir}" -type f -name opera -perm -111 | head -n1 | sed "s|^${appdir}/||")
    fi

    # Setup AppRun
    echo "==> [opera] Configuring AppRun entrypoint..."
    cat << EOF > "${appdir}/AppRun"
#!/usr/bin/env bash
set -e

HERE="\$(dirname "\$(readlink -f "\${0}")")"
OPERA_DIR="\${HERE}/$(dirname "${opera_bin}")"

export PATH="\${OPERA_DIR}:\${HERE}/usr/bin:\${PATH}"
export LD_LIBRARY_PATH="\${OPERA_DIR}:\${HERE}/usr/lib:\${LD_LIBRARY_PATH}"

EXTRA_ARGS=()
if ! unshare --user true 2>/dev/null; then
    EXTRA_ARGS+=("--no-sandbox")
fi

exec "\${HERE}/${opera_bin}" "\${EXTRA_ARGS[@]}" "\$@"
EOF
    chmod +x "${appdir}/AppRun"

    # Setup Desktop File & Icon
    echo "==> [opera] Configuring desktop file and icons..."
    if [[ -f "${appdir}/usr/share/applications/opera.desktop" ]]; then
        cp "${appdir}/usr/share/applications/opera.desktop" "${appdir}/opera.desktop"
        sed -i 's|^Exec=.*|Exec=AppRun %U|' "${appdir}/opera.desktop"
    fi

    local icon_src
    icon_src=$(find "${appdir}/usr/share/icons" -name "opera.png" 2>/dev/null | sort -V | tail -n 1)
    if [[ -n "${icon_src}" && -f "${icon_src}" ]]; then
        cp "${icon_src}" "${appdir}/opera.png"
        ln -sf opera.png "${appdir}/.DirIcon"
    fi

    echo "==> [opera] AppDir preparation complete."
}
