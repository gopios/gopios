#!/usr/bin/env bash
# ==============================================================================
# GopiOS appimage-hub: Unified AppImage Builder
# ==============================================================================
# Packages applications into portable x86_64 AppImages using official upstream
# binaries, debian packages, and standalone distributions.
#
# Usage:
#   ./build-appimage.sh [options] <application>
#   ./build-appimage.sh google-chrome
#   ./build-appimage.sh firefox
#   ./build-appimage.sh opera
#   ./build-appimage.sh libreoffice
# ==============================================================================

set -eo pipefail

BASE_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
RECIPES_DIR="${BASE_DIR}/recipes"
TOOLS_DIR="${BASE_DIR}/tools"
APPIMAGETOOL="${TOOLS_DIR}/appimagetool"
BUILD_ROOT="${BASE_DIR}/build"
DIST_DIR="${BASE_DIR}/dist"

# ANSI color codes
BOLD='\033[1m'
GREEN='\033[0;32m'
BLUE='\033[0;34m'
YELLOW='\033[1;33m'
RED='\033[0;31m'
NC='\033[0m'

print_banner() {
    echo -e "${BOLD}${BLUE}================================================================${NC}"
    echo -e "${BOLD}${BLUE}   GopiOS appimage-hub — AppImage Build System${NC}"
    echo -e "${BOLD}${BLUE}================================================================${NC}"
}

usage() {
    print_banner
    echo -e "Usage: $0 [options] <app-name>\n"
    echo -e "Commands & Options:"
    echo -e "  ${BOLD}<app-name>${NC}         Build AppImage for specified application (e.g. google-chrome)"
    echo -e "  ${BOLD}-l, --list${NC}         List all available recipes"
    echo -e "  ${BOLD}-a, --all${NC}          Build AppImages for all available recipes"
    echo -e "  ${BOLD}-c, --clean${NC}        Clean the build cache directory (${BUILD_ROOT})"
    echo -e "  ${BOLD}-o, --out <dir>${NC}    Specify custom output directory (default: ${DIST_DIR})"
    echo -e "  ${BOLD}-h, --help${NC}         Display this help message\n"
    echo -e "Examples:"
    echo -e "  $0 google-chrome"
    echo -e "  $0 firefox"
    echo -e "  $0 opera"
    echo -e "  $0 libreoffice"
    echo -e "  $0 --list"
    exit 0
}

check_dependencies() {
    local missing=()
    for cmd in curl bsdtar tar; do
        if ! command -v "$cmd" >/dev/null 2>&1; then
            missing+=("$cmd")
        fi
    done

    if [[ ${#missing[@]} -gt 0 ]]; then
        echo -e "${RED}Error: Missing required system tools: ${missing[*]}${NC}" >&2
        exit 1
    fi

    # Ensure appimagetool exists and is executable
    if [[ ! -x "${APPIMAGETOOL}" ]]; then
        mkdir -p "${TOOLS_DIR}"
        echo -e "${YELLOW}Notice: appimagetool not found. Fetching continuous build...${NC}"
        curl -fL -o "${APPIMAGETOOL}" "https://github.com/AppImage/AppImageKit/releases/download/continuous/appimagetool-x86_64.AppImage"
        chmod +x "${APPIMAGETOOL}"
    fi
}

normalize_app_name() {
    local name="$1"
    case "${name,,}" in
        chrome|google-chrome-stable)
            echo "google-chrome" ;;
        code|vscode)
            echo "visual-studio-code" ;;
        sublime|sublime-text-4)
            echo "sublime-text" ;;
        tg|telegram-desktop)
            echo "telegram" ;;
        lo|libreoffice-fresh)
            echo "libreoffice" ;;
        brave-bin|brave-browser)
            echo "brave" ;;
        discord-canary|discord-ptb)
            echo "discord" ;;
        whatsapp|whatsie|whatsapp-desktop)
            echo "whatsapp" ;;
        twitch|streamlink-twitch-gui|twitch-desktop)
            echo "twitch" ;;
        *)
            echo "${name,,}" ;;
    esac
}

