#!/bin/bash
set -e

if [ "$EUID" -ne 0 ]; then
    echo "ERROR: mkarchiso must be run as root. Please run: sudo $0 [desktop|server|nvidia|all]" >&2
    exit 1
fi

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

if [ -d "/run/media/kar/gopios/usr/bin" ] && [[ ":$PATH:" != *":/run/media/kar/gopios/usr/bin:"* ]]; then
    export PATH="/run/media/kar/gopios/usr/bin:$PATH"
fi

EDITION="${1:-desktop}"
if [ "$EDITION" = "all" ]; then
    echo "=========================================="
    echo " Building ALL GopiOS Editions"
    echo "=========================================="
    for ed in desktop server nvidia; do
        echo "==> Starting build for $ed..."
        "$SCRIPT_DIR/build.sh" "$ed"
    done
    exit 0
fi

case "$EDITION" in
    desktop|server|nvidia) ;;
    *)
        echo "ERROR: Invalid edition '$EDITION'." >&2
        echo "Usage: sudo $0 [desktop|server|nvidia|all]" >&2
        exit 1
        ;;
esac

echo "=========================================="
echo " Building GopiOS ISO Edition: $EDITION"
echo "=========================================="

# Work, cache, staging, and output directories (kept outside repo to keep repo light)
TMP_BASE="${GOPIOS_TMP_DIR:-$(cd "$SCRIPT_DIR/.." && pwd)/tmp}"
WORK_BASE="${WORK_BASE:-$TMP_BASE/work}"
WORK="$WORK_BASE/archiso"
OS="$TMP_BASE/os-tmp"
CACHE_DIR="$TMP_BASE/package_cache"
OUT_DIR="$TMP_BASE/out"
PKG_GEN_DIR="$TMP_BASE/packages"
LOCAL_REPO="$TMP_BASE/local_repo"

# Migrate legacy ../package_cache into ../tmp/package_cache if present
LEGACY_CACHE_DIR="$(cd "$SCRIPT_DIR/.." && pwd)/package_cache"
if [ ! -d "$CACHE_DIR" ] && [ -d "$LEGACY_CACHE_DIR" ]; then
    mkdir -p "$TMP_BASE"
    mv "$LEGACY_CACHE_DIR" "$CACHE_DIR" 2>/dev/null || true
fi

clean_work_dirs() {
    local target_work="$1"
    local target_os="$2"

    # Guard against empty or root paths
    if [ -n "$target_work" ] && [ "$target_work" != "/" ] && [ -d "$target_work" ]; then
        # Unmount any submounts inside WORK_BASE in reverse order
        awk -v p="$target_work" '$2 == p || index($2, p "/") == 1 { print $2 }' /proc/mounts 2>/dev/null \
            | sort -r \
            | while IFS= read -r mnt; do
                umount "$mnt" 2>/dev/null || umount -l "$mnt" 2>/dev/null || true
            done
        if mountpoint -q "$target_work"; then
            umount "$target_work" 2>/dev/null || umount -l "$target_work" 2>/dev/null || true
        fi
        # Only remove directory if no submounts remain
        if ! awk -v p="$target_work" '$2 == p || index($2, p "/") == 1 { found=1 } END { exit !found }' /proc/mounts 2>/dev/null; then
            chmod -R u+w "$target_work" 2>/dev/null || true
            rm -rf "$target_work"
        fi
    fi

    if [ -n "$target_os" ] && [ "$target_os" != "/" ] && [ -e "$target_os" ]; then
        chmod -R u+w "$target_os" 2>/dev/null || true
        rm -rf "$target_os"
    fi
}

cleanup() {
    local exit_code=$?
    echo "==> Cleaning work directory..."
    clean_work_dirs "$WORK_BASE" "$OS"
    exit "$exit_code"
}
trap cleanup EXIT INT TERM

echo "==> Ensuring a clean work directory before starting..."
clean_work_dirs "$WORK_BASE" "$OS"
if [ -e "$WORK_BASE" ] || [ -e "$OS" ]; then
    echo "ERROR: Could not remove previous work directories ($WORK_BASE / $OS). Check active mounts under $WORK_BASE." >&2
    exit 1
fi
mkdir -p "$OS" "$WORK"

