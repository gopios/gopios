#!/bin/bash

set -e

# Check if dialog is installed
if ! command -v dialog &> /dev/null; then
    echo "ERROR: dialog is not installed. Please install it first."
    exit 1
fi

# Check if running as root
if [ "$EUID" -ne 0 ]; then
    dialog --title "Error" --msgbox "Please run as root" 6 40
    exit 1
fi

cleanup_install() {
    local status=$?
    if [ "$status" -ne 0 ]; then
        umount -R /mnt 2>/dev/null || true
        cryptsetup close cryptroot 2>/dev/null || true
    fi
}
trap cleanup_install EXIT INT TERM

RANDOM_SECONDS=$((RANDOM % 60))

# Ensure UEFI efivarfs is mounted if booted via UEFI
if [ -d /sys/firmware/efi ]; then
    if [ ! -d /sys/firmware/efi/efivars ] || [ -z "$(ls -A /sys/firmware/efi/efivars 2>/dev/null)" ]; then
        mkdir -p /sys/firmware/efi/efivars
        mount -t efivarfs efivarfs /sys/firmware/efi/efivars 2>/dev/null || true
    fi
fi

# Ensure booted in UEFI mode (legacy BIOS dropped)
if [ ! -d /sys/firmware/efi ]; then
    dialog --title "UEFI Boot Required" --msgbox "ERROR: GopiOS requires UEFI boot mode.\n\nLegacy BIOS is not supported.\n\nIf using VirtualBox:\n1. Power off the VM\n2. Open Settings -> System -> Motherboard\n3. Check 'Enable EFI (special OSes only)'\n4. Start VM again." 14 60
    clear
    exit 1
fi
BOOT_MODE="UEFI"

EDITION="EDITION_PLACEHOLDER"
if [ "$EDITION" = "EDITION_PLACEHOLDER" ] || [ -z "$EDITION" ]; then
    if [ -f /etc/gopios-edition ]; then
        EDITION="$(tr -d '[:space:]' < /etc/gopios-edition)"
    fi
fi
if [ "$EDITION" = "EDITION_PLACEHOLDER" ] || [ -z "$EDITION" ]; then
    if command -v hyprland &>/dev/null && [ -f /usr/share/wayland-sessions/hyprland.desktop ] && [ ! -f /usr/share/wayland-sessions/plasma.desktop ]; then
        EDITION="hyprland"
    elif pacman -Q nvidia-utils &>/dev/null || pacman -Q nvidia-dkms &>/dev/null; then
        EDITION="nvidia"
    elif ! command -v Xorg &>/dev/null && ! command -v wayland-scanner &>/dev/null && [ ! -d /usr/share/xsessions ] && [ ! -d /usr/share/wayland-sessions ]; then
        EDITION="server"
    else
        EDITION="desktop"
    fi
fi
EDITION="${EDITION,,}"

case "$EDITION" in
    nvidia)   EDITION_DISPLAY="NVIDIA" ;;
    hyprland) EDITION_DISPLAY="Hyprland" ;;
    server)   EDITION_DISPLAY="Server" ;;
    desktop)  EDITION_DISPLAY="Desktop" ;;
    *)        EDITION_DISPLAY="${EDITION^}" ;;
esac

# Welcome screen
dialog --title "Gopi OS Installer" --msgbox "Gopi OS $EDITION_DISPLAY Installer (UEFI Mode)\n\nPress OK to continue..." 10 50

# List available drives (filter out zram swap disks)
mapfile -t DRIVES < <(lsblk -d -n -o NAME,SIZE,TYPE | grep disk | grep -v "^zram")

