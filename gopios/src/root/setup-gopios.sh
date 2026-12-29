#!/bin/bash

# Exit on pipe failures, but do not let non-critical desktop tweaks abort the script
set -o pipefail

# Load install config if provided by installer
if [ -f /root/install_config.sh ]; then
    source /root/install_config.sh
    rm -f /root/install_config.sh
fi

if [ -z "$HOSTNAME" ]; then
    HOSTNAME="gopios"
fi
if [ -z "$USERNAME" ]; then
    USERNAME="gopios"
fi
if [ -z "$PASSWORD" ]; then
    PASSWORD="1234"
fi
if [ -z "$BOOT_MODE" ]; then
    BOOT_MODE="UEFI"
fi
if [ -z "$DRIVE" ]; then
    DRIVE=""
fi

if [ -z "$EDITION" ]; then
    if [ -f /etc/gopios-edition ]; then
        EDITION="$(tr -d '[:space:]' < /etc/gopios-edition)"
    fi
fi
if [ -z "$EDITION" ]; then
    EDITION="desktop"
fi
EDITION="${EDITION,,}"

if [ -z "$USE_ENCRYPTION" ]; then
    USE_ENCRYPTION="0"
fi
if [ -z "$LUKS_UUID" ]; then
    LUKS_UUID=""
fi
if [ -z "$FS_TYPE" ]; then
    FS_TYPE="ext4"
fi
if [ -z "$TIMEZONE" ] || [ ! -f "/usr/share/zoneinfo/$TIMEZONE" ]; then
    TIMEZONE="UTC"
fi

# Configure target timezone and fstab masks
echo "$TIMEZONE" > /etc/timezone 2>/dev/null || true
ln -sf "../usr/share/zoneinfo/$TIMEZONE" /etc/localtime 2>/dev/null || true
hwclock --systohc --utc 2>/dev/null || true

if [ -f /etc/fstab ]; then
    sed -i -E 's/fmask=0022,dmask=0022/fmask=0077,dmask=0077/g' /etc/fstab 2>/dev/null || true
fi

grep -qx "en_US.UTF-8 UTF-8" /etc/locale.gen 2>/dev/null || echo "en_US.UTF-8 UTF-8" >> /etc/locale.gen
locale-gen 2>/dev/null || true
echo "LANG=en_US.UTF-8" > /etc/locale.conf

echo "$HOSTNAME" > /etc/hostname
echo "$EDITION" > /etc/gopios-edition 2>/dev/null || true
cat > /etc/hosts << EOF
127.0.0.1   localhost
::1         localhost
127.0.1.1   ${HOSTNAME}.localdomain ${HOSTNAME}
EOF

mkdir -p /usr/lib
cp -f /etc/os-release /usr/lib/os-release 2>/dev/null || true

# ==============================================================================
# SECTION 1: CRITICAL BOOT SETUP (KERNEL, INITRAMFS, AND BOOTLOADER)
# Must run and succeed FIRST so the system is guaranteed bootable!
# ==============================================================================

ROOT_DEV=$(findmnt -n -o SOURCE / 2>/dev/null || mount | grep " on / " | awk '{print $1}')
ROOT_DEV="${ROOT_DEV%%\[*}"
ROOT_FSTYPE=$(findmnt -n -o FSTYPE / 2>/dev/null || echo "$FS_TYPE")

if [ "$USE_ENCRYPTION" = "yes" ] || [[ "$ROOT_DEV" == *"/dev/mapper/"* ]]; then
    if [ -z "$LUKS_UUID" ] || [ "$LUKS_UUID" = "LUKS_UUID_PLACEHOLDER" ]; then
        SLAVE_DEV=$(lsblk -no PKNAME "$ROOT_DEV" 2>/dev/null | head -n 1)
        [ -n "$SLAVE_DEV" ] && LUKS_UUID=$(blkid -s UUID -o value "/dev/$SLAVE_DEV" 2>/dev/null || true)
    fi

    if [ -n "$LUKS_UUID" ]; then
        ROOT_PARAM="cryptdevice=UUID=${LUKS_UUID}:cryptroot rd.luks.name=${LUKS_UUID}=cryptroot root=/dev/mapper/cryptroot"
    else
        ROOT_PARAM="root=/dev/mapper/cryptroot"
    fi
else
    ROOT_UUID=$(blkid -s UUID -o value "$ROOT_DEV" 2>/dev/null || blkid -s UUID -o value /dev/disk/by-label/gopios 2>/dev/null || true)
    if [ -n "$ROOT_UUID" ]; then
        ROOT_PARAM="root=UUID=$ROOT_UUID"
    else
        ROOT_PARAM="root=LABEL=gopios"
    fi
fi

FS_OPTS=""
if [ "$ROOT_FSTYPE" = "btrfs" ] || [ "$FS_TYPE" = "btrfs" ]; then
    FS_OPTS="rootflags=subvol=@ "
