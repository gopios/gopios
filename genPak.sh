#!/bin/bash
set -e

trap 'echo "Exiting..."; exit 0' INT

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

TMP_BASE="${GOPIOS_TMP_DIR:-$(cd "$SCRIPT_DIR/.." && pwd)/tmp}"
CACHE_DIR="$TMP_BASE/package_cache"
PKG_GEN_DIR="$TMP_BASE/packages"
LOCAL_REPO="$TMP_BASE/local_repo"

# Migrate legacy ../package_cache into ../tmp/package_cache if present
LEGACY_CACHE_DIR="$(cd "$SCRIPT_DIR/.." && pwd)/package_cache"
if [ ! -d "$CACHE_DIR" ] && [ -d "$LEGACY_CACHE_DIR" ]; then
    mkdir -p "$TMP_BASE"
    mv "$LEGACY_CACHE_DIR" "$CACHE_DIR" 2>/dev/null || true
fi
mkdir -p "$CACHE_DIR" "$PKG_GEN_DIR" "$LOCAL_REPO"

# Parse edition and optional pacman configuration
TARGET_EDITION="all"
PACMAN_CONF_INPUT="$SCRIPT_DIR/gopios/src/opt/pacman-gopi.conf"

for arg in "$@"; do
    case "$arg" in
        desktop|server|nvidia|all)
            TARGET_EDITION="$arg"
            ;;
        *.conf)
            PACMAN_CONF_INPUT="$arg"
            ;;
        *)
            if [ -f "$arg" ]; then
                PACMAN_CONF_INPUT="$arg"
            fi
            ;;
    esac
done

echo "=========================================="
echo " Running genPak for Edition: $TARGET_EDITION"
echo "=========================================="

# Source package lists in gopios/
GOPIOS_DIR="$SCRIPT_DIR/gopios"
DESKTOP_INPUT="$GOPIOS_DIR/gopi-desktop.packages.amd64"
[ ! -f "$DESKTOP_INPUT" ] && DESKTOP_INPUT="$GOPIOS_DIR/gopi.packages.amd64"
NVIDIA_INPUT="$GOPIOS_DIR/gopi-nvidia.packages.amd64"
SERVER_INPUT="$GOPIOS_DIR/gopi-server.packages.amd64"

ISO_PACKAGES_INPUT="$SCRIPT_DIR/packages.x86_64"
BOOTSTRAP_PACKAGES_INPUT="$SCRIPT_DIR/fs/fsRoot/bootstrap_packages.x86_64"

# Target output files in ../tmp/packages (keeps repo clean of generated lists)
DESKTOP_OUTPUT="$PKG_GEN_DIR/gopi-desktop.packages.all.amd64"
NVIDIA_OUTPUT="$PKG_GEN_DIR/gopi-nvidia.packages.all.amd64"
SERVER_OUTPUT="$PKG_GEN_DIR/gopi-server.packages.all.amd64"

SUDO=""
if [ "$EUID" -ne 0 ]; then
    SUDO="sudo"
fi

TEMP_DIR=$(mktemp -d "$TMP_BASE/resolve.XXXXXX")
cleanup_genpak() {
    local rc=$?
    $SUDO rm -rf "$TEMP_DIR" 2>/dev/null || rm -rf "$TEMP_DIR" 2>/dev/null || true
    exit "$rc"
}
trap cleanup_genpak INT TERM EXIT

mkdir -p "$TEMP_DIR/var/lib/pacman"

if [ ! -f "$PACMAN_CONF_INPUT" ]; then
    echo "ERROR: Pacman configuration file '$PACMAN_CONF_INPUT' not found." >&2
    exit 1
fi

echo "==> Using pacman config: $PACMAN_CONF_INPUT"
# Derive temporary build pacman.conf from the single source of truth (pacman-gopi.conf):
#   - set CacheDir to project package_cache (+ fallback /var/cache/pacman/pkg/)
#   - set SigLevel/LocalFileSigLevel = Never for build/pacstrap environment
#   - prepend local file:// mirror fallback for each repo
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
' "$PACMAN_CONF_INPUT" > "$TEMP_DIR/pacman.conf"

# Ensure local repo mirror exists from local sync databases
for repo in core extra gopi_extra multilib; do
    mkdir -p "$LOCAL_REPO/$repo/os/x86_64"
    if [ -f "/var/lib/pacman/sync/$repo.db" ] && [ ! -e "$LOCAL_REPO/$repo/os/x86_64/$repo.db" ]; then
        ln -sf "/var/lib/pacman/sync/$repo.db" "$LOCAL_REPO/$repo/os/x86_64/$repo.db"
    fi
done

echo "==> Synchronizing repository databases..."
$SUDO pacman -r "$TEMP_DIR" --dbpath "$TEMP_DIR/var/lib/pacman" --config "$TEMP_DIR/pacman.conf" -Sy