# Ensure local repo mirror exists from local sync databases
for repo in core extra gopi_extra multilib; do
    mkdir -p "$LOCAL_REPO/$repo/os/x86_64"
    if [ -f "/var/lib/pacman/sync/$repo.db" ] && [ ! -e "$LOCAL_REPO/$repo/os/x86_64/$repo.db" ]; then
        ln -sf "/var/lib/pacman/sync/$repo.db" "$LOCAL_REPO/$repo/os/x86_64/$repo.db"
    fi
done

# Run genPak.sh every time to resolve packages and ensure cache is up to date
echo "=========================================="
echo "==> Resolving packages and updating cache for $EDITION edition..."
echo "=========================================="
bash "$SCRIPT_DIR/genPak.sh" "$EDITION"

mkdir -p "$CACHE_DIR" "$OUT_DIR" "$PKG_GEN_DIR"
rm -f "$CACHE_DIR"/*.part

echo "==> Preparing build root..."
PACMAN_CONF_SRC="$SCRIPT_DIR/gopios/src/opt/pacman-gopi.conf"
if [ ! -f "$PACMAN_CONF_SRC" ]; then
    echo "ERROR: Pacman configuration file '$PACMAN_CONF_SRC' not found." >&2
    exit 1
fi
awk -v cache_dir="$CACHE_DIR" -v local_repo="$LOCAL_REPO" '
    /^\[.*\]$/ {
        sec = substr($0, 2, length($0) - 2)
        added_local[sec] = 0
        print
        next
    }
    sec == "options" && /^#?CacheDir[[:space:]]*=/ {
        if (!done_cache) {
            print "CacheDir    = " cache_dir "/"
            print "CacheDir    = /var/cache/pacman/pkg/"
            done_cache = 1
        }
        next
    }
    sec == "options" && /^NoExtract[[:space:]]*=/ {
        if ($0 !~ /(^|[[:space:]])etc\/hostname([[:space:]]|$)/) {
            print $0 " etc/hostname"
        } else {
            print
        }
        next
    }
    /^SigLevel[[:space:]]*=/ {
        print "SigLevel = Never"
        next
    }
    /^LocalFileSigLevel[[:space:]]*=/ {
        print "LocalFileSigLevel = Never"
        next
    }
    sec != "options" && /^Server[[:space:]]*=[[:space:]]*file:\/\// {
        next
    }
    sec != "options" && /^Server[[:space:]]*=/ {
        if (!added_local[sec]) {
            print "Server = file://" local_repo "/" sec "/os/x86_64"
            added_local[sec] = 1
        }
        print
        next
    }
    { print }
' "$PACMAN_CONF_SRC" > "$OS/pacman.conf"
rsync -a fs/fsRoot/ "$OS/"
rm -f "$OS/airootfs/usr/lib/os-release" "$OS/airootfs/etc/lsb-release"
echo "gopios" > "$OS/airootfs/etc/hostname"
echo "UTC" > "$OS/airootfs/etc/timezone"
ln -sf ../usr/share/zoneinfo/UTC "$OS/airootfs/etc/localtime"
ln -sf /run/systemd/resolve/stub-resolv.conf "$OS/airootfs/etc/resolv.conf"
echo "${EDITION}" > "$OS/airootfs/etc/gopios-edition"
if [ ! -f "$OS/airootfs/etc/hosts" ]; then
    cat << 'EOF' > "$OS/airootfs/etc/hosts"
127.0.0.1   localhost
::1         localhost
127.0.1.1   gopios.localdomain gopios
EOF
fi

# Prepare package list for unified live image (GopiOS Desktop/Server/Nvidia + Archiso core tools)
case "$EDITION" in
    server)
        PKG_LIST_FILE="$PKG_GEN_DIR/gopi-server.packages.all.amd64"
        ;;
    nvidia)
        PKG_LIST_FILE="$PKG_GEN_DIR/gopi-nvidia.packages.all.amd64"
        ;;
    desktop|*)
        PKG_LIST_FILE="$PKG_GEN_DIR/gopi-desktop.packages.all.amd64"
        if [ ! -s "$PKG_LIST_FILE" ]; then
            PKG_LIST_FILE="$PKG_GEN_DIR/gopi.packages.all.amd64"
        fi
        ;;
esac
if [ ! -s "$PKG_LIST_FILE" ]; then
    echo "ERROR: Generated package list not found or empty: $PKG_LIST_FILE" >&2
    exit 1
fi
mkdir -p "$OS/airootfs/root"
cp -f "$PKG_LIST_FILE" "$OS/airootfs/root/$(basename "$PKG_LIST_FILE")"

echo "==> Staging GopiOS source files into live rootfs staging directory..."
GOPIOS_SRC="$SCRIPT_DIR/gopios/src"
mkdir -p "$OS/airootfs/root/gopios_src" "$OS/airootfs/root/src"
rsync -a "$GOPIOS_SRC/" "$OS/airootfs/root/gopios_src/"
rsync -a "$GOPIOS_SRC/" "$OS/airootfs/root/src/"

# Stage GopiOS documentation from single source of truth ($SCRIPT_DIR/docs/)
if [ -d "$SCRIPT_DIR/docs" ]; then
    echo "==> Staging GopiOS documentation from $SCRIPT_DIR/docs..."
    for stage_root in "$OS/airootfs/root/gopios_src" "$OS/airootfs/root/src"; do
        mkdir -p "$stage_root/usr/share/doc/gopios" "$stage_root/opt/osDocs" "$stage_root/etc/skel/Documents/osDocs"
        rsync -a --delete "$SCRIPT_DIR/docs/" "$stage_root/usr/share/doc/gopios/"
        if [ -f "$SCRIPT_DIR/docs/gpg-info.md" ]; then
            cp -f "$SCRIPT_DIR/docs/gpg-info.md" "$stage_root/opt/gpg-info.md"
            cp -f "$SCRIPT_DIR/docs/gpg-info.md" "$stage_root/opt/osDocs/gpg-info.md"
            cp -f "$SCRIPT_DIR/docs/gpg-info.md" "$stage_root/etc/skel/Documents/osDocs/gpg-info.md"
        fi
        if [ -f "$SCRIPT_DIR/docs/shortcuts.md" ]; then
            cp -f "$SCRIPT_DIR/docs/shortcuts.md" "$stage_root/opt/osDocs/shortcuts.md"
            cp -f "$SCRIPT_DIR/docs/shortcuts.md" "$stage_root/etc/skel/Documents/osDocs/shortcuts.md"
        fi
    done
fi
cp -f "$GOPIOS_SRC/root/setup-gopios.sh" "$OS/airootfs/root/setup-gopios.sh"
if [ -f "$GOPIOS_SRC/root/install.sh" ]; then
    cp -f "$GOPIOS_SRC/root/install.sh" "$OS/airootfs/root/install.sh"
    chmod 755 "$OS/airootfs/root/install.sh"
fi

# Ensure install-gopios and Install-GopiOS.desktop are explicitly staged
mkdir -p "$OS/airootfs/usr/local/bin" "$OS/airootfs/usr/bin" "$OS/airootfs/usr/share/applications" "$OS/airootfs/etc/skel/Desktop"
if [ -f "$GOPIOS_SRC/usr/local/bin/install-gopios" ]; then
    cp -f "$GOPIOS_SRC/usr/local/bin/install-gopios" "$OS/airootfs/usr/local/bin/install-gopios"
    cp -f "$GOPIOS_SRC/usr/local/bin/install-gopios" "$OS/airootfs/usr/bin/install-gopios"
    chmod 755 "$OS/airootfs/usr/local/bin/install-gopios" "$OS/airootfs/usr/bin/install-gopios"
fi
if [ -f "$GOPIOS_SRC/etc/skel/Desktop/Install-GopiOS.desktop" ]; then
    cp -f "$GOPIOS_SRC/etc/skel/Desktop/Install-GopiOS.desktop" "$OS/airootfs/etc/skel/Desktop/Install-GopiOS.desktop"
    cp -f "$GOPIOS_SRC/etc/skel/Desktop/Install-GopiOS.desktop" "$OS/airootfs/usr/share/applications/Install-GopiOS.desktop"
fi

# Stage live installer autorun wrappers and autostart launchers
mkdir -p "$OS/airootfs/etc/xdg/autostart" "$OS/airootfs/etc/profile.d"
if [ -f "$GOPIOS_SRC/usr/local/bin/gopios-autorun-installer" ]; then
    cp -f "$GOPIOS_SRC/usr/local/bin/gopios-autorun-installer" "$OS/airootfs/usr/local/bin/gopios-autorun-installer"
    chmod 755 "$OS/airootfs/usr/local/bin/gopios-autorun-installer"
fi
if [ -f "$GOPIOS_SRC/etc/xdg/autostart/gopios-installer-autorun.desktop" ]; then
    cp -f "$GOPIOS_SRC/etc/xdg/autostart/gopios-installer-autorun.desktop" "$OS/airootfs/etc/xdg/autostart/gopios-installer-autorun.desktop"
    chmod 755 "$OS/airootfs/etc/xdg/autostart/gopios-installer-autorun.desktop"
fi
if [ -f "$GOPIOS_SRC/etc/profile.d/gopios-autorun.sh" ]; then
    cp -f "$GOPIOS_SRC/etc/profile.d/gopios-autorun.sh" "$OS/airootfs/etc/profile.d/gopios-autorun.sh"
    chmod 755 "$OS/airootfs/etc/profile.d/gopios-autorun.sh"
fi
if [ -f "$GOPIOS_SRC/usr/local/bin/windows-installer" ]; then
    cp -f "$GOPIOS_SRC/usr/local/bin/windows-installer" "$OS/airootfs/usr/local/bin/windows-installer"
    cp -f "$GOPIOS_SRC/usr/local/bin/windows-installer" "$OS/airootfs/usr/bin/windows-installer"
    chmod 755 "$OS/airootfs/usr/local/bin/windows-installer" "$OS/airootfs/usr/bin/windows-installer"
fi
if [ -f "$GOPIOS_SRC/usr/share/applications/Windows-Installer.desktop" ]; then
    cp -f "$GOPIOS_SRC/usr/share/applications/Windows-Installer.desktop" "$OS/airootfs/usr/share/applications/Windows-Installer.desktop"
fi
if [ -f "$GOPIOS_SRC/usr/local/bin/android-installer" ]; then
    cp -f "$GOPIOS_SRC/usr/local/bin/android-installer" "$OS/airootfs/usr/local/bin/android-installer"
    cp -f "$GOPIOS_SRC/usr/local/bin/android-installer" "$OS/airootfs/usr/bin/android-installer"
    chmod 755 "$OS/airootfs/usr/local/bin/android-installer" "$OS/airootfs/usr/bin/android-installer"
fi
if [ -f "$GOPIOS_SRC/usr/share/applications/Android-Installer.desktop" ]; then
    cp -f "$GOPIOS_SRC/usr/share/applications/Android-Installer.desktop" "$OS/airootfs/usr/share/applications/Android-Installer.desktop"
fi
# Stage hyprland-share-picker in gopios_src (overlaid post-pacstrap in customize_airootfs.sh)
# and root/src (overlaid on target disk in install.sh), ensuring mode 755
# and ensure it is NOT pre-copied into airootfs/usr to prevent pacstrap file conflicts with xdg-desktop-portal-hyprland
mkdir -p "$OS/airootfs/root/gopios_src/usr/bin" "$OS/airootfs/root/src/usr/bin"
if [ -f "$GOPIOS_SRC/usr/bin/hyprland-share-picker" ]; then
    chmod 755 "$GOPIOS_SRC/usr/bin/hyprland-share-picker"
    cp -f "$GOPIOS_SRC/usr/bin/hyprland-share-picker" "$OS/airootfs/root/gopios_src/usr/bin/hyprland-share-picker"
    cp -f "$GOPIOS_SRC/usr/bin/hyprland-share-picker" "$OS/airootfs/root/src/usr/bin/hyprland-share-picker"
    chmod 755 "$OS/airootfs/root/gopios_src/usr/bin/hyprland-share-picker" "$OS/airootfs/root/src/usr/bin/hyprland-share-picker"
fi
rm -f "$OS/airootfs/usr/bin/hyprland-share-picker"
rm -f "$OS/airootfs/usr/bin/kwrite" "$OS/airootfs/usr/share/applications/org.kde.kwrite.desktop" "$OS/airootfs/usr/share/applications/kwrite.desktop"

# Check standalone ../dag repo first (with legacy ../packages/dag_packages/dag fallbacks)
DAG_DIR="$SCRIPT_DIR/../dag"
[ -d "$DAG_DIR" ] || DAG_DIR="$SCRIPT_DIR/../packages/dag_packages/dag"
[ -d "$DAG_DIR" ] || DAG_DIR="$SCRIPT_DIR/dag_packages/dag"
if [ -d "$DAG_DIR" ]; then
    echo "==> Found $DAG_DIR: building and integrating DAG binary and assets..."
    if [ ! -f "$DAG_DIR/bin/dag" ] || [ "$DAG_DIR/main.go" -nt "$DAG_DIR/bin/dag" ] || { [ -f "$DAG_DIR/pkg_install.go" ] && [ "$DAG_DIR/pkg_install.go" -nt "$DAG_DIR/bin/dag" ]; }; then
        GO_CMD="go"
        if ! command -v go &>/dev/null; then
            for candidate in "$HOME/.nix-profile/bin/go" /home/*/.nix-profile/bin/go /nix/var/nix/profiles/default/bin/go; do
                if [ -x "$candidate" ]; then
                    GO_CMD="$candidate"
                    break
                fi
            done
        fi
        if command -v "$GO_CMD" &>/dev/null || [ -x "$GO_CMD" ]; then
            echo "    Compiling DAG binary with Go..."
            (cd "$DAG_DIR" && "$GO_CMD" build -ldflags="-s -w" -o bin/dag .)
        elif [ -f "$DAG_DIR/bin/dag" ]; then
            echo "    Go compiler not found; using existing prebuilt $DAG_DIR/bin/dag"
        else
            echo "ERROR: Go compiler not found and $DAG_DIR/bin/dag does not exist." >&2
            exit 1
        fi
    fi
    mkdir -p "$OS/airootfs/root/gopios_src/usr/local/bin" "$OS/airootfs/root/gopios_src/usr/bin" "$OS/airootfs/root/gopios_src/usr/share/applications" "$OS/airootfs/root/gopios_src/usr/share/pixmaps"
    cp -f "$DAG_DIR/bin/dag" "$OS/airootfs/root/gopios_src/usr/bin/dag"
    chmod 755 "$OS/airootfs/root/gopios_src/usr/bin/dag"
    ln -sf /usr/bin/dag "$OS/airootfs/root/gopios_src/usr/local/bin/dag"
    # Ensure dag is not pre-copied into airootfs/usr to prevent pacstrap file conflicts with the dag pacman package
    rm -f "$OS/airootfs/usr/bin/dag" "$OS/airootfs/usr/local/bin/dag"
    cp -f "$DAG_DIR/assets/dag.desktop" "$OS/airootfs/root/gopios_src/usr/share/applications/dag.desktop"
    cp -f "$DAG_DIR/assets/dag.png" "$OS/airootfs/root/gopios_src/usr/share/pixmaps/dag.png"
    for sz in 32x32 48x48 64x64 128x128 256x256 512x512; do
        mkdir -p "$OS/airootfs/root/gopios_src/usr/share/icons/hicolor/$sz/apps"
        cp -f "$DAG_DIR/assets/dag.png" "$OS/airootfs/root/gopios_src/usr/share/icons/hicolor/$sz/apps/dag.png"
    done
    
    # Also keep local gopios/src in sync (single binary in /usr/bin/dag, symlink in /usr/local/bin/dag)
    mkdir -p "$GOPIOS_SRC/usr/local/bin" "$GOPIOS_SRC/usr/bin" "$GOPIOS_SRC/usr/share/applications" "$GOPIOS_SRC/usr/share/pixmaps"
    cp -f "$DAG_DIR/bin/dag" "$GOPIOS_SRC/usr/bin/dag"
    chmod 755 "$GOPIOS_SRC/usr/bin/dag"
    ln -sf /usr/bin/dag "$GOPIOS_SRC/usr/local/bin/dag"
    cp -f "$DAG_DIR/assets/dag.desktop" "$GOPIOS_SRC/usr/share/applications/dag.desktop"
    cp -f "$DAG_DIR/assets/dag.png" "$GOPIOS_SRC/usr/share/pixmaps/dag.png"
    for sz in 32x32 48x48 64x64 128x128 256x256 512x512; do
        mkdir -p "$GOPIOS_SRC/usr/share/icons/hicolor/$sz/apps"
        cp -f "$DAG_DIR/assets/dag.png" "$GOPIOS_SRC/usr/share/icons/hicolor/$sz/apps/dag.png"
    done