fi

NVIDIA_OPTS=""
if [ "$EDITION" = "nvidia" ]; then
    NVIDIA_OPTS="nvidia_drm.modeset=1 nvidia_drm.fbdev=1 "
fi

# Clean any live archiso mkinitcpio artifacts from target host configuration
rm -f /etc/mkinitcpio.conf.d/archiso.conf 2>/dev/null || true
sed -i -E 's/\b(archiso|archiso_loop_mnt|memdisk)\b//g' /etc/mkinitcpio.conf 2>/dev/null || true

# Build DKMS modules if on NVIDIA edition
if [ "$EDITION" = "nvidia" ] && command -v dkms &>/dev/null; then
    echo "==> Building DKMS modules for installed kernel on target..."
    dkms autoinstall 2>/dev/null || true
fi

# Configure host mkinitcpio modules and hooks
if [ "$EDITION" = "nvidia" ]; then
    MK_MODULES="nvidia nvidia_modeset nvidia_uvm nvidia_drm nouveau loop exfat ntfs3"
else
    MK_MODULES="loop exfat ntfs3"
fi

if [ "$ROOT_FSTYPE" = "btrfs" ] || [ "$FS_TYPE" = "btrfs" ]; then
    MK_MODULES="$MK_MODULES btrfs"
elif [ "$ROOT_FSTYPE" = "xfs" ] || [ "$FS_TYPE" = "xfs" ]; then
    MK_MODULES="$MK_MODULES xfs"
fi

if [ "$USE_ENCRYPTION" = "yes" ] || [[ "$ROOT_DEV" == *"/dev/mapper/"* ]]; then
    echo "==> Configuring LUKS encryption hooks (keyboard before autodetect, encrypt after block)..."
    MK_HOOKS="base udev plymouth keyboard autodetect microcode modconf kms keymap consolefont block encrypt filesystems fsck"
else
    MK_HOOKS="base udev plymouth autodetect microcode modconf kms keyboard keymap consolefont block filesystems fsck"
fi

if [ -f /etc/mkinitcpio.conf ]; then
    sed -i -E "s|^MODULES=.*|MODULES=(${MK_MODULES})|" /etc/mkinitcpio.conf
    sed -i -E "s|^HOOKS=.*|HOOKS=(${MK_HOOKS})|" /etc/mkinitcpio.conf
    if ! grep -q "^MODULES_DECOMPRESS=" /etc/mkinitcpio.conf; then
        echo 'MODULES_DECOMPRESS="yes"' >> /etc/mkinitcpio.conf
    fi
else
    cat << EOF_MKCONF > /etc/mkinitcpio.conf
MODULES=(${MK_MODULES})
BINARIES=()
FILES=()
HOOKS=(${MK_HOOKS})
MODULES_DECOMPRESS="yes"
EOF_MKCONF
fi

# Ensure host preset exists (include fallback initramfs for hardware/controller recovery)
mkdir -p /etc/mkinitcpio.d
cat << 'PRESET_EOF' > /etc/mkinitcpio.d/linux-cachyos-lts.preset
# mkinitcpio preset file for the 'linux-cachyos-lts' package
ALL_config="/etc/mkinitcpio.conf"
ALL_kver="/boot/vmlinuz-linux-cachyos-lts"

PRESETS=('default' 'fallback')

default_image="/boot/initramfs-linux-cachyos-lts.img"
fallback_image="/boot/initramfs-linux-cachyos-lts-fallback.img"
fallback_options="-S autodetect"
PRESET_EOF
rm -f /etc/mkinitcpio.d/linux.preset

# Ensure kernel exists in /boot before running mkinitcpio
if [ ! -f /boot/vmlinuz-linux-cachyos-lts ]; then
    for k in /usr/lib/gopios_boot_backup/vmlinuz* /usr/lib/modules/*cachyos*/vmlinuz; do
        if [ -f "$k" ]; then
            cp -f "$k" /boot/vmlinuz-linux-cachyos-lts
            break
        fi
    done
fi

# Rebuild clean host initramfs for installed hardware
echo "==> Generating host initramfs with mkinitcpio..."
mkinitcpio -P || mkinitcpio -p linux-cachyos-lts || true

# Verify initramfs was generated; if still missing, try explicit preset build
if [ ! -f /boot/initramfs-linux-cachyos-lts.img ]; then
    echo "WARNING: Retrying explicit initramfs build..."
    mkinitcpio -p linux-cachyos-lts || mkinitcpio -k /boot/vmlinuz-linux-cachyos-lts -c /etc/mkinitcpio.conf -g /boot/initramfs-linux-cachyos-lts.img || true
fi

# Install systemd-boot for UEFI
echo "Installing systemd-boot for UEFI..."
bootctl --path=/boot install || bootctl --path=/boot --no-variables install || true

mkdir -p /boot/loader/entries

