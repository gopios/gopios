#!/usr/bin/env bash
# Recipe: Sublime Text 4
# Builds an AppImage directly from official Sublime HQ standalone release

RECIPE_NAME="Sublime Text"
RECIPE_DESC="A sophisticated text editor for code, markup and prose"
APP_NAME="Sublime-Text"

build_recipe() {
    local work_dir="$1"
    local appdir="$2"

    echo "==> [sublime-text] Fetching latest build URL..."
    local dl_url
    dl_url=$(curl -sL "https://www.sublimetext.com/download" | grep -oE 'https://download\.sublimetext\.com/sublime_text_build_[0-9]+_x64\.tar\.xz' | head -n1)

    if [[ -z "${dl_url}" ]]; then
        echo "Error: Could not resolve Sublime Text download URL." >&2
        return 1
    fi

    local tar_path="${work_dir}/sublime_text.tar.xz"
    echo "==> [sublime-text] Downloading: ${dl_url}..."
    curl -fLC - --retry 3 --retry-delay 2 -o "${tar_path}" "${dl_url}"

    echo "==> [sublime-text] Unpacking into AppDir..."
    mkdir -p "${appdir}/opt/sublime_text"
    tar -xf "${tar_path}" --strip-components=1 -C "${appdir}/opt/sublime_text"

    local ver
    ver=$(echo "${dl_url}" | grep -oE 'build_[0-9]+' | cut -d'_' -f2)
    VERSION="${ver:-latest}"
    echo "==> [sublime-text] Detected version: ${VERSION}"

    # Setup AppRun
    echo "==> [sublime-text] Configuring AppRun entrypoint..."
    cat << 'EOF' > "${appdir}/AppRun"
#!/usr/bin/env bash
set -e

HERE="$(dirname "$(readlink -f "${0}")")"
SUB_DIR="${HERE}/opt/sublime_text"

export PATH="${SUB_DIR}:${HERE}/usr/bin:${PATH}"
export LD_LIBRARY_PATH="${SUB_DIR}:${HERE}/usr/lib:${LD_LIBRARY_PATH}"

exec "${SUB_DIR}/sublime_text" "$@"
EOF
    chmod +x "${appdir}/AppRun"

    # Setup Desktop File & Icon
    echo "==> [sublime-text] Configuring desktop file and icons..."
    local dt="${appdir}/opt/sublime_text/sublime_text.desktop"
    if [[ -f "${dt}" ]]; then
        cp "${dt}" "${appdir}/sublime_text.desktop"
        sed -i 's|^Exec=.*|Exec=AppRun %F|' "${appdir}/sublime_text.desktop"
    fi

    local ic="${appdir}/opt/sublime_text/Icon/256x256/sublime-text.png"
    if [[ -f "${ic}" ]]; then
        cp "${ic}" "${appdir}/sublime-text.png"
        ln -sf sublime-text.png "${appdir}/.DirIcon"
    fi

    echo "==> [sublime-text] AppDir preparation complete."
}