fi

# Bundle AppImages into live rootfs /opt/appimages if enabled
BUNDLE_APPIMAGES="${BUNDLE_APPIMAGES:-0}"
if [ "$EDITION" != "server" ]; then
    mkdir -p "$OS/airootfs/root/gopios_src/opt/appimages"
    chmod 1777 "$OS/airootfs/root/gopios_src/opt/appimages"
fi
if [ "$BUNDLE_APPIMAGES" = "1" ] && [ -d "$SCRIPT_DIR/../appimages" ] && [ "$EDITION" != "server" ]; then
    echo "==> Bundling AppImages into staging /opt/appimages..."
    for app in "$SCRIPT_DIR/../appimages/"*.AppImage; do
        [ -f "$app" ] || continue
        app_basename="$(basename "$app")"
        if [ "$app_basename" = "OnlyoOffice.AppImage" ]; then
            cp -p "$app" "$OS/airootfs/root/gopios_src/opt/appimages/OnlyOffice.AppImage"
            chmod +x "$OS/airootfs/root/gopios_src/opt/appimages/OnlyOffice.AppImage"
        else
            cp -p "$app" "$OS/airootfs/root/gopios_src/opt/appimages/$app_basename"
            chmod +x "$OS/airootfs/root/gopios_src/opt/appimages/$app_basename"
        fi
    done