cat > /boot/loader/loader.conf << 'LOADER_EOF'
default gopios.conf
timeout 0
console-mode max
editor no
LOADER_EOF

# Write clean loader entries (default + fallback recovery initramfs)
cat > /boot/loader/entries/gopios.conf << ENTRY_EOF
title   GopiOS
linux   /vmlinuz-linux-cachyos-lts
initrd  /initramfs-linux-cachyos-lts.img
options ${ROOT_PARAM} ${FS_OPTS}rw ${NVIDIA_OPTS}quiet splash plymouth.graphical console=tty0 loglevel=3 rd.udev.log_priority=3
ENTRY_EOF
sed -i '/^[[:space:]]*$/d' /boot/loader/entries/gopios.conf
if [ -f /boot/initramfs-linux-cachyos-lts-fallback.img ]; then
    cat > /boot/loader/entries/gopios-fallback.conf << FALLBACK_EOF
title   GopiOS (Fallback Recovery)
linux   /vmlinuz-linux-cachyos-lts
initrd  /initramfs-linux-cachyos-lts-fallback.img
options ${ROOT_PARAM} ${FS_OPTS}rw ${NVIDIA_OPTS}loglevel=3
FALLBACK_EOF
    sed -i '/^[[:space:]]*$/d' /boot/loader/entries/gopios-fallback.conf
else
    rm -f /boot/loader/entries/gopios-fallback.conf
fi

# Clean stale GopiOS NVRAM entries and register fresh GopiOS boot entry in UEFI NVRAM
if command -v efibootmgr &>/dev/null; then
    echo "Updating UEFI NVRAM boot entries..."
    for bnum in $(efibootmgr 2>/dev/null | grep -iE 'gopios' | sed -E 's/^Boot([0-9A-Fa-f]+).*/\1/'); do
        efibootmgr -b "$bnum" -B 2>/dev/null || true
    done
    
    BOOT_DEV=$(findmnt -n -o SOURCE /boot 2>/dev/null || true)
    if [ -b "$BOOT_DEV" ]; then
        BOOT_PART_NUM=$(lsblk -no PARTN "$BOOT_DEV" 2>/dev/null || echo 1)
        PARENT_DISK=$(lsblk -no PKNAME "$BOOT_DEV" 2>/dev/null || echo "$DRIVE")
        [ -n "$PARENT_DISK" ] && [[ "$PARENT_DISK" != "/dev/"* ]] && PARENT_DISK="/dev/$PARENT_DISK"
        PARENT_DISK="${PARENT_DISK:-$DRIVE}"
        
        if [ -b "$PARENT_DISK" ] && [ -f /boot/EFI/systemd/systemd-bootx64.efi ]; then
            efibootmgr --create --disk "$PARENT_DISK" --part "$BOOT_PART_NUM" --label "GopiOS" --loader '\EFI\systemd\systemd-bootx64.efi' 2>/dev/null || true
        fi
    fi
fi

# Clean up boot backup directory from installed system to save disk space
rm -rf /usr/lib/gopios_boot_backup 2>/dev/null || true

echo "==> Verifying boot files on ESP partition (/boot):"
ls -lh /boot/ /boot/loader/entries/ 2>/dev/null || true

# ==============================================================================
# SECTION 2: SYSTEM SERVICES & USER CONFIGURATION
# ==============================================================================

systemctl enable NetworkManager 2>/dev/null || true
systemctl enable systemd-timesyncd 2>/dev/null || true
systemctl enable systemd-resolved.service 2>/dev/null || true
systemctl disable systemd-networkd.service systemd-networkd.socket systemd-networkd-wait-online.service 2>/dev/null || true
rm -f /etc/systemd/system/multi-user.target.wants/systemd-networkd.service \
      /etc/systemd/system/sockets.target.wants/systemd-networkd.socket \
      /etc/systemd/system/network-online.target.wants/systemd-networkd-wait-online.service 2>/dev/null || true
systemctl enable nix-daemon.service 2>/dev/null || true
systemctl enable zram-swap.service 2>/dev/null || true
systemctl enable fstrim.timer paccache.timer 2>/dev/null || true

# Security hardening: disable serial-getty@ttyS0 root autologin and remove permitroot SSH override
rm -f /etc/ssh/sshd_config.d/permitroot.conf 2>/dev/null || true
mkdir -p /etc/ssh/sshd_config.d
cat << 'EOF_SSH_HARDEN' > /etc/ssh/sshd_config.d/10-gopios-hardening.conf
PermitRootLogin no
PermitEmptyPasswords no
EOF_SSH_HARDEN
chmod 644 /etc/ssh/sshd_config.d/10-gopios-hardening.conf 2>/dev/null || true
systemctl disable serial-getty@ttyS0.service 2>/dev/null || true
rm -f /etc/systemd/system/getty.target.wants/serial-getty@ttyS0.service 2>/dev/null || true
rm -rf /etc/systemd/system/serial-getty@ttyS0.service.d 2>/dev/null || true