list_recipes() {
    print_banner
    echo -e "${BOLD}Available Application Recipes:${NC}\n"
    printf "  %-22s %-26s %s\n" "IDENTIFIER" "NAME" "DESCRIPTION"
    printf "  %-22s %-26s %s\n" "----------------------" "--------------------------" "--------------------------------------"
    for r in "${RECIPES_DIR}"/*.sh; do
        if [[ -f "$r" ]]; then
            local id
            id=$(basename "$r" .sh)
            local r_name=""
            local r_desc=""
            r_name=$(grep -E '^RECIPE_NAME=' "$r" | cut -d'"' -f2)
            r_desc=$(grep -E '^RECIPE_DESC=' "$r" | cut -d'"' -f2)
            printf "  %-22s %-26s %s\n" "${id}" "${r_name:-$id}" "${r_desc}"
        fi
    done
    echo ""
}

clean_build() {
    echo -e "${YELLOW}Cleaning build cache directory (${BUILD_ROOT})...${NC}"
    rm -rf "${BUILD_ROOT}"
    echo -e "${GREEN}Build cache cleaned successfully.${NC}"
}

build_single() {
    local target_raw="$1"
    local target
    target=$(normalize_app_name "$target_raw")
    local recipe="${RECIPES_DIR}/${target}.sh"

    if [[ ! -f "${recipe}" ]]; then
        echo -e "${RED}Error: Recipe '${target}' not found in ${RECIPES_DIR}.${NC}" >&2
        echo -e "Use '$0 --list' to see available applications." >&2
        return 1
    fi

    echo -e "\n${BOLD}${BLUE}>>> Preparing build for: ${target}${NC}"
    local work_dir="${BUILD_ROOT}/${target}"
    local appdir="${work_dir}/AppDir"

    mkdir -p "${work_dir}" "${DIST_DIR}"
    rm -rf "${appdir}"
    mkdir -p "${appdir}"

    # Default variables overwritten by recipe
    VERSION="latest"
    APP_NAME="${target^}"
    DIRECT_APPIMAGE_PATH=""

    # Source and execute the recipe
    source "${recipe}"
    build_recipe "${work_dir}" "${appdir}"

    local output_filename="${APP_NAME}-${VERSION}-x86_64.AppImage"
    local output_path="${DIST_DIR}/${output_filename}"

    if [[ -n "${DIRECT_APPIMAGE_PATH}" && -f "${DIRECT_APPIMAGE_PATH}" ]]; then
        echo -e "${BOLD}${BLUE}==> Using direct upstream AppImage artifact...${NC}"
        cp "${DIRECT_APPIMAGE_PATH}" "${output_path}"
        chmod +x "${output_path}"
    else
        # Validate AppDir requirements
        if [[ ! -x "${appdir}/AppRun" ]]; then
            echo -e "${RED}Error: Recipe did not generate an executable AppRun at ${appdir}/AppRun${NC}" >&2
            return 1
        fi

        # Ensure desktop file is present at AppDir root
        local root_desktop
        root_desktop=$(find "${appdir}" -maxdepth 1 -name "*.desktop" 2>/dev/null | head -n1)
        if [[ -z "${root_desktop}" ]]; then
            local sub_desktop
            sub_desktop=$(find "${appdir}" -name "*.desktop" 2>/dev/null | head -n1)
            if [[ -n "${sub_desktop}" && -f "${sub_desktop}" ]]; then
                cp "${sub_desktop}" "${appdir}/"
            else
                echo -e "${RED}Error: No .desktop file found in AppDir.${NC}" >&2
                return 1
            fi
        fi

        # Ensure icon is present at AppDir root
        local root_icon
        root_icon=$(find "${appdir}" -maxdepth 1 \( -name "*.png" -o -name "*.svg" \) 2>/dev/null | head -n1)
        if [[ -z "${root_icon}" ]]; then
            local sub_icon
            sub_icon=$(find "${appdir}" \( -name "*.png" -o -name "*.svg" \) 2>/dev/null | head -n1)
            if [[ -n "${sub_icon}" && -f "${sub_icon}" ]]; then
                cp "${sub_icon}" "${appdir}/"
            fi
        fi

        echo -e "${BOLD}${BLUE}==> Packaging AppImage with appimagetool...${NC}"
        ARCH=x86_64 "${APPIMAGETOOL}" -n "${appdir}" "${output_path}"
        chmod +x "${output_path}"
    fi

    # Create / update friendly symlink in dist directory (e.g. dist/WhatsApp.AppImage)
    ln -sf "${output_filename}" "${DIST_DIR}/${APP_NAME}.AppImage"

    local size_mb
    size_mb=$(du -h "${output_path}" | awk '{print $1}')
    echo -e "${BOLD}${GREEN}================================================================${NC}"
    echo -e "${BOLD}${GREEN}  BUILD SUCCESSFUL!${NC}"
    echo -e "  Artifact : ${BOLD}${output_path}${NC}"
    echo -e "  Size     : ${size_mb}"
    echo -e "  Version  : ${VERSION}"
    echo -e "${BOLD}${GREEN}================================================================${NC}\n"
}

# --- Main Entry Point ---
check_dependencies

TARGET_APPS=()

while [[ $# -gt 0 ]]; do
    case "$1" in
        -h|--help)
            usage ;;
        -l|--list)
            list_recipes
            exit 0 ;;
        -c|--clean)
            clean_build
            exit 0 ;;
        -o|--out)
            DIST_DIR="$2"
            shift 2 ;;
        -a|--all)
            for r in "${RECIPES_DIR}"/*.sh; do
                TARGET_APPS+=("$(basename "$r" .sh)")
            done
            shift ;;
        *)
            TARGET_APPS+=("$1")
            shift ;;
    esac
done

if [[ ${#TARGET_APPS[@]} -eq 0 ]]; then
    usage
fi

for app in "${TARGET_APPS[@]}"; do
    build_single "$app"
done