fi

# Essential bootloader and live installer tools to merge into mkarchiso package list
ISO_CORE_PKGS=(
    "arch-install-scripts"
    "dosfstools"
    "e2fsprogs"
    "parted"
    "squashfs-tools"
    "mkinitcpio-archiso"
    "memtest86+-efi"
    "edk2-shell"
    "dialog"
    "plymouth"
    "ntfs-3g"
    "libxcrypt-compat"
)

# Desktop/graphical live tools (restricted to non-server editions to prevent Qt6/Mesa bloat on headless server)
if [ "$EDITION" != "server" ]; then
    ISO_CORE_PKGS+=(
        "breeze-plymouth"
        "polkit-kde-agent"
        "lib32-libxcrypt-compat"
        "vulkan-radeon"
        "lib32-vulkan-radeon"
    )
fi

if [ "$EDITION" = "desktop" ] || [ "$EDITION" = "nvidia" ]; then
    ISO_CORE_PKGS+=("kdialog")
fi

# Configure edition-specific drivers, kernel modules, and bootloader options
if [ "$EDITION" = "nvidia" ]; then
    echo "==> Configuring NVIDIA proprietary driver stack for $EDITION edition..."
    ISO_CORE_PKGS+=(
        "dkms"
        "nvidia-580xx-dkms"
        "nvidia-580xx-utils"
    )
    # Enable NVIDIA modules in live initramfs
    sed -i 's/^MODULES=.*/MODULES=(nvidia nvidia_modeset nvidia_uvm nvidia_drm nouveau loop exfat ntfs3)/' "$OS/airootfs/etc/mkinitcpio.conf.d/archiso.conf"
    # Inject DRM modesetting parameters into bootloader entries
    for entry in "$OS/efiboot/loader/entries/gopios.conf" "$OS/loader/entries/gopios.conf" "$OS/grub/loopback.cfg"; do
        if [ -f "$entry" ] && ! grep -q "nvidia_drm.modeset=1" "$entry"; then
            sed -i 's/options /options nvidia_drm.modeset=1 nvidia_drm.fbdev=1 /' "$entry" 2>/dev/null || true
            sed -i 's/linux \/gopios\/boot\/x86_64\/vmlinuz-linux-cachyos-lts /linux \/gopios\/boot\/x86_64\/vmlinuz-linux-cachyos-lts nvidia_drm.modeset=1 nvidia_drm.fbdev=1 /' "$entry" 2>/dev/null || true
        fi
    done