if [ "$EDITION" = "server" ]; then
    echo "Configuring Server Edition..."
    systemctl set-default multi-user.target 2>/dev/null || true
    systemctl enable sshd.service 2>/dev/null || true
    systemctl enable podman.socket 2>/dev/null || true
else
    echo "Configuring Desktop ($EDITION) Edition..."
    systemctl set-default graphical.target 2>/dev/null || true
    systemctl disable sshd.service 2>/dev/null || true
    if [ "$EDITION" = "hyprland" ] || ! command -v gdm &>/dev/null; then
        systemctl enable sddm 2>/dev/null || true
    else
        systemctl enable gdm 2>/dev/null || true
    fi
    systemctl enable accounts-daemon.service 2>/dev/null || true
    systemctl enable bluetooth.service 2>/dev/null || true
    systemctl enable podman.socket 2>/dev/null || true
    systemctl enable cups.socket 2>/dev/null || true
    # Keep Samba disabled by default on desktop installs (opt-in)
    systemctl disable smb.service nmb.service 2>/dev/null || true
    rm -f /etc/systemd/system/multi-user.target.wants/smb.service /etc/systemd/system/multi-user.target.wants/nmb.service 2>/dev/null || true
    # Enable UFW firewall by default (deny incoming, allow outgoing)
    if [ -f /etc/ufw/ufw.conf ]; then
        sed -i 's/^ENABLED=.*/ENABLED=yes/' /etc/ufw/ufw.conf 2>/dev/null || true
        systemctl enable ufw.service 2>/dev/null || true
    fi
    # Clean unintended global user symlinks before applying 00-pipewire.preset + 99-default.preset (disable *)
    rm -rf /etc/systemd/user/*.target.wants /etc/systemd/user/sockets.target.wants /etc/systemd/user/timers.target.wants 2>/dev/null || true
    systemctl --global preset-all 2>/dev/null || true
    systemctl --global enable pipewire.socket pipewire.service pipewire-pulse.socket pipewire-pulse.service wireplumber.service 2>/dev/null || true
    systemctl --global disable waybar.service hypridle.service mako.service fluidsynth.service podman.service 2>/dev/null || true
    rm -f /etc/systemd/user/graphical-session.target.wants/waybar.service 2>/dev/null || true
    rm -f /etc/systemd/user/graphical-session.target.wants/hypridle.service 2>/dev/null || true
    rm -f /etc/systemd/user/graphical-session.target.wants/mako.service 2>/dev/null || true
    systemctl --global enable gpg-agent.socket 2>/dev/null || true
    # Disable unused timers/debug units and load v4l2loopback/droidcam modules on demand instead of unconditionally at boot
    systemctl disable atop-rotate.timer gopios-boot-diag.service 2>/dev/null || true
    rm -f /etc/systemd/system/timers.target.wants/atop-rotate.timer /etc/systemd/system/graphical.target.wants/gopios-boot-diag.service /etc/systemd/system/gopios-boot-diag.service 2>/dev/null || true
    rm -f /etc/modules-load.d/v4l2loopback.conf 2>/dev/null || true
    if [ -f /etc/modules-load.d/droidcam.conf ]; then
        sed -i -E 's/^([^#])/#\1/' /etc/modules-load.d/droidcam.conf 2>/dev/null || true
    fi
fi

# Ensure bash and fish are in /etc/shells if installed
for sh_path in /usr/bin/bash /bin/bash /usr/bin/fish /bin/fish; do
    if [ -x "$sh_path" ] && ! grep -qx "$sh_path" /etc/shells 2>/dev/null; then
        echo "$sh_path" >> /etc/shells
    fi
done

# Detect valid installed interactive shell (default to bash)
USER_SHELL="/usr/bin/bash"
if [ -x "/usr/bin/bash" ]; then
    USER_SHELL="/usr/bin/bash"
elif [ -x "/bin/bash" ]; then
    USER_SHELL="/bin/bash"
elif [ -x "/usr/bin/fish" ]; then
    USER_SHELL="/usr/bin/fish"
elif [ -x "/usr/bin/zsh" ]; then
    USER_SHELL="/usr/bin/zsh"
fi

# Ensure /etc/default/useradd uses the target default shell
sed -i "s|^SHELL=.*|SHELL=${USER_SHELL}|" /etc/default/useradd 2>/dev/null || true

# Root and User Passwords (create sambashare as a system group < 1000 so primary user gets 1000:1000)
echo "root:$PASSWORD" | chpasswd 2>/dev/null || true
groupadd -r sambashare 2>/dev/null || true

if [ -n "$USERNAME" ] && [ "$USERNAME" != "root" ]; then
    if id -u "$USERNAME" &>/dev/null; then
        usermod -s "$USER_SHELL" -a -G wheel,sambashare,video,render "$USERNAME" 2>/dev/null || true
    else
        useradd -m -s "$USER_SHELL" -G wheel,sambashare,video,render "$USERNAME" 2>/dev/null || \
        useradd -m -s "$USER_SHELL" -G wheel "$USERNAME" 2>/dev/null || true
    fi
    usermod -s "$USER_SHELL" "$USERNAME" 2>/dev/null || true
    echo "$USERNAME:$PASSWORD" | chpasswd 2>/dev/null || true
    usermod -a -G wheel,video,render "$USERNAME" 2>/dev/null || true
    for opt_grp in kvm vboxusers; do
        getent group "$opt_grp" >/dev/null 2>&1 && usermod -a -G "$opt_grp" "$USERNAME" 2>/dev/null || true
    done
    chown -R "$USERNAME:$USERNAME" "/home/$USERNAME" 2>/dev/null || true
fi

# Sanitize all interactive accounts in /etc/passwd: Ensure shell exists and is valid in /etc/shells
while IFS=: read -r u_name _ _ _ _ _ u_shell; do
    if [ -n "$u_shell" ] && [ "$u_shell" != "/usr/bin/nologin" ] && [ "$u_shell" != "/bin/false" ]; then
        if [ ! -x "$u_shell" ] || ! grep -qx "$u_shell" /etc/shells 2>/dev/null; then
            chsh -s "$USER_SHELL" "$u_name" 2>/dev/null || usermod -s "$USER_SHELL" "$u_name" 2>/dev/null || true
        fi
    fi
done < /etc/passwd

# Ensure /etc/profile.d/xdg-runtime-dir.sh exists and is executable for all login shells
mkdir -p /etc/profile.d
cat << 'EOF_XDG_PROF' > /etc/profile.d/xdg-runtime-dir.sh
#!/bin/sh
# Ensure XDG_RUNTIME_DIR is exported for all login shells if active systemd user runtime directory exists
if [ -z "$XDG_RUNTIME_DIR" ] && [ -d "/run/user/$(id -u)" ]; then
    export XDG_RUNTIME_DIR="/run/user/$(id -u)"
fi
EOF_XDG_PROF
chmod 755 /etc/profile.d/xdg-runtime-dir.sh 2>/dev/null || true

# Ensure system-wide interactive shells export XDG_RUNTIME_DIR
if [ -f /etc/bash.bashrc ] && ! grep -q "XDG_RUNTIME_DIR" /etc/bash.bashrc; then
    cat << 'EOF_XDG_RC' >> /etc/bash.bashrc

# Ensure XDG_RUNTIME_DIR is set for Wayland, PipeWire, and user services
if [ -z "$XDG_RUNTIME_DIR" ] && [ -d "/run/user/$(id -u)" ]; then
    export XDG_RUNTIME_DIR="/run/user/$(id -u)"
fi
EOF_XDG_RC
fi

if [ -f /etc/zsh/zshrc ] && ! grep -q "XDG_RUNTIME_DIR" /etc/zsh/zshrc; then
    cat << 'EOF_XDG_RC' >> /etc/zsh/zshrc

# Ensure XDG_RUNTIME_DIR is set for Wayland, PipeWire, and user services
if [ -z "$XDG_RUNTIME_DIR" ] && [ -d "/run/user/$(id -u)" ]; then
    export XDG_RUNTIME_DIR="/run/user/$(id -u)"
fi
EOF_XDG_RC
fi

# Ensure ~/.local/bin exists for skel and primary user
mkdir -p /etc/skel/.local/bin
if [ -d /usr/share/blesh ]; then
    mkdir -p /usr/share/blesh/cache.d /usr/share/blesh/run
    chmod 1777 /usr/share/blesh/cache.d /usr/share/blesh/run 2>/dev/null || true
fi
if [ -n "$USERNAME" ] && [ "$USERNAME" != "root" ] && [ -d "/home/$USERNAME" ]; then
    mkdir -p "/home/$USERNAME/.local/bin"
    chown -R "$USERNAME:$USERNAME" "/home/$USERNAME/.local" 2>/dev/null || true
fi

sed -i 's/^# %wheel ALL=(ALL:ALL) ALL/%wheel ALL=(ALL:ALL) ALL/' /etc/sudoers 2>/dev/null || true
rm -f /etc/sudoers.d/10-wheel-nopasswd 2>/dev/null || true

# Configure rootless Podman subuid/subgid mapping
touch /etc/subuid /etc/subgid
if [ -n "$USERNAME" ] && [ "$USERNAME" != "root" ]; then
    grep -q "^${USERNAME}:" /etc/subuid 2>/dev/null || echo "${USERNAME}:100000:65536" >> /etc/subuid
    grep -q "^${USERNAME}:" /etc/subgid 2>/dev/null || echo "${USERNAME}:100000:65536" >> /etc/subgid
fi

# Configure default desktop session on first boot
if [ -n "$USERNAME" ] && [ "$USERNAME" != "root" ]; then
    TARGET_SESSION="plasma"
    if [ "$EDITION" = "hyprland" ] || [ ! -f /usr/share/wayland-sessions/plasma.desktop ]; then
        TARGET_SESSION="hyprland"
    fi

    mkdir -p /var/lib/AccountsService/users
    chmod 700 /var/lib/AccountsService/users
    cat > "/var/lib/AccountsService/users/$USERNAME" << EOF_USER_SESSION
[User]
Session=${TARGET_SESSION}
SessionType=wayland
XSession=${TARGET_SESSION}
Icon=/usr/share/pixmaps/faces/user-generic.png
SystemAccount=false
EOF_USER_SESSION
    chmod 600 "/var/lib/AccountsService/users/$USERNAME"

    if [ -d "/home/$USERNAME" ]; then
        cat > "/home/$USERNAME/.dmrc" << EOF_DMRC
[Desktop]
Session=${TARGET_SESSION}
EOF_DMRC
        chown "$USERNAME:$USERNAME" "/home/$USERNAME/.dmrc" 2>/dev/null || true
        chmod 644 "/home/$USERNAME/.dmrc" 2>/dev/null || true
    fi
fi

# Configure pacman keys
pacman-key --init 2>/dev/null || true
if [ -f /usr/share/pacman/keyrings/gopios.gpg ]; then
    pacman-key --populate gopios 2>/dev/null || true
fi
if [ -f /opt/gopios.pub ]; then
    pacman-key --add /opt/gopios.pub 2>/dev/null || true
elif [ -f /opt/gopi_2-4.pub ]; then
    pacman-key --add /opt/gopi_2-4.pub 2>/dev/null || true
fi
pacman-key --lsign-key B33B8DE2266906A6B89E870B5CC714519E302EBF 2>/dev/null || true
pacman-key --populate archlinux 2>/dev/null || true

if [ -f /opt/pacman-gopi.conf ]; then
    rm -f /etc/pacman.conf
    cp -f /opt/pacman-gopi.conf /etc/pacman.conf
fi

chmod +x /usr/local/bin/* /usr/bin/dag /usr/bin/hyprland-share-picker 2>/dev/null || true
chmod 755 /usr/bin/dag /usr/local/bin/dag /usr/bin/hyprland-share-picker 2>/dev/null || true

if [ "$EDITION" != "server" ]; then
    # Expose virtiofsd on PATH for rootless Claude Desktop (Cowork VM) via DAG
    if [ -x /usr/lib/virtiofsd ] && [ ! -e /usr/bin/virtiofsd ]; then
        ln -sf ../lib/virtiofsd /usr/bin/virtiofsd
    fi
    chmod +x /opt/generate-gpg-key.sh 2>/dev/null || true
    chmod +x /usr/local/bin/dag /usr/bin/dag /usr/local/bin/gopios-touchpad-setup /usr/local/bin/gopios-zram-setup 2>/dev/null || true
    chmod +x /opt/set-dark-mode.sh /opt/gopios-first-setup.sh 2>/dev/null || true
    chmod +x /opt/setup-flathub-remote.sh 2>/dev/null || true
    chmod +x /usr/bin/dag /usr/bin/google-chrome /usr/bin/onlyoffice /usr/bin/desktopeditors /usr/bin/appimage-pool /usr/bin/hyprland-share-picker /usr/bin/windows-installer /usr/local/bin/windows-installer /usr/bin/android-installer /usr/local/bin/android-installer 2>/dev/null || true
    chmod 755 /usr/bin/hyprland-share-picker /usr/bin/android-installer /usr/local/bin/android-installer 2>/dev/null || true
    mkdir -p /opt/appimages
    chmod 1777 /opt/appimages
    chmod +x /opt/appimages/*.AppImage 2>/dev/null || true
    if [ -n "$USERNAME" ] && [ -d "/home/$USERNAME" ]; then
        chmod +x /home/"$USERNAME"/Desktop/*.desktop 2>/dev/null || true
        rm -f /etc/skel/Desktop/Install-GopiOS.desktop /home/"$USERNAME"/Desktop/Install-GopiOS.desktop
        chown -R "$USERNAME:$USERNAME" /home/"$USERNAME"/Desktop 2>/dev/null || true
        chown -R "$USERNAME:$USERNAME" /home/"$USERNAME"/.config 2>/dev/null || true
        chown -R "$USERNAME:$USERNAME" /home/"$USERNAME"/Documents 2>/dev/null || true
        chmod +x /home/"$USERNAME"/.config/hypr/scripts/* /home/"$USERNAME"/.config/waybar/scripts/* 2>/dev/null || true
    fi
    chmod +x /etc/skel/.config/hypr/scripts/* /etc/skel/.config/waybar/scripts/* 2>/dev/null || true
    chmod 750 /etc/polkit-1/rules.d 2>/dev/null || true
    chmod 644 /etc/polkit-1/rules.d/*.rules 2>/dev/null || true
    chown -R root:polkitd /etc/polkit-1/rules.d 2>/dev/null || chown -R root:root /etc/polkit-1/rules.d 2>/dev/null || true
fi

# Nix configuration
mkdir -p /etc/nix
if [ -f /opt/nix.conf ]; then
    cp -f /opt/nix.conf /etc/nix/nix.conf
fi
if [ ! -d "/nix" ]; then
    mkdir -p /nix
fi
if [ -n "$USERNAME" ] && [ "$USERNAME" != "root" ]; then
    chown -R "$USERNAME:$USERNAME" /nix 2>/dev/null || true
fi
chmod 755 /nix 2>/dev/null || true
if [ ! -d "/nix/store" ]; then
    mkdir -p /nix/store
fi
if [ -n "$USERNAME" ] && [ "$USERNAME" != "root" ]; then
    chown -R "$USERNAME:$USERNAME" /nix/store 2>/dev/null || true
fi

# Sync shells
if command -v dag &>/dev/null || [ -x /usr/local/bin/dag ] || [ -x /usr/bin/dag ]; then
    DAG_BIN="$(command -v dag || echo /usr/local/bin/dag)"
    [ -x "$DAG_BIN" ] || DAG_BIN="/usr/bin/dag"
    "$DAG_BIN" dev sync-shells 2>/dev/null || true
    if [ -n "$USERNAME" ] && [ "$USERNAME" != "root" ] && id -u "$USERNAME" &>/dev/null; then
        su - "$USERNAME" -c "$DAG_BIN dev sync-shells" 2>/dev/null || true
    fi
fi

if [ "$EDITION" != "server" ]; then
    # Hide unwanted/developer desktop menu entries (dbus viewer, assistant, v4l2, etc.)
    for desktop_app in \
        assistant.desktop \
        qv4l2.desktop \
        qvidcap.desktop \
        bssh.desktop \
        bvnc.desktop \
        avahi-discover.desktop \
        linguist.desktop \
        designer.desktop \
        qdbusviewer.desktop \
        qdbusviewer-qt6.desktop \
        org.kde.qdbusviewer.desktop \
        org.kde.kuserfeedback-console.desktop \
        org.kde.kwrite.desktop \
        kwrite.desktop \
        google-chrome.desktop \
        io.github.dvlv.boxbuddyrs.desktop; do
        for app_dir in /usr/share/applications /usr/local/share/applications; do
            if [ -f "$app_dir/$desktop_app" ]; then
                if ! grep -q "^NoDisplay=" "$app_dir/$desktop_app"; then
                    echo "NoDisplay=true" >> "$app_dir/$desktop_app"
                else
                    sed -i 's/^NoDisplay=.*/NoDisplay=true/' "$app_dir/$desktop_app" 2>/dev/null || true
                fi
            fi
        done
    done

    # Completely remove KWrite binary and menu entries (Kate is the default editor)
    rm -f /usr/bin/kwrite
    rm -f /usr/share/applications/org.kde.kwrite.desktop /usr/share/applications/kwrite.desktop
    rm -f /usr/local/share/applications/org.kde.kwrite.desktop /usr/local/share/applications/kwrite.desktop

    # Disable KGpg and broken Discover PackageKit notifier autostart
    for autostart_file in /etc/xdg/autostart/org.kde.kgpg.desktop /etc/xdg/autostart/org.kde.discover.notifier.desktop; do
        if [ -f "$autostart_file" ]; then
            grep -q '^Hidden=' "$autostart_file" && sed -i 's/^Hidden=.*/Hidden=true/' "$autostart_file" || echo 'Hidden=true' >> "$autostart_file"
            grep -q '^X-GNOME-Autostart-enabled=' "$autostart_file" && sed -i 's/^X-GNOME-Autostart-enabled=.*/X-GNOME-Autostart-enabled=false/' "$autostart_file" || echo 'X-GNOME-Autostart-enabled=false' >> "$autostart_file"
        fi
    done

    # Clean duplicate default.desktop and hide incomplete GNOME sessions in GDM
    rm -f /usr/share/wayland-sessions/default.desktop 2>/dev/null || true
    if ! command -v gnome-control-center &>/dev/null; then
        for gs in /usr/share/wayland-sessions/gnome*.desktop /usr/share/xsessions/gnome*.desktop; do
            [ -f "$gs" ] || continue
            grep -q '^Hidden=' "$gs" && sed -i 's/^Hidden=.*/Hidden=true/' "$gs" || echo 'Hidden=true' >> "$gs"
        done
    fi

    # Ensure valid /etc/gdm/custom.conf exists (prevents gdm_settings_get_value assertion errors)
    if command -v gdm &>/dev/null && [ ! -f /etc/gdm/custom.conf ]; then
        mkdir -p /etc/gdm
        cat << 'EOF_GDM_CONF' > /etc/gdm/custom.conf