if [ ${#DRIVES[@]} -eq 0 ]; then
    dialog --title "Error" --msgbox "No drives found! Please ensure a virtual disk or hard drive is attached." 8 50
    exit 1
fi

# Prepare drive menu
DRIVE_MENU=()
for i in "${!DRIVES[@]}"; do
    DRIVE_MENU+=("$((i+1))" "${DRIVES[$i]}")
done

# Select drive
DRIVE_CHOICE=$(dialog --title "Drive Selection" --menu "Select installation drive:" 15 60 8 "${DRIVE_MENU[@]}" 3>&1 1>&2 2>&3)
if [ $? -ne 0 ]; then
    clear
    exit 1
fi

DRIVE_NAME=$(echo "${DRIVES[$((DRIVE_CHOICE-1))]}" | awk '{print $1}')
DRIVE="/dev/$DRIVE_NAME"

# Determine standard partition naming scheme for this drive
if [[ "$DRIVE" =~ [0-9]$ ]]; then
    PART1="${DRIVE}p1"
    PART2="${DRIVE}p2"
else
    PART1="${DRIVE}1"
    PART2="${DRIVE}2"
fi

# -------------------------------------------------------------
# Detect existing GopiOS installation on selected drive
# -------------------------------------------------------------
EXISTING_GOPI_ROOT=""
EXISTING_GOPI_BOOT=""
GOPI_DEDICATED_BOOT=""

# Scan all partitions on the selected drive
mapfile -t DRIVE_PARTS < <(lsblk -ln -o PATH,TYPE "$DRIVE" 2>/dev/null | awk '$2=="part"{print $1}')

for p in "${DRIVE_PARTS[@]}"; do
    p_lbl=$(lsblk -no LABEL "$p" 2>/dev/null || blkid -s LABEL -o value "$p" 2>/dev/null || true)
    p_plbl=$(lsblk -no PARTLABEL "$p" 2>/dev/null || blkid -s PARTLABEL -o value "$p" 2>/dev/null || true)
    p_fstype=$(lsblk -no FSTYPE "$p" 2>/dev/null || blkid -s TYPE -o value "$p" 2>/dev/null || true)
    p_ptype=$(lsblk -no PARTTYPE "$p" 2>/dev/null || true)

    # Detect GopiOS root partition by label
    if [ "$p_fstype" = "ext4" ] || [ "$p_fstype" = "btrfs" ] || [ "$p_fstype" = "xfs" ]; then
        if [[ "$p_lbl" =~ ^[Gg][Oo][Pp][Ii] ]] || [[ "$p_plbl" =~ ^[Gg][Oo][Pp][Ii] ]]; then
            EXISTING_GOPI_ROOT="$p"
        fi
    fi

    # Detect EFI System Partition (ESP) - prioritize GopiOS dedicated EFI partition
    if [ "$p_fstype" = "vfat" ]; then
        if [[ "$p_lbl" =~ ^[Gg][Oo][Pp][Ii] ]] || [[ "$p_plbl" =~ ^[Gg][Oo][Pp][Ii] ]]; then
            EXISTING_GOPI_BOOT="$p"
            GOPI_DEDICATED_BOOT=1
        elif [ -z "$GOPI_DEDICATED_BOOT" ]; then
            if [ "$p_ptype" = "c12a7328-f81f-11d2-ba4b-00a0c93ec93b" ] || [[ "$p_plbl" =~ (ESP|EFI|boot|BOOT) ]] || [[ "$p_lbl" =~ (ESP|EFI|BOOT) ]]; then
                EXISTING_GOPI_BOOT="$p"
            elif [ -z "$EXISTING_GOPI_BOOT" ]; then
                EXISTING_GOPI_BOOT="$p"
            fi
        fi
    fi
done

# -------------------------------------------------------------
# Detect contiguous free space on selected drive
# -------------------------------------------------------------
LARGEST_FREE_BYTES=0
LARGEST_FREE_START=""
LARGEST_FREE_END=""
LARGEST_FREE_GB=""
FREE_SPACE_FOUND="no"

PARTED_FREE_RAW=$(parted -m -s "$DRIVE" unit B print free 2>/dev/null || true)
PTABLE=$(echo "$PARTED_FREE_RAW" | grep -E "^/dev/|^$DRIVE" | cut -d: -f6 | head -n 1 || true)

if echo "$PARTED_FREE_RAW" | grep -q ":free;"; then
    while IFS=: read -r _f_num _f_start _f_end _f_size _f_fstype _f_flags; do
        sz_b="${_f_size%B}"
        sz_b="${sz_b%;}"
        st_b="${_f_start%B}"
        en_b="${_f_end%B}"
        en_b="${en_b%;}"

        if [ -n "$sz_b" ] && [ "$sz_b" -gt "$LARGEST_FREE_BYTES" ] 2>/dev/null; then
            LARGEST_FREE_BYTES="$sz_b"
            LARGEST_FREE_START="$st_b"
            LARGEST_FREE_END="$en_b"
        fi
    done < <(echo "$PARTED_FREE_RAW" | grep -E ':[0-9]+B:[0-9]+B:[0-9]+B:free;')

    # 30G threshold (30,000,000,000 bytes)
    if [ "$LARGEST_FREE_BYTES" -ge 30000000000 ] 2>/dev/null; then
        FREE_SPACE_FOUND="yes"
        LARGEST_FREE_GB=$(awk "BEGIN {printf \"%.1f\", $LARGEST_FREE_BYTES / (1024*1024*1024)}")
    fi
fi

INSTALL_MODE="full"
INSTALL_MENU=()

if [ -n "$EXISTING_GOPI_ROOT" ] && [ -n "$EXISTING_GOPI_BOOT" ]; then
    INSTALL_MENU+=("1" "Reinstall (format and reuse existing GopiOS partition)")
fi

if [ "$FREE_SPACE_FOUND" = "yes" ]; then
    INSTALL_MENU+=("2" "Install into free space (${LARGEST_FREE_GB} GB available)")
fi

INSTALL_MENU+=("3" "Use the full drive (erase all partitions)")

# If existing GopiOS OR free space >= 30G is detected, display installation menu
if [ -n "$EXISTING_GOPI_ROOT" ] || [ "$FREE_SPACE_FOUND" = "yes" ]; then
    DETECT_TEXT="Selected installation drive: $DRIVE\n\n"
    if [ -n "$EXISTING_GOPI_ROOT" ]; then
        ROOT_SZ=$(lsblk -no SIZE "$EXISTING_GOPI_ROOT" 2>/dev/null || echo "")
        BOOT_SZ=$(lsblk -no SIZE "$EXISTING_GOPI_BOOT" 2>/dev/null || echo "")
        DETECT_TEXT+="  • Existing GopiOS root: $EXISTING_GOPI_ROOT ${ROOT_SZ:+(size: $ROOT_SZ)}\n"
        [ -n "$EXISTING_GOPI_BOOT" ] && DETECT_TEXT+="  • Existing EFI boot:   $EXISTING_GOPI_BOOT ${BOOT_SZ:+(size: $BOOT_SZ)}\n"
    fi
    if [ "$FREE_SPACE_FOUND" = "yes" ]; then
        DETECT_TEXT+="  • Available free space: ${LARGEST_FREE_GB} GB (unallocated)\n"
    fi
    DETECT_TEXT+="\nPlease choose an installation method:"

    MENU_COUNT=$(( ${#INSTALL_MENU[@]} / 2 ))
    MENU_HEIGHT=$(( 14 + MENU_COUNT * 2 ))

    INSTALL_CHOICE=$(dialog --title "Installation Method" --menu "$DETECT_TEXT" $MENU_HEIGHT 68 $MENU_COUNT \
        "${INSTALL_MENU[@]}" \
        3>&1 1>&2 2>&3)

    if [ $? -ne 0 ]; then
        clear
        exit 1
    fi

    case "$INSTALL_CHOICE" in
        "1")
            INSTALL_MODE="partition"
            ;;
        "2")
            INSTALL_MODE="freespace"
            ;;
        *)
            INSTALL_MODE="full"
            ;;
    esac
fi

if [ "$INSTALL_MODE" = "partition" ]; then
    if [ -z "$EXISTING_GOPI_ROOT" ] || [ -z "$EXISTING_GOPI_BOOT" ]; then
        dialog --title "Error" --msgbox "Cannot reinstall: Missing valid GopiOS root partition or EFI partition on $DRIVE." 7 60
        clear
        exit 1
    fi
    TARGET_ROOT="$EXISTING_GOPI_ROOT"
    TARGET_BOOT="$EXISTING_GOPI_BOOT"
elif [ "$INSTALL_MODE" = "freespace" ]; then
    TARGET_ROOT=""
    TARGET_BOOT=""
else
    TARGET_ROOT="$PART2"
    TARGET_BOOT="$PART1"
fi


# Get hostname
while true; do
    HOSTNAME=$(dialog --title "System Name" --inputbox "Give a name to your System:" 8 50 "gopios" 3>&1 1>&2 2>&3)
    if [ $? -ne 0 ]; then
        clear
        exit 1
    fi
    if [ -n "$HOSTNAME" ]; then
        break
    else
        dialog --title "Error" --msgbox "Hostname cannot be empty." 6 40
    fi
done

# Get username
while true; do
    USERNAME=$(dialog --title "Username" --inputbox "Enter username:" 8 50 3>&1 1>&2 2>&3)
    if [ $? -ne 0 ]; then
        clear
        exit 1
    fi
    if [ -n "$USERNAME" ]; then
        break
    else
        dialog --title "Error" --msgbox "Username cannot be empty." 6 40
    fi
done

# Get user password
while true; do
    PASSWORD=$(dialog --title "Password" --insecure --passwordbox "Enter password: \n\n Remember this password will be used for root and your user account" 8 50 3>&1 1>&2 2>&3)
    if [ $? -ne 0 ]; then
        clear
        exit 1
    fi
    
    PASSWORD2=$(dialog --title "Password" --insecure --passwordbox "Confirm password:" 8 50 3>&1 1>&2 2>&3)
    if [ $? -ne 0 ]; then
        clear
        exit 1
    fi
    
    if [ "$PASSWORD" = "$PASSWORD2" ]; then
        if [ -n "$PASSWORD" ]; then
            break
        else
            dialog --title "Error" --msgbox "Password cannot be empty." 6 40
        fi
    else
        dialog --title "Error" --msgbox "Passwords do not match. Try again." 6 40
    fi
done

# -------------------------------------------------------------
# Root Filesystem Selection
# -------------------------------------------------------------
FS_TYPE=$(dialog --title "Filesystem Selection" --menu \
"Choose root filesystem type:\n\n• ext4:  Rock-solid standard Linux filesystem (Recommended)\n• btrfs: Modern CoW, subvolumes, snapshots & zstd compression\n• xfs:   High-performance 64-bit journaling" 14 68 3 \
    "ext4"  "Ext4  (Standard, recommended for most users)" \
    "btrfs" "Btrfs (Snapshots, subvolumes, zstd compression)" \
    "xfs"   "XFS   (High performance enterprise filesystem)" \
    3>&1 1>&2 2>&3)

if [ $? -ne 0 ]; then
    clear
    exit 1
fi
FS_TYPE="${FS_TYPE:-ext4}"

# -------------------------------------------------------------
# Timezone Selection
# -------------------------------------------------------------
TIMEZONE=$(dialog --title "Timezone Selection" --menu \
"Choose your system timezone (you can also enter a custom IANA timezone):" 18 68 9 \
    "UTC"                 "Coordinated Universal Time (UTC)" \
    "Asia/Kolkata"        "India Standard Time (Asia/Kolkata)" \
    "America/New_York"    "US Eastern (America/New_York)" \
    "America/Los_Angeles" "US Pacific (America/Los_Angeles)" \
    "Europe/London"       "UK (Europe/London)" \
    "Europe/Berlin"       "Central Europe (Europe/Berlin)" \
    "Asia/Tokyo"          "Japan (Asia/Tokyo)" \
    "Australia/Sydney"    "Australia Eastern (Australia/Sydney)" \
    "Custom"              "Enter a custom timezone (e.g. Asia/Singapore)" \
    3>&1 1>&2 2>&3) || TIMEZONE="UTC"

if [ "$TIMEZONE" = "Custom" ]; then
    CUSTOM_TZ=$(dialog --title "Custom Timezone" --inputbox "Enter IANA timezone (e.g. Asia/Kolkata, Europe/Paris):" 8 58 "UTC" 3>&1 1>&2 2>&3) || CUSTOM_TZ="UTC"
    if [ -n "$CUSTOM_TZ" ] && [ -f "/usr/share/zoneinfo/$CUSTOM_TZ" ]; then
        TIMEZONE="$CUSTOM_TZ"
    else
        TIMEZONE="UTC"
    fi
fi
TIMEZONE="${TIMEZONE:-UTC}"

# -------------------------------------------------------------
# Disk Encryption (LUKS) Option
# -------------------------------------------------------------
USE_ENCRYPTION="no"
ENCRYPT_PASSWORD=""

if dialog --defaultno --title "Disk Encryption (LUKS)" --yesno \
"Would you like to encrypt your GopiOS installation drive with LUKS?\n\nThis protects all personal data, files, and installed programs if your drive or laptop is lost or stolen.\n\nYou will enter a passphrase every time your system powers on.\n\nEnable disk encryption?" 14 65; then
    USE_ENCRYPTION="yes"
    
    # Ask whether to reuse user password or provide dedicated encryption passphrase
    if dialog --title "Encryption Passphrase" --yesno \
"Do you want to use your account password for disk encryption as well?\n\nChoose 'Yes' to reuse your account password.\nChoose 'No' to enter a different passphrase." 11 55; then
        ENCRYPT_PASSWORD="$PASSWORD"
    else
        while true; do
            ENCRYPT_PASSWORD=$(dialog --title "Disk Encryption Passphrase" --insecure --passwordbox \
"Enter Disk Encryption Passphrase:\n\n(This will be required on boot to unlock your drive)" 9 55 3>&1 1>&2 2>&3)
            if [ $? -ne 0 ]; then
                clear
                exit 1
            fi
            
            ENCRYPT_PASSWORD2=$(dialog --title "Confirm Passphrase" --insecure --passwordbox \
"Confirm Disk Encryption Passphrase:" 8 55 3>&1 1>&2 2>&3)
            if [ $? -ne 0 ]; then
                clear
                exit 1
            fi
            
            if [ "$ENCRYPT_PASSWORD" = "$ENCRYPT_PASSWORD2" ]; then
                if [ -n "$ENCRYPT_PASSWORD" ]; then
                    break
                else
                    dialog --title "Error" --msgbox "Passphrase cannot be empty." 6 40
                fi
            else
                dialog --title "Error" --msgbox "Passphrases do not match. Try again." 6 40
            fi
        done
    fi
fi

# Confirmation
CONFIRM_TEXT="Ready to install Gopi OS\n\nTarget Drive:    $DRIVE\n"
if [ "$INSTALL_MODE" = "partition" ]; then
    IS_SHARED_ESP="no"
    mkdir -p /tmp/check_esp_preview
    if mount -t vfat "$TARGET_BOOT" /tmp/check_esp_preview 2>/dev/null; then
        if [ -d /tmp/check_esp_preview/EFI/Microsoft ] || [ -f /tmp/check_esp_preview/EFI/Microsoft/Boot/bootmgfw.efi ]; then
            IS_SHARED_ESP="yes"
        fi
        umount /tmp/check_esp_preview 2>/dev/null || true
    fi
    rm -rf /tmp/check_esp_preview

    if [ "$IS_SHARED_ESP" = "yes" ]; then
        CONFIRM_TEXT+="Install Mode:    Reuse existing partition (Reinstall)\nRoot Partition:  $TARGET_ROOT (will be formatted)\nEFI Partition:   $TARGET_BOOT (GopiOS files updated, Windows preserved)\n"
    else
        CONFIRM_TEXT+="Install Mode:    Reuse existing partition (Reinstall)\nRoot Partition:  $TARGET_ROOT (will be formatted)\nEFI Partition:   $TARGET_BOOT (will be formatted)\n"
    fi
    CONFIRM_TEXT+="Filesystem:      $FS_TYPE\n"
    CONFIRM_TEXT+="Disk Encryption: $([ "$USE_ENCRYPTION" = "yes" ] && echo "Enabled (LUKS2)" || echo "Disabled")\n"
    CONFIRM_TEXT+="Hostname:        $HOSTNAME\nUsername:        $USERNAME\nBoot Mode:       $BOOT_MODE\n\n"
    if [ "$IS_SHARED_ESP" = "yes" ]; then
        CONFIRM_TEXT+="WARNING: All data on $TARGET_ROOT will be formatted!\nExisting Windows bootloader on $TARGET_BOOT and other partitions will be preserved.\n\nProceed with installation?"
    else
        CONFIRM_TEXT+="WARNING: All data on $TARGET_ROOT and $TARGET_BOOT will be formatted!\nExisting partition table and other partitions will be preserved.\n\nProceed with installation?"
    fi
    CONFIRM_HEIGHT=20
elif [ "$INSTALL_MODE" = "freespace" ]; then
    CONFIRM_TEXT+="Install Mode:    Install into free space\nFree Space:      ${LARGEST_FREE_GB} GB unallocated\nNew Partitions:  700M EFI (gopi-efi) + Root (gopios)\n"
    CONFIRM_TEXT+="Filesystem:      $FS_TYPE\n"
    CONFIRM_TEXT+="Disk Encryption: $([ "$USE_ENCRYPTION" = "yes" ] && echo "Enabled (LUKS2)" || echo "Disabled")\n"
    CONFIRM_TEXT+="Hostname:        $HOSTNAME\nUsername:        $USERNAME\nBoot Mode:       $BOOT_MODE\n\n"
    CONFIRM_TEXT+="NOTE: Existing partitions and other OSes on $DRIVE will NOT be touched.\nOnly unallocated free space will be partitioned.\n\nProceed with installation?"
    CONFIRM_HEIGHT=20
else
    CONFIRM_TEXT+="Install Mode:    Full drive erase & repartition\n"
    CONFIRM_TEXT+="Filesystem:      $FS_TYPE\n"
    CONFIRM_TEXT+="Disk Encryption: $([ "$USE_ENCRYPTION" = "yes" ] && echo "Enabled (LUKS2)" || echo "Disabled")\n"
    CONFIRM_TEXT+="Hostname:        $HOSTNAME\nUsername:        $USERNAME\nBoot Mode:       $BOOT_MODE\n\n"
    CONFIRM_TEXT+="WARNING: All data on $DRIVE will be erased!\nAll partitions on $DRIVE will be wiped and recreated.\n\nProceed with installation?"
    CONFIRM_HEIGHT=19
fi

dialog --title "Confirm Installation" --yesno "$CONFIRM_TEXT" $CONFIRM_HEIGHT 68
if [ $? -ne 0 ]; then
    clear
    exit 1
fi

# Installation info
dialog --title "Installation Starting" --msgbox "GopiOS will now be installed directly to your disk.\n\nDirect image extraction typically completes in 1 to 2 minutes.\n\nPress OK to start installation..." 10 55

# Progress function
show_progress() {
    local percent=$1
    local message=$2
    echo "XXX"
    echo "$percent"
    echo "$message"
    echo "XXX"
}

# Start installation with progress dialog
(
    # Log detailed progress and errors to /tmp/install.log
    rm -f /tmp/install.log
    exec 2>>/tmp/install.log

    # Disable swap and unmount any active mounts on target drive or partitions
    swapoff -a 2>/dev/null || true
    grep -E "^${DRIVE}" /proc/mounts 2>/dev/null | awk '{print $2}' | sort -r | while read -r mnt; do
        umount -R "$mnt" 2>/dev/null || true
    done
    [ -n "$TARGET_ROOT" ] && umount -R "$TARGET_ROOT" 2>/dev/null || true
    [ -n "$TARGET_BOOT" ] && umount -R "$TARGET_BOOT" 2>/dev/null || true
    umount -R /mnt 2>/dev/null || true
    cryptsetup close cryptroot 2>/dev/null || true

    if [ "$INSTALL_MODE" = "full" ]; then
        # Wiping drive
        show_progress 0 "Wiping drive..."
        wipefs -af "$DRIVE" >>/tmp/install.log 2>&1 || true
        sgdisk --zap-all "$DRIVE" >>/tmp/install.log 2>&1 || true
        
        # Creating partitions (UEFI GPT standard)
        show_progress 5 "Creating GPT partitions..."
        parted -s "$DRIVE" mklabel gpt >>/tmp/install.log 2>&1
        parted -s "$DRIVE" mkpart "gopi-efi" fat32 1MiB 701MiB >>/tmp/install.log 2>&1
        parted -s "$DRIVE" set 1 esp on >>/tmp/install.log 2>&1
        parted -s "$DRIVE" mkpart "gopios" "$FS_TYPE" 701MiB 100% >>/tmp/install.log 2>&1
        
        partprobe "$DRIVE" 2>/dev/null || true
        udevadm settle 2>/dev/null || true
        sleep 2

        # Ensure kernel and devtmpfs have created partition device nodes
        for i in {1..10}; do
            [ -b "$PART1" ] && [ -b "$PART2" ] && break
            partprobe "$DRIVE" 2>/dev/null || true
            udevadm settle 2>/dev/null || true
            sleep 0.5
        done
        
        TARGET_BOOT="$PART1"
        TARGET_ROOT="$PART2"

        # Formatting EFI partition
        show_progress 10 "Formatting EFI partition ($TARGET_BOOT)..."
        mkfs.fat -F32 -n "gopi-efi" "$TARGET_BOOT" >>/tmp/install.log 2>&1
    elif [ "$INSTALL_MODE" = "freespace" ]; then
        show_progress 5 "Creating partitions in free space (${LARGEST_FREE_GB} GB)..."

        FREE_START_ALIGNED=$(( (LARGEST_FREE_START + 1048575) / 1048576 * 1048576 ))
        EFI_SIZE_B=734003200
        EFI_START_B=$FREE_START_ALIGNED
        EFI_END_B=$(( EFI_START_B + EFI_SIZE_B - 1 ))
        ROOT_START_B=$(( EFI_END_B + 1 ))
        ROOT_END_B=$LARGEST_FREE_END

        if [ "$PTABLE" = "gpt" ]; then
            parted -s "$DRIVE" mkpart "gopi-efi" fat32 "${EFI_START_B}B" "${EFI_END_B}B" >>/tmp/install.log 2>&1
            parted -s "$DRIVE" mkpart "gopios" "$FS_TYPE" "${ROOT_START_B}B" "${ROOT_END_B}B" >>/tmp/install.log 2>&1
        else
            parted -s "$DRIVE" mkpart primary fat32 "${EFI_START_B}B" "${EFI_END_B}B" >>/tmp/install.log 2>&1
            parted -s "$DRIVE" mkpart primary "$FS_TYPE" "${ROOT_START_B}B" "${ROOT_END_B}B" >>/tmp/install.log 2>&1
        fi

        partprobe "$DRIVE" 2>/dev/null || true
        udevadm settle 2>/dev/null || true
        sleep 1

        GP_EFI=""
        GP_ROOT=""
        for i in {1..15}; do
            GP_EFI=$(lsblk -ln -o PATH,PARTLABEL "$DRIVE" 2>/dev/null | awk '$2=="gopi-efi"{print $1}')
            GP_ROOT=$(lsblk -ln -o PATH,PARTLABEL "$DRIVE" 2>/dev/null | awk '$2=="gopios"{print $1}')
            [ -b "$GP_EFI" ] && [ -b "$GP_ROOT" ] && break
            partprobe "$DRIVE" 2>/dev/null || true
            udevadm settle 2>/dev/null || true
            sleep 0.5
        done

        if [ ! -b "$GP_EFI" ] || [ ! -b "$GP_ROOT" ]; then
            echo "Error: Failed to create or identify gopi-efi and gopios partitions on $DRIVE" >>/tmp/install.log
            show_progress 0 "Partitioning failed: partitions not found!"
            exit 1
        fi

        TARGET_BOOT="$GP_EFI"
        TARGET_ROOT="$GP_ROOT"

        NEW_BOOT_PARTN=$(lsblk -no PARTN "$TARGET_BOOT" 2>/dev/null || echo 1)
        parted -s "$DRIVE" set "$NEW_BOOT_PARTN" esp on >>/tmp/install.log 2>&1 || true

        show_progress 10 "Formatting EFI partition ($TARGET_BOOT)..."
        mkfs.fat -F32 -n "gopi-efi" "$TARGET_BOOT" >>/tmp/install.log 2>&1
    else
        # Reuse existing partition mode
        show_progress 5 "Preparing existing partitions..."
        
        # Prepare EFI partition for reinstall (preserve Windows/other OS if dual-booting)
        show_progress 10 "Preparing EFI partition ($TARGET_BOOT)..."
        mkdir -p /tmp/check_esp
        if mount -t vfat "$TARGET_BOOT" /tmp/check_esp 2>/dev/null; then
            if [ -d /tmp/check_esp/EFI/Microsoft ] || [ -f /tmp/check_esp/EFI/Microsoft/Boot/bootmgfw.efi ]; then
                echo "Preserving existing Windows/other EFI files on $TARGET_BOOT" >>/tmp/install.log
                rm -rf /tmp/check_esp/EFI/systemd /tmp/check_esp/loader/entries/gopios*.conf /tmp/check_esp/vmlinuz* /tmp/check_esp/initramfs* 2>/dev/null || true
                umount -R /tmp/check_esp 2>/dev/null || true
            else
                umount -R /tmp/check_esp 2>/dev/null || true
                mkfs.fat -F32 -n "gopi-efi" "$TARGET_BOOT" >>/tmp/install.log 2>&1
            fi
        else
            mkfs.fat -F32 -n "gopi-efi" "$TARGET_BOOT" >>/tmp/install.log 2>&1
        fi
        rm -rf /tmp/check_esp

        if [ "$PTABLE" = "gpt" ]; then
            REUSE_BOOT_PARTN=$(lsblk -no PARTN "$TARGET_BOOT" 2>/dev/null || echo 1)
            parted -s "$DRIVE" name "$REUSE_BOOT_PARTN" "gopi-efi" >>/tmp/install.log 2>&1 || true
            REUSE_ROOT_PARTN=$(lsblk -no PARTN "$TARGET_ROOT" 2>/dev/null || echo 2)
            parted -s "$DRIVE" name "$REUSE_ROOT_PARTN" "gopios" >>/tmp/install.log 2>&1 || true
        fi
    fi
    
    # Root partition preparation (LUKS encryption or raw partition)
    if [ "$USE_ENCRYPTION" = "yes" ]; then
        show_progress 13 "Setting up LUKS2 encryption on $TARGET_ROOT..."
        wipefs -af "$TARGET_ROOT" >>/tmp/install.log 2>&1 || true
        echo -n "$ENCRYPT_PASSWORD" | cryptsetup luksFormat --type luks2 --batch-mode -d - "$TARGET_ROOT" >>/tmp/install.log 2>&1
        
        show_progress 16 "Unlocking encrypted container..."
        echo -n "$ENCRYPT_PASSWORD" | cryptsetup open -d - "$TARGET_ROOT" cryptroot >>/tmp/install.log 2>&1
        
        RAW_LUKS_UUID=$(blkid -s UUID -o value "$TARGET_ROOT" 2>/dev/null || true)
        FS_ROOT="/dev/mapper/cryptroot"

        # Wait for device mapper node
        for i in {1..10}; do
            [ -b "$FS_ROOT" ] && break
            udevadm settle 2>/dev/null || true
            sleep 0.5
        done
        
        show_progress 18 "Formatting $FS_TYPE filesystem inside encrypted container..."
    else
        RAW_LUKS_UUID=""
        FS_ROOT="$TARGET_ROOT"
        wipefs -af "$TARGET_ROOT" >>/tmp/install.log 2>&1 || true
        show_progress 15 "Formatting $FS_TYPE filesystem on $TARGET_ROOT..."
    fi

    # Format selected root filesystem and mount target layout
    case "$FS_TYPE" in
        btrfs)
            mkfs.btrfs -f -L gopios "$FS_ROOT" >>/tmp/install.log 2>&1
            # Create standard subvolumes (@ for root, @home for home)
            mkdir -p /mnt
            mount "$FS_ROOT" /mnt
            btrfs subvolume create /mnt/@ >>/tmp/install.log 2>&1
            btrfs subvolume create /mnt/@home >>/tmp/install.log 2>&1
            umount /mnt

            # Mount root subvolume with zstd compression
            show_progress 20 "Mounting btrfs subvolumes..."
            mount -o subvol=@,compress=zstd:1 "$FS_ROOT" /mnt
            mkdir -p /mnt/home
            mount -o subvol=@home,compress=zstd:1 "$FS_ROOT" /mnt/home
            ;;
        xfs)
            mkfs.xfs -f -L gopios "$FS_ROOT" >>/tmp/install.log 2>&1
            show_progress 20 "Mounting partitions..."
            mkdir -p /mnt
            mount "$FS_ROOT" /mnt
            ;;
        ext4|*)
            mkfs.ext4 -F -L gopios "$FS_ROOT" >>/tmp/install.log 2>&1
            show_progress 20 "Mounting partitions..."
            mkdir -p /mnt
            mount "$FS_ROOT" /mnt
            ;;
    esac

    mkdir -p /mnt/boot
    mount "$TARGET_BOOT" /mnt/boot
    
    PROGRESS_START=25
    PROGRESS_END=70
    PROGRESS_RANGE=$((PROGRESS_END - PROGRESS_START))
    
    # Locate SquashFS system image: Booted live media image or embedded rootfs.sfs
    SFS_IMAGE=""
    if [ -f /run/archiso/bootmnt/gopios/x86_64/airootfs.sfs ]; then
        SFS_IMAGE="/run/archiso/bootmnt/gopios/x86_64/airootfs.sfs"
    elif [ -f "/run/archiso/bootmnt/gopios-${EDITION}/x86_64/airootfs.sfs" ]; then
        SFS_IMAGE="/run/archiso/bootmnt/gopios-${EDITION}/x86_64/airootfs.sfs"
    elif [ -f /root/rootfs.sfs ]; then
        SFS_IMAGE="/root/rootfs.sfs"
    fi

    if [ -z "$SFS_IMAGE" ] || [ ! -f "$SFS_IMAGE" ]; then
        echo "Error: Installation image airootfs.sfs not found on live media!" >>/tmp/install.log
        show_progress 0 "System image airootfs.sfs not found!"
        exit 1
    fi

    show_progress 25 "Extracting system image directly to disk (0%)..."
    unsquashfs -percentage -f -d /mnt "$SFS_IMAGE" 2>&1 | while IFS= read -r p; do
        if [[ "$p" =~ ^[0-9]+$ ]]; then
            PROGRESS=$((PROGRESS_START + (p * PROGRESS_RANGE / 100)))
            if [ $PROGRESS -gt $PROGRESS_END ]; then
                PROGRESS=$PROGRESS_END
            fi
            show_progress "$PROGRESS" "Extracting system files directly to disk ($p%)..."
        fi
    done
    if [ "${PIPESTATUS[0]}" -ne 0 ]; then
        show_progress 0 "System extraction failed!"
        exit 1
    fi
    
    show_progress 70 "Base system extracted"
    sleep 1
    
    show_progress 71 "Populating kernel and bootloader files into /boot..."
    # 1. Copy kernel and microcodes ONLY (never copy live archiso initramfs to target boot!)
    cp -f /mnt/usr/lib/gopios_boot_backup/vmlinuz* /mnt/boot/ 2>/dev/null || true
    cp -f /mnt/usr/lib/gopios_boot_backup/*ucode* /mnt/boot/ 2>/dev/null || true
    find /run/archiso/bootmnt -name "vmlinuz*" -exec cp -f {} /mnt/boot/ \; 2>/dev/null || true
    find /run/archiso/bootmnt -name "*ucode.img" -exec cp -f {} /mnt/boot/ \; 2>/dev/null || true

    # 2. Ensure vmlinuz-linux-cachyos-lts exists in /mnt/boot
    if [ ! -f /mnt/boot/vmlinuz-linux-cachyos-lts ]; then
        for k in /mnt/usr/lib/gopios_boot_backup/vmlinuz* /run/archiso/bootmnt/*/*/vmlinuz* /run/archiso/bootmnt/*/*/*/vmlinuz* /mnt/usr/lib/modules/*cachyos*/vmlinuz; do
            if [ -f "$k" ]; then
                cp -f "$k" /mnt/boot/vmlinuz-linux-cachyos-lts
                break
            fi
        done
    fi

    # 3. Preserve pre-existing initramfs as temporary fallback (.bak) while new host image is built
    mv -f /mnt/boot/initramfs-linux-cachyos-lts.img /mnt/boot/initramfs-linux-cachyos-lts.img.bak 2>/dev/null || true

    show_progress 72 "Configuring target system environment..."
    # Remove live-only archiso artifacts from target system
    rm -f /mnt/etc/mkinitcpio.conf.d/archiso.conf
    rm -rf /mnt/etc/mkinitcpio.d/*
    rm -f /mnt/etc/systemd/system/getty@tty1.service.d/autologin.conf
    rm -f /mnt/etc/systemd/system/getty@tty2.service.d/autologin.conf
    # Replace live autologin GDM config with clean default config (avoids missing /etc/gdm/custom.conf assertion spam)
    mkdir -p /mnt/etc/gdm
    cat << 'GDM_DEFAULT_EOF' > /mnt/etc/gdm/custom.conf
# GDM configuration storage
[daemon]
WaylandEnable=true
InitialSetupEnable=false

[security]

[xdmcp]

[chooser]

[debug]
GDM_DEFAULT_EOF
    chmod 644 /mnt/etc/gdm/custom.conf
    rm -f /mnt/etc/sddm.conf.d/autologin.conf
    rm -f /mnt/etc/sudoers.d/10-wheel-nopasswd
    rm -f /mnt/root/.zlogin
    rm -f /mnt/root/install.sh
    # Remove leftover live-ISO installer binaries, launchers, and debug services from installed target
    rm -f /mnt/usr/local/bin/install-gopios /mnt/usr/bin/install-gopios
    rm -f /mnt/usr/share/applications/Install-GopiOS.desktop
    rm -f /mnt/etc/skel/.local/share/applications/Install-GopiOS.desktop
    rm -f /mnt/home/*/.local/share/applications/Install-GopiOS.desktop
    rm -f /mnt/etc/skel/Desktop/Install-GopiOS.desktop
    rm -f /mnt/home/*/Desktop/Install-GopiOS.desktop
    rm -f /mnt/etc/systemd/system/gopios-boot-diag.service /mnt/etc/systemd/system/graphical.target.wants/gopios-boot-diag.service
    rm -rf /mnt/etc/systemd/system/getty@tty2.service.d /mnt/etc/systemd/system/serial-getty@ttyS0.service.d
    rm -f /mnt/etc/systemd/system/getty.target.wants/serial-getty@ttyS0.service
    # Remove live installer auto-run triggers from installed target
    rm -f /mnt/etc/xdg/autostart/gopios-installer-autorun.desktop
    rm -f /mnt/etc/skel/.config/autostart/gopios-installer-autorun.desktop
    rm -f /mnt/home/*/.config/autostart/gopios-installer-autorun.desktop
    rm -f /mnt/etc/profile.d/gopios-autorun.sh
    rm -f /mnt/usr/local/bin/gopios-autorun-installer
    # Remove KWrite binary and desktop entries from installed target
    rm -f /mnt/usr/bin/kwrite
    rm -f /mnt/usr/share/applications/org.kde.kwrite.desktop /mnt/usr/share/applications/kwrite.desktop
    rm -f /mnt/usr/local/share/applications/org.kde.kwrite.desktop /mnt/usr/local/share/applications/kwrite.desktop

    # Generate standard mkinitcpio preset for installed host system (default + fallback recovery image)
    mkdir -p /mnt/etc/mkinitcpio.d
    cat << 'PRESET_EOF' > /mnt/etc/mkinitcpio.d/linux-cachyos-lts.preset