else
    echo "==> Configuring standard open-source drivers for $EDITION edition..."
    sed -i 's/^MODULES=.*/MODULES=(loop exfat ntfs3)/' "$OS/airootfs/etc/mkinitcpio.conf.d/archiso.conf"
    for entry in "$OS/efiboot/loader/entries/gopios.conf" "$OS/loader/entries/gopios.conf" "$OS/grub/loopback.cfg"; do
        if [ -f "$entry" ]; then
            sed -i 's/nvidia_drm.modeset=1 nvidia_drm.fbdev=1 //g' "$entry" 2>/dev/null || true
        fi
    done
fi

echo "==> Assembling packages for unified $EDITION image..."
{
    if [ "$EDITION" = "desktop" ]; then
        grep -v "^#" "$PKG_LIST_FILE" | grep -v "^$" | grep -v "^nvidia-"
    else
        grep -v "^#" "$PKG_LIST_FILE" | grep -v "^$"
    fi
    printf '%s\n' "${ISO_CORE_PKGS[@]}"
} | sort -u > "$OS/packages.x86_64"

echo "    Total packages to be installed in unified live OS: $(wc -l < "$OS/packages.x86_64")"

# Detect kernel package installed and ensure bootloader entries match
KERNEL_NAME="linux-cachyos-lts"
if grep -q "^linux-cachyos-lts$" "$OS/packages.x86_64"; then
    KERNEL_NAME="linux-cachyos-lts"