# GDM configuration storage
[daemon]
WaylandEnable=true
InitialSetupEnable=false

[security]

[xdmcp]

[chooser]

[debug]
EOF_GDM_CONF
        chmod 644 /etc/gdm/custom.conf
    fi

    # Update dconf system databases (GDM branding / login screen logo)
    if command -v dconf &>/dev/null; then
        dconf update 2>/dev/null || true
    fi

    # Ensure XDG menu definitions and symlinks exist for Dolphin / KDE applications
    mkdir -p /etc/xdg/menus
    if [ -f /etc/xdg/menus/arch-applications.menu ] && [ ! -f /etc/xdg/menus/applications.menu ]; then
        ln -sf arch-applications.menu /etc/xdg/menus/applications.menu
    elif [ -f /etc/xdg/menus/plasma-applications.menu ] && [ ! -f /etc/xdg/menus/applications.menu ]; then
        ln -sf plasma-applications.menu /etc/xdg/menus/applications.menu
    fi

    # Pre-build KSycoca database cache for Dolphin and application menus
    if command -v kbuildsycoca6 &>/dev/null; then
        echo "==> Pre-building KSycoca cache for Dolphin..."
        XDG_MENU_PREFIX=arch- kbuildsycoca6 --noincremental 2>/dev/null || true
        if [ -n "$USERNAME" ] && [ "$USERNAME" != "root" ] && id -u "$USERNAME" &>/dev/null; then
            su - "$USERNAME" -c "XDG_MENU_PREFIX=arch- kbuildsycoca6 --noincremental" 2>/dev/null || true
        fi
    fi