# mkinitcpio preset file for the 'linux-cachyos-lts' package
ALL_config="/etc/mkinitcpio.conf"
ALL_kver="/boot/vmlinuz-linux-cachyos-lts"

PRESETS=('default' 'fallback')

default_image="/boot/initramfs-linux-cachyos-lts.img"
fallback_image="/boot/initramfs-linux-cachyos-lts-fallback.img"
fallback_options="-S autodetect"
PRESET_EOF
    rm -f /mnt/etc/mkinitcpio.d/linux.preset

    # Remove temporary live user 'u1' (and legacy 'gopios') if user selected a different username
    for live_u in u1 gopios; do
        if [ "$USERNAME" != "$live_u" ] && [ -d "/mnt/home/$live_u" ]; then
            arch-chroot /mnt userdel -r -f "$live_u" 2>/dev/null || true
            rm -rf "/mnt/home/$live_u"
            rm -f "/mnt/var/lib/AccountsService/users/$live_u"
        fi
    done

    show_progress 75 "Generating fstab..."
    genfstab -U /mnt >> /mnt/etc/fstab
    # Secure /boot ESP mount options to satisfy systemd-boot security requirements
    sed -i -E 's/fmask=0022,dmask=0022/fmask=0077,dmask=0077/g' /mnt/etc/fstab
    
    show_progress 80 "Configuring system..."
    rsync -a /root/src/ /mnt/ 2>/dev/null || true
    chmod 755 /mnt/usr/bin/hyprland-share-picker /mnt/usr/local/bin/* /mnt/usr/bin/dag /mnt/usr/bin/android-installer 2>/dev/null || true
    
    # Ensure setup-gopios.sh exists on target
    if [ -f /root/setup-gopios.sh ]; then
        cp -f /root/setup-gopios.sh /mnt/root/setup-gopios.sh
    fi
    
    # Ensure edition file exists on target
    echo "$EDITION" > /mnt/etc/gopios-edition 2>/dev/null || true
    
    # Write safe configuration file for setup-gopios.sh
    cat << EOF_CFG > /mnt/root/install_config.sh
HOSTNAME=$(printf '%q' "$HOSTNAME")
USERNAME=$(printf '%q' "$USERNAME")
PASSWORD=$(printf '%q' "$PASSWORD")
BOOT_MODE=$(printf '%q' "$BOOT_MODE")
DRIVE=$(printf '%q' "$DRIVE")
EDITION=$(printf '%q' "$EDITION")
FS_TYPE=$(printf '%q' "$FS_TYPE")
TIMEZONE=$(printf '%q' "$TIMEZONE")
USE_ENCRYPTION=$(printf '%q' "$USE_ENCRYPTION")
RAW_LUKS_UUID=$(printf '%q' "$RAW_LUKS_UUID")
EOF_CFG
    chmod 600 /mnt/root/install_config.sh
    chmod +x /mnt/root/setup-gopios.sh
    
    show_progress 85 "Running system configuration..."
    arch-chroot /mnt /root/setup-gopios.sh 2>&1 | tee -a /tmp/install.log | while IFS= read -r line; do
        show_progress 85 "Configuring system...\n$line"
    done

    # Unify DNS via systemd-resolved stub resolver (done outside chroot where resolv.conf is not bind-mounted)
    ln -sf /run/systemd/resolve/stub-resolv.conf /mnt/etc/resolv.conf

    show_progress 90 "Verifying kernel and initramfs on ESP..."
    # 1. Verify kernel image on /mnt/boot
    if [ ! -f /mnt/boot/vmlinuz-linux-cachyos-lts ]; then
        echo "Warning: /mnt/boot/vmlinuz-linux-cachyos-lts missing! Rescuing..." >>/tmp/install.log
        for k in /mnt/usr/lib/gopios_boot_backup/vmlinuz* /run/archiso/bootmnt/*/*/vmlinuz* /mnt/usr/lib/modules/*cachyos*/vmlinuz; do
            if [ -f "$k" ]; then
                cp -f "$k" /mnt/boot/vmlinuz-linux-cachyos-lts
                break
            fi
        done
    fi

    # 2. Verify initramfs image - if missing, trigger explicit mkinitcpio generation
    if [ ! -f /mnt/boot/initramfs-linux-cachyos-lts.img ]; then
        echo "Warning: /mnt/boot/initramfs-linux-cachyos-lts.img missing after setup! Forcing mkinitcpio..." >>/tmp/install.log
        show_progress 92 "Generating host initramfs..."
        arch-chroot /mnt mkinitcpio -p linux-cachyos-lts >>/tmp/install.log 2>&1 || \
        arch-chroot /mnt mkinitcpio -k /boot/vmlinuz-linux-cachyos-lts -c /etc/mkinitcpio.conf -g /boot/initramfs-linux-cachyos-lts.img >>/tmp/install.log 2>&1 || true
    fi

    # If still missing, check if backup exists
    if [ ! -f /mnt/boot/initramfs-linux-cachyos-lts.img ] && [ -f /mnt/boot/initramfs-linux-cachyos-lts.img.bak ]; then
        echo "Restoring backup initramfs image..." >>/tmp/install.log
        cp -f /mnt/boot/initramfs-linux-cachyos-lts.img.bak /mnt/boot/initramfs-linux-cachyos-lts.img
    fi
    rm -f /mnt/boot/initramfs-linux-cachyos-lts.img.bak 2>/dev/null || true

    # 3. Hard check: Both kernel and initramfs MUST exist on /boot
    if [ ! -f /mnt/boot/vmlinuz-linux-cachyos-lts ] || [ ! -f /mnt/boot/initramfs-linux-cachyos-lts.img ]; then
        echo "FATAL: Boot files missing on target /boot!" >>/tmp/install.log
        ls -la /mnt/boot >>/tmp/install.log 2>&1 || true
        show_progress 0 "Installation failed: Kernel or initramfs not generated!"
        exit 1
    fi

    # 4. Verify systemd-boot loader entry exists
    if [ ! -f /mnt/boot/loader/entries/gopios.conf ]; then
        echo "Creating missing loader entry gopios.conf..." >>/tmp/install.log
        mkdir -p /mnt/boot/loader/entries
        ROOT_UUID=$(blkid -s UUID -o value "$FS_ROOT" 2>/dev/null || true)
        FS_OPTS=""
        [ "$FS_TYPE" = "btrfs" ] && FS_OPTS="rootflags=subvol=@ "
        cat > /mnt/boot/loader/entries/gopios.conf << EOF_FIX_LOADER