elif grep -q "^linux-lts$" "$OS/packages.x86_64"; then
    KERNEL_NAME="linux-lts"
elif grep -q "^linux-zen$" "$OS/packages.x86_64"; then
    KERNEL_NAME="linux-zen"
elif grep -q "^linux$" "$OS/packages.x86_64"; then
    KERNEL_NAME="linux"
fi

for entry in "$OS/efiboot/loader/entries/gopios.conf" "$OS/loader/entries/gopios.conf" "$OS/grub/loopback.cfg"; do
    if [ -f "$entry" ]; then
        sed -i -E "s/vmlinuz-linux-[a-z0-9_-]+/vmlinuz-${KERNEL_NAME}/g; s/vmlinuz-linux([[:space:]])/vmlinuz-${KERNEL_NAME}\1/g" "$entry" 2>/dev/null || true
        sed -i -E "s/initramfs-linux-[a-z0-9_-]+\.img/initramfs-${KERNEL_NAME}.img/g; s/initramfs-linux\.img/initramfs-${KERNEL_NAME}.img/g" "$entry" 2>/dev/null || true
    fi
done

# Ensure 0 boot delay for immediate direct boot on ISO
for lconf in "$OS/efiboot/loader/loader.conf" "$OS/loader/loader.conf"; do
    if [ -f "$lconf" ]; then
        sed -i 's/^timeout .*/timeout 0/' "$lconf" 2>/dev/null || true
    fi