fi

# Ensure libcrypt.so.1 compatibility exists for legacy software, AppImages, and runtimes
if [ ! -e /usr/lib/libcrypt.so.1 ]; then
    if [ -f /usr/lib/libcrypt.so.2 ]; then
        ln -sf libcrypt.so.2 /usr/lib/libcrypt.so.1 2>/dev/null || true
    elif [ -f /usr/lib/libcrypt.so ]; then
        ln -sf libcrypt.so /usr/lib/libcrypt.so.1 2>/dev/null || true
    fi
fi
if [ -d /usr/lib32 ] && [ ! -e /usr/lib32/libcrypt.so.1 ]; then
    if [ -f /usr/lib32/libcrypt.so.2 ]; then
        ln -sf libcrypt.so.2 /usr/lib32/libcrypt.so.1 2>/dev/null || true
    elif [ -f /usr/lib32/libcrypt.so ]; then
        ln -sf libcrypt.so /usr/lib32/libcrypt.so.1 2>/dev/null || true
    fi
fi
ldconfig 2>/dev/null || true

# Configure modprobe blacklist to eliminate red i2c errors on boot (VirtualBox / PC)
mkdir -p /etc/modprobe.d
cat << 'EOF_MOD_BLACKLIST' > /etc/modprobe.d/blacklist.conf
# Blacklist uninitialized SMBus controllers to eliminate red boot errors (VirtualBox / PC)
blacklist i2c_piix4
blacklist sp5100_tco
EOF_MOD_BLACKLIST
chmod 644 /etc/modprobe.d/blacklist.conf 2>/dev/null || true