title   GopiOS
linux   /vmlinuz-linux-cachyos-lts
initrd  /initramfs-linux-cachyos-lts.img
options root=UUID=${ROOT_UUID} ${FS_OPTS}rw quiet splash plymouth.graphical console=tty0 loglevel=3 rd.udev.log_priority=3
EOF_FIX_LOADER
    fi

    # 5. Flush disk cache to ensure all data is written to physical drive
    show_progress 95 "Flushing disk cache..."
    sync
    sleep 1

    show_progress 98 "Cleaning up..."
    rm -f /mnt/root/setup-gopios.sh /mnt/root/install_config.sh 2>/dev/null || true
    
    umount -R /mnt 2>>/tmp/install.log || { sleep 2; sync; umount -R /mnt 2>>/tmp/install.log || true; }
    if [ "$USE_ENCRYPTION" = "yes" ]; then
        cryptsetup close cryptroot 2>/dev/null || true
    fi
    
    show_progress 100 "Installation complete!"
    sleep 2

) | dialog --title "Installing Gopi OS" --gauge "Starting installation..." 8 70 0

INSTALL_STATUS="${PIPESTATUS[0]}"
if [ "$INSTALL_STATUS" -ne 0 ]; then
    ERR_MSG=$(tail -n 20 /tmp/install.log 2>/dev/null)
    [ -z "$ERR_MSG" ] && ERR_MSG=$(tail -n 20 /tmp/pacstrap.log 2>/dev/null)
    [ -z "$ERR_MSG" ] && ERR_MSG="Unknown error occurred during installation. Check /tmp/install.log"
    dialog --title "Installation Failed" --msgbox "Installation failed with error code $INSTALL_STATUS.\n\n$ERR_MSG" 18 72
    clear
    exit 1
fi

# Completion screen
INSTALL_SUMMARY="Gopi OS Installation Complete!\n\nBoot Mode: $BOOT_MODE\n"
if [ "$INSTALL_MODE" = "partition" ]; then
    INSTALL_SUMMARY+="Mode: Reused Partition ($TARGET_ROOT)\n"
elif [ "$INSTALL_MODE" = "freespace" ]; then
    INSTALL_SUMMARY+="Mode: Free Space ($TARGET_ROOT)\n"
else
    INSTALL_SUMMARY+="Mode: Full Drive ($DRIVE)\n"
fi
INSTALL_SUMMARY+="Filesystem: $FS_TYPE\n"
INSTALL_SUMMARY+="Disk Encryption: $([ "$USE_ENCRYPTION" = "yes" ] && echo "Enabled (LUKS2)" || echo "Disabled")\n"
INSTALL_SUMMARY+="Hostname: $HOSTNAME\nUsername: $USERNAME\n\nPress Enter..."

dialog --title "Installation Complete" --msgbox "$INSTALL_SUMMARY" 15 60

clear
poweroff