resolve_packages() {
    local input_file="$1"
    local output_file="$2"
    local edition_name="$3"
    local temp_file="${output_file}.tmp.list"

    echo "==> Resolving package list from: $(basename "$input_file")"
    mkdir -p "$(dirname "$output_file")"
    > "$output_file"
    > "$temp_file"

    while IFS= read -r line || [ -n "$line" ]; do
        [[ -z "$line" || "$line" =~ ^[[:space:]]*# ]] && continue
        package=$(echo "$line" | sed 's/#.*//' | xargs)
        [ -z "$package" ] && continue

        # Filter out nvidia proprietary drivers from the desktop edition
        if [[ "$edition_name" == "desktop" ]] && [[ "$package" =~ ^nvidia- ]]; then
            continue
        fi

        if pacman -r "$TEMP_DIR" --dbpath "$TEMP_DIR/var/lib/pacman" --config "$TEMP_DIR/pacman.conf" -Sgq "$package" &>/dev/null; then
            echo "  Expanding group: $package"
            pacman -r "$TEMP_DIR" --dbpath "$TEMP_DIR/var/lib/pacman" --config "$TEMP_DIR/pacman.conf" -Sgq "$package" >> "$temp_file"
        else
            echo "$package" >> "$temp_file"
        fi
    done < "$input_file"

    # Clean, filter comments/blanks, and deduplicate
    if [[ "$edition_name" == "desktop" ]]; then
        grep -v "^#" "$temp_file" | grep -v "^$" | grep -v "^nvidia-" | sort -u > "$output_file"
    else
        grep -v "^#" "$temp_file" | grep -v "^$" | sort -u > "$output_file"
    fi
    rm -f "$temp_file"
    echo "  Total direct packages in $(basename "$output_file"): $(wc -l < "$output_file")"
}

RESOLVED_OUTPUTS=()

# Resolve Desktop packages
if [ "$TARGET_EDITION" = "desktop" ] || [ "$TARGET_EDITION" = "all" ]; then
    if [ -f "$DESKTOP_INPUT" ]; then
        resolve_packages "$DESKTOP_INPUT" "$DESKTOP_OUTPUT" "desktop"
        cp -f "$DESKTOP_OUTPUT" "$PKG_GEN_DIR/gopi.packages.all.amd64" 2>/dev/null || true
        RESOLVED_OUTPUTS+=("$DESKTOP_OUTPUT")
    fi
fi

# Resolve NVIDIA packages
if [ "$TARGET_EDITION" = "nvidia" ] || [ "$TARGET_EDITION" = "all" ]; then
    if [ -f "$NVIDIA_INPUT" ]; then
        resolve_packages "$NVIDIA_INPUT" "$NVIDIA_OUTPUT" "nvidia"
        RESOLVED_OUTPUTS+=("$NVIDIA_OUTPUT")
    fi
fi

# Resolve Server packages
if [ "$TARGET_EDITION" = "server" ] || [ "$TARGET_EDITION" = "all" ]; then
    if [ -f "$SERVER_INPUT" ]; then
        resolve_packages "$SERVER_INPUT" "$SERVER_OUTPUT" "server"
        RESOLVED_OUTPUTS+=("$SERVER_OUTPUT")
    fi
fi

# Combine all direct packages for target edition(s), iso installer environment, and bootstrap packages
mapfile -t ALL_PACKAGES < <(cat "${RESOLVED_OUTPUTS[@]}" "$ISO_PACKAGES_INPUT" "$BOOTSTRAP_PACKAGES_INPUT" 2>/dev/null | sed 's/#.*//' | sed 's/^[[:space:]]*//;s/[[:space:]]*$//' | grep -v '^$' | sort -u)

echo "==> Resolving all recursive dependencies for package cache..."
mapfile -t ALL_DEP_FILES < <(pacman -r "$TEMP_DIR" --dbpath "$TEMP_DIR/var/lib/pacman" --config "$TEMP_DIR/pacman.conf" -Sp --noconfirm "${ALL_PACKAGES[@]}" 2>/dev/null | sed 's|.*/||' | sort -u)
echo "==> Total unique packages (including all dependencies): ${#ALL_DEP_FILES[@]}"

echo "==> Cleaning any incomplete partial downloads (*.part)..."
rm -f "$CACHE_DIR"/*.part

echo "==> Pre-caching packages and dependencies into $CACHE_DIR..."
$SUDO pacman -r "$TEMP_DIR" --dbpath "$TEMP_DIR/var/lib/pacman" --config "$TEMP_DIR/pacman.conf" --cachedir "$CACHE_DIR" -Syw --noconfirm "${ALL_PACKAGES[@]}"

echo "=========================================="
echo "==> genPak complete!"
echo "    Total packages in cache ($CACHE_DIR): $(ls -1 "$CACHE_DIR"/*.pkg.tar.zst 2>/dev/null | wc -l)"
echo "    Total cache size: $(du -sh "$CACHE_DIR" | cut -f1)"
echo "=========================================="