# Configure GDM to dismiss Plymouth before taking over display (avoid duplicate display-manager.service.d drop-in)
mkdir -p /etc/systemd/system/gdm.service.d
cat << 'EOF_GDM_PLYMOUTH' > /etc/systemd/system/gdm.service.d/plymouth-quit.conf
[Service]
ExecStartPre=-/usr/bin/plymouth --wait quit
EOF_GDM_PLYMOUTH
rm -rf /etc/systemd/system/display-manager.service.d 2>/dev/null || true

# Ensure gdm user has DRM/KMS groups and owned home state directory
if id -u gdm &>/dev/null; then
    usermod -a -G video,render,input gdm 2>/dev/null || true
    mkdir -p /var/lib/gdm
    chown -R gdm:gdm /var/lib/gdm 2>/dev/null || true
    chmod 0750 /var/lib/gdm 2>/dev/null || true
fi

# Configure Plymouth boot splash hook and theme
if command -v plymouth-set-default-theme &>/dev/null; then
    plymouth-set-default-theme gopios 2>/dev/null || true
fi

# Clean live installer auto-run files from installed system
rm -f /etc/xdg/autostart/gopios-installer-autorun.desktop 2>/dev/null || true
rm -f /etc/skel/.config/autostart/gopios-installer-autorun.desktop 2>/dev/null || true
rm -f /home/*/.config/autostart/gopios-installer-autorun.desktop 2>/dev/null || true
rm -f /etc/profile.d/gopios-autorun.sh 2>/dev/null || true
rm -f /usr/local/bin/gopios-autorun-installer 2>/dev/null || true

echo "Setup complete!"