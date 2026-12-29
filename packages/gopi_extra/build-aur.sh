#!/bin/bash
set -euo pipefail

# Build AUR (or local PKGBUILD) packages for [gopi_extra] without sweeping up
# system [core]/[extra] dependency packages.
#
# Usage:
#   ./packages/gopi_extra/build-aur.sh google-chrome freedownloadmanager
#   ./packages/gopi_extra/build-aur.sh --all
#   ./packages/gopi_extra/build-aur.sh --push google-chrome
#   ./packages/gopi_extra/build-aur.sh --keep-debug <pkg>

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
SRC_DIR="$SCRIPT_DIR/src"
LOCAL_DIR="$SCRIPT_DIR/local"
PKGS_DIR="$SCRIPT_DIR/pkgs"
PACKAGES_FILE="$SCRIPT_DIR/gopi_extra.list.txt"

if [ "$EUID" -eq 0 ]; then
    echo "ERROR: Do not run build-aur.sh as root (makepkg must run as a regular user)." >&2
    exit 1
fi

for cmd in git makepkg; do
    if ! command -v "$cmd" >/dev/null 2>&1; then
        echo "ERROR: Required command '$cmd' not found." >&2
        exit 1
    fi
done

BUILD_ALL=0
AUTO_PUSH=0
KEEP_DEBUG=0
NO_DEPS=0
MAKEPKG_EXTRA_ARGS=()
TARGETS=()

while [ $# -gt 0 ]; do
    case "$1" in
        --all)
            BUILD_ALL=1
            shift
            ;;
        --push)
            AUTO_PUSH=1
            shift
            ;;
        --keep-debug)
            KEEP_DEBUG=1
            shift
            ;;
        --nodeps)
            NO_DEPS=1
            shift
            ;;
        --skippgpcheck)
            MAKEPKG_EXTRA_ARGS+=("--skippgpcheck")
            shift
            ;;
        -h|--help)
            sed -n '4,12p' "$0" | sed 's/^# \{0,1\}//'
            exit 0
            ;;
        -*)
            echo "ERROR: Unknown option '$1'" >&2
            exit 1
            ;;
        *)
            TARGETS+=("$1")
            shift
            ;;
    esac
done

if [ "$BUILD_ALL" -eq 1 ]; then
    if [ ! -f "$PACKAGES_FILE" ]; then
        echo "ERROR: $PACKAGES_FILE not found." >&2
        exit 1
    fi
    while IFS= read -r line || [ -n "$line" ]; do
        read -r pkg _ <<< "${line%%#*}" || true
        [ -n "$pkg" ] && TARGETS+=("$pkg")
    done < "$PACKAGES_FILE"
fi

if [ "${#TARGETS[@]}" -eq 0 ]; then
    echo "Usage: $0 [--all] [--push] [--keep-debug] [--skippgpcheck] <aur-pkg> [aur-pkg2 ...]" >&2
    exit 1
fi

# Warn if host pacman.conf does not point to GopiOS pinned repos
if [ -f /etc/pacman.conf ] && ! grep -q "siliconpin.in/gopi-" /etc/pacman.conf 2>/dev/null; then
    echo "WARNING: /etc/pacman.conf does not appear to use GopiOS pinned repos."
    echo "         Prebuilt *-bin apps usually work, but source-built packages may link"
    echo "         against newer shared libraries than GopiOS ships."
fi

mkdir -p "$SRC_DIR" "$PKGS_DIR"

BUILT_FILES=()

build_one() {
    local pkg="$1"
    local build_dir=""
    local stage_dir=""

    echo "=========================================="
    echo "==> Building package: $pkg"
    echo "=========================================="

    if [ -f "$LOCAL_DIR/$pkg/PKGBUILD" ]; then
        echo "==> Using local PKGBUILD from $LOCAL_DIR/$pkg"
        build_dir="$LOCAL_DIR/$pkg"
    else
        build_dir="$SRC_DIR/$pkg"
        if [ -d "$build_dir/.git" ]; then
            echo "==> Updating AUR repo in $build_dir..."
            git -C "$build_dir" fetch --depth=1 origin
            git -C "$build_dir" reset --hard origin/HEAD
            git -C "$build_dir" clean -fdx
        else
            rm -rf "$build_dir"
            echo "==> Cloning https://aur.archlinux.org/${pkg}.git..."
            git clone --depth=1 "https://aur.archlinux.org/${pkg}.git" "$build_dir"
        fi
    fi

    stage_dir="$(mktemp -d "$SCRIPT_DIR/.stage.${pkg}.XXXXXX")"
    trap 'rm -rf "${stage_dir:-}"' RETURN

    (
        cd "$build_dir"
        # Force .pkg.tar.zst output into isolated stage_dir so ONLY built packages are collected
        local makepkg_flags=(-srf --noconfirm)
        if [ "$NO_DEPS" -eq 1 ]; then
            makepkg_flags=(-df --noconfirm)
        fi
        PKGDEST="$stage_dir" PKGEXT=".pkg.tar.zst" \
            makepkg "${makepkg_flags[@]}" "${MAKEPKG_EXTRA_ARGS[@]}"
    )

    local found=0
    shopt -s nullglob
    for f in "$stage_dir"/*.pkg.tar.zst; do
        local base
        base="$(basename "$f")"
        if [ "$KEEP_DEBUG" -eq 0 ] && [[ "$base" == *-debug-*.pkg.tar.zst ]]; then
            echo "    Skipping debug package: $base"
            continue
        fi
        mv -f "$f" "$PKGS_DIR/$base"
        echo "    Staged: $PKGS_DIR/$base"
        BUILT_FILES+=("$PKGS_DIR/$base")
        found=1
    done
    shopt -u nullglob

    rm -rf "$stage_dir"
    trap - RETURN

    if [ "$found" -eq 0 ]; then
        echo "ERROR: No .pkg.tar.zst artifacts produced for $pkg." >&2
        exit 1
    fi
}

for pkg in "${TARGETS[@]}"; do
    build_one "$pkg"
done

echo "=========================================="
echo "==> Build complete! Staged ${#BUILT_FILES[@]} package(s) in $PKGS_DIR:"
for f in "${BUILT_FILES[@]}"; do
    echo "    $(basename "$f") ($(du -h "$f" | cut -f1))"
done
echo "=========================================="

if [ "$AUTO_PUSH" -eq 1 ]; then
    "$SCRIPT_DIR/sync-r2.sh" --push
else
    echo "Next step: publish to [gopi_extra] on R2 with:"
    echo "  $SCRIPT_DIR/sync-r2.sh --push"
fi