done
if [ -f "$OS/grub/loopback.cfg" ]; then
    sed -i 's/^timeout=.*/timeout=0/' "$OS/grub/loopback.cfg" 2>/dev/null || true
    sed -i 's/^timeout_style=.*/timeout_style=hidden/' "$OS/grub/loopback.cfg" 2>/dev/null || true
fi

# Stamp edition in profiledef.sh, install.sh, setup-gopios.sh, and across all staging files
sed -i "s/iso_name=\"gopios[^\"]*\"/iso_name=\"gopios-${EDITION}\"/g" "$OS/profiledef.sh"
sed -i "s/iso_application=\"[^\"]*\"/iso_application=\"GopiOS ${EDITION} installer\"/g" "$OS/profiledef.sh"
sed -i "s/EDITION_PLACEHOLDER/${EDITION}/g" "$OS/airootfs/root/install.sh" 2>/dev/null || true
sed -i "s/EDITION_PLACEHOLDER/${EDITION}/g" "$OS/airootfs/root/setup-gopios.sh" 2>/dev/null || true
sed -i "s/EDITION_PLACEHOLDER/${EDITION}/g" "$OS/airootfs/root/gopios_src/root/install.sh" 2>/dev/null || true
sed -i "s/EDITION_PLACEHOLDER/${EDITION}/g" "$OS/airootfs/root/gopios_src/root/setup-gopios.sh" 2>/dev/null || true
sed -i "s/EDITION_PLACEHOLDER/${EDITION}/g" "$OS/airootfs/root/src/root/install.sh" 2>/dev/null || true
sed -i "s/EDITION_PLACEHOLDER/${EDITION}/g" "$OS/airootfs/root/src/root/setup-gopios.sh" 2>/dev/null || true
find "$OS" -type f -exec grep -l "EDITION_PLACEHOLDER" {} + 2>/dev/null | while read -r f; do
    sed -i "s/EDITION_PLACEHOLDER/${EDITION}/g" "$f" 2>/dev/null || true
done

sleep 1
echo "=========================================="
echo "==> Building unified $EDITION ISO using mkarchiso..."
echo "=========================================="
mkarchiso -v -r -w "$WORK" -o "$OUT_DIR" "$OS"

echo "=========================================="
echo " Build complete for GopiOS $EDITION ISO!"
echo " ISO location: $OUT_DIR"
LATEST_ISO=$(ls -t "$OUT_DIR"/gopios-${EDITION}-*.iso 2>/dev/null | head -1)
if [ -n "$LATEST_ISO" ]; then
    echo " ISO file:     $(basename "$LATEST_ISO")"
    echo " Total size:   $(du -sh "$LATEST_ISO" | cut -f1)"
fi
echo "=========================================="
