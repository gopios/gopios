#!/bin/bash
set -e

# Apply GopiOS custom source tree over the installed packages (branding, themes, wallpapers, DAG, configs)
if [ -d /root/gopios_src ]; then
    echo "==> Overlaying GopiOS customizations from /root/gopios_src..."
    cp -a /root/gopios_src/. /
    rm -rf /root/gopios_src
    ldconfig 2>/dev/null || true
fi

# Ensure edition placeholder is resolved if any file was overlaid
if [ -f /etc/gopios-edition ]; then
    LIVE_EDITION="$(cat /etc/gopios-edition | tr -d '[:space:]')"
    if [ -n "$LIVE_EDITION" ]; then
        for f in /root/install.sh /root/setup-gopios.sh /root/src/root/install.sh /root/src/root/setup-gopios.sh; do
            if [ -f "$f" ]; then
                sed -i "s/EDITION_PLACEHOLDER/${LIVE_EDITION}/g" "$f" 2>/dev/null || true
            fi
        done
    fi
fi

# Configure Plymouth boot splash theme
if command -v plymouth-set-default-theme &>/dev/null; then
    echo "==> Setting Plymouth default theme to gopios..."
    plymouth-set-default-theme gopios 2>/dev/null || true
fi

# Harden archiso initramfs hook with Ventoy, label resolution, UUID fallback, and device scanner
if [ -f /usr/lib/initcpio/hooks/archiso ]; then
    echo "==> Patching archiso hook for Ventoy, LABEL=GOPI, and device scanning..."
    python3 - << 'HOOK_PATCH_EOF'
import re

with open('/usr/lib/initcpio/hooks/archiso', 'r') as f:
    content = f.read()

search_func = '''_search_for_archisodevice() {
    local retries=15
    local ldev

    while [ "$retries" -gt 0 ]; do
        # 1. Check Ventoy device-mapper
        if [ -b "/dev/mapper/ventoy" ]; then
            archisodevice="/dev/mapper/ventoy"
            return 0
        fi

        # 2. Check /dev/disk/by-label/ARCHISOLABEL
        if [ -n "$archisolabel" ] && [ -b "/dev/disk/by-label/${archisolabel}" ]; then
            archisodevice="/dev/disk/by-label/${archisolabel}"
            return 0
        fi

        # 3. Direct blkid query for filesystem label (GOPI)
        if [ -n "$archisolabel" ]; then
            ldev="$(blkid -L "${archisolabel}" 2>/dev/null || blkid -lt "LABEL=${archisolabel}" -o device 2>/dev/null)"
            if [ -n "$ldev" ] && [ -b "$ldev" ]; then
                archisodevice="$ldev"
                return 0
            fi
            if [ "${archisolabel}" != "GOPI" ]; then
                ldev="$(blkid -L "GOPI" 2>/dev/null || blkid -lt "LABEL=GOPI" -o device 2>/dev/null)"
                if [ -n "$ldev" ] && [ -b "$ldev" ]; then
                    archisodevice="$ldev"
                    return 0
                fi
            fi
        fi

        # 4. Ventoy Normal Mode resolution: locate partition labeled 'Ventoy'
        local vtoy_dev
        vtoy_dev="$(blkid -L "Ventoy" 2>/dev/null || blkid -L "VENTOY" 2>/dev/null || blkid -L "ventoy" 2>/dev/null || blkid -lt "LABEL=Ventoy" -o device 2>/dev/null)"
        if [ -n "$vtoy_dev" ] && [ -b "$vtoy_dev" ]; then
            mkdir -p /run/archiso/img_dev
            if mount -o 'x-initrd.mount' -r "$vtoy_dev" /run/archiso/img_dev 2>/dev/null; then
                local isofile loop_dev
                for isofile in /run/archiso/img_dev/*.iso /run/archiso/img_dev/*/*.iso /run/archiso/img_dev/*/*/*.iso; do
                    [ -f "$isofile" ] || continue
                    loop_dev="$(losetup --find --show --read-only "$isofile" 2>/dev/null)"
                    if [ -n "$loop_dev" ] && [ -b "$loop_dev" ]; then
                        if [ "$(blkid -s LABEL -o value "$loop_dev" 2>/dev/null)" = "${archisolabel:-GOPI}" ]; then
                            export archisodevice="$loop_dev"
                            return 0
                        fi
                        losetup -d "$loop_dev" 2>/dev/null || true
                    fi
                done
                umount /run/archiso/img_dev 2>/dev/null || true
            fi
        fi

        sleep 1
        retries=$((retries - 1))
    done

    return 1
}'''

# Replace vanilla _search_for_archisodevice implementation
content = re.sub(r'_search_for_archisodevice\(\) \{.*?\n\}', search_func, content, flags=re.DOTALL)

mnt_search = '''_mnt_dev() {
    local dev="${1}"
    local mnt="${2}"
    local flg="${3}"
    local opts="${4}"
    local resolved_dev rootdelay

    if [ ! -b "$dev" ]; then
        _search_for_archisodevice
        if [ -b "$archisodevice" ]; then
            dev="$archisodevice"
        fi
    fi'''
content = re.sub(r'_mnt_dev\(\) \{\s+local dev="\$\{1\}".*?local resolved_dev rootdelay', mnt_search, content, flags=re.DOTALL)

handler_search = '''archiso_mount_handler() {
    local newroot="${1}"
    local sigfile cms_sigfile fs_img fs_img_size iso_blockdev

    if [ ! -b "$archisodevice" ]; then
        _search_for_archisodevice
    fi'''
content = re.sub(r'archiso_mount_handler\(\) \{\s+local newroot="\$\{1\}".*?if \[ -n "\$archisosearchfilename" \]; then\s+_search_for_archisodevice\s+fi', handler_search, content, flags=re.DOTALL)

# Ensure Plymouth dismisses immediately if an error occurs so error messages and shell are visible
content = re.sub(r'(\blaunch_interactive_shell\b)', r'{ command -v plymouth >/dev/null 2>&1 && plymouth --wait quit 2>/dev/null || true; \1; }', content)

with open('/usr/lib/initcpio/hooks/archiso', 'w') as f:
    f.write(content)
HOOK_PATCH_EOF
fi

# Ensure all DKMS modules (including nvidia) are built for the installed kernel
if command -v dkms &>/dev/null; then
    echo "==> Building DKMS modules for installed kernels..."
    dkms autoinstall 2>/dev/null || true
fi

# Regenerate initramfs so it embeds the GopiOS theme, logo, early KMS modules, and Ventoy fix
echo "==> Generating initramfs with GopiOS Plymouth boot splash and Ventoy fix..."
mkinitcpio -P || true

# Preserve kernel and microcodes before mkarchiso cleans /boot (omit duplicate initramfs to save ~100MB in SquashFS)
echo "==> Preserving kernel and microcodes in /usr/lib/gopios_boot_backup..."
mkdir -p /usr/lib/gopios_boot_backup
for boot_file in /boot/vmlinuz* /boot/*ucode*; do
    if [ -f "$boot_file" ]; then
        cp -a "$boot_file" /usr/lib/gopios_boot_backup/
    fi
done
rm -f /usr/lib/gopios_boot_backup/initramfs* 2>/dev/null || true

# Set live system hostname and hosts
echo "gopios" > /etc/hostname
cat << 'INNER_EOF' > /etc/hosts
127.0.0.1   localhost
::1         localhost
127.0.1.1   gopios.localdomain gopios
INNER_EOF
chmod 644 /etc/hostname /etc/hosts

# Configure system timezone to UTC
echo "==> Configuring default timezone to UTC..."
echo "UTC" > /etc/timezone
ln -sf ../usr/share/zoneinfo/UTC /etc/localtime

# Configure system locale
echo "en_US.UTF-8 UTF-8" > /etc/locale.gen
locale-gen 2>/dev/null || true
echo "LANG=en_US.UTF-8" > /etc/locale.conf
chmod 644 /etc/locale.conf

# Apply GopiOS lsb-release branding
cat << 'INNER_EOF' > /etc/lsb-release
DISTRIB_ID="gopios"
DISTRIB_RELEASE="2.5.4"
DISTRIB_DESCRIPTION="GopiOS 2.5.4"
DISTRIB_CODENAME="gopios"
INNER_EOF
chmod 644 /etc/lsb-release

# Ensure OS release branding is present in both /etc and /usr/lib
mkdir -p /usr/lib
cp -f /etc/os-release /usr/lib/os-release 2>/dev/null || true

# Ensure all system users defined by installed packages are populated
systemd-sysusers 2>/dev/null || true

# Ensure live user 'u1' exists with standard groups and valid shell
if ! id -u u1 &>/dev/null; then
    useradd -m -u 1000 -g users -G wheel,video,audio,storage,optical,network,power,input,render -s /usr/bin/bash u1 2>/dev/null || useradd -m -G wheel -s /usr/bin/bash u1
fi
usermod -s /usr/bin/bash u1 2>/dev/null || true
usermod -a -G wheel,video,audio,storage,optical,network,power,input,render u1 2>/dev/null || true
for opt_grp in kvm vboxusers; do
    getent group "$opt_grp" >/dev/null 2>&1 && usermod -a -G "$opt_grp" u1 2>/dev/null || true
done
passwd -d u1 2>/dev/null || true
passwd -d root 2>/dev/null || true

# Blacklist uninitialized SMBus controllers to eliminate red boot errors (VirtualBox / PC)
mkdir -p /etc/modprobe.d
cat << 'INNER_EOF' > /etc/modprobe.d/blacklist.conf
# Blacklist uninitialized SMBus controllers to eliminate red boot errors (VirtualBox / PC)
blacklist i2c_piix4
blacklist sp5100_tco
INNER_EOF
chmod 644 /etc/modprobe.d/blacklist.conf

# Enable passwordless sudo for wheel group and live user u1
mkdir -p /etc/sudoers.d
cat << 'INNER_EOF' > /etc/sudoers.d/10-wheel-nopasswd
%wheel ALL=(ALL:ALL) NOPASSWD: ALL
u1 ALL=(ALL:ALL) NOPASSWD: ALL
INNER_EOF
chmod 0440 /etc/sudoers.d/10-wheel-nopasswd

# Setup AppImages directory permissions (sticky bit allows all users to write/run)
mkdir -p /opt/appimages
chmod 1777 /opt/appimages

# Ensure system-wide ble.sh cache/run directories have world-writable sticky permissions
if [ -d /usr/share/blesh ]; then
    mkdir -p /usr/share/blesh/cache.d /usr/share/blesh/run
    chmod 1777 /usr/share/blesh/cache.d /usr/share/blesh/run 2>/dev/null || true
fi

# Expose virtiofsd on PATH for rootless Claude Desktop (Cowork VM) via DAG
if [ -x /usr/lib/virtiofsd ] && [ ! -e /usr/bin/virtiofsd ]; then
    ln -sf ../lib/virtiofsd /usr/bin/virtiofsd
fi

# Enable essential system services
systemctl enable NetworkManager.service systemd-timesyncd.service systemd-resolved.service bluetooth.service 2>/dev/null || true
# Disable systemd-networkd to prevent 120s wait-online boot timeout conflicting with NetworkManager
systemctl disable systemd-networkd.service systemd-networkd.socket systemd-networkd-wait-online.service 2>/dev/null || true
rm -f /etc/systemd/system/multi-user.target.wants/systemd-networkd.service \
      /etc/systemd/system/sockets.target.wants/systemd-networkd.socket \
      /etc/systemd/system/network-online.target.wants/systemd-networkd-wait-online.service 2>/dev/null || true
mkdir -p /etc/nix
if [ -f /opt/nix.conf ]; then
    cp -f /opt/nix.conf /etc/nix/nix.conf
fi
systemctl enable nix-daemon.service 2>/dev/null || true
systemctl enable zram-swap.service 2>/dev/null || true
systemctl enable podman.socket 2>/dev/null || true
systemctl enable fstrim.timer paccache.timer 2>/dev/null || true
systemctl enable cups.socket 2>/dev/null || true

# Configure Live Graphical Desktop (GDM / SDDM) and automatic login for u1
DM_ENABLED=0
if command -v gdm &>/dev/null; then
    echo "==> Configuring Live Graphical Desktop with GDM..."
    systemctl set-default graphical.target 2>/dev/null || true
    systemctl enable gdm.service 2>/dev/null || true
    ln -sf /usr/lib/systemd/system/graphical.target /etc/systemd/system/default.target
    ln -sf /usr/lib/systemd/system/gdm.service /etc/systemd/system/display-manager.service
    
    # Ensure gdm user has hardware DRM/KMS access and owned home state directory
    if id -u gdm &>/dev/null; then
        usermod -a -G video,render,input gdm 2>/dev/null || true
    fi
    mkdir -p /var/lib/gdm
    chown -R gdm:gdm /var/lib/gdm 2>/dev/null || true
    chmod 0750 /var/lib/gdm 2>/dev/null || true

    # Ensure Plymouth exits cleanly and waits for DRM release before GDM starts
    mkdir -p /etc/systemd/system/gdm.service.d
    cat << 'INNER_EOF' > /etc/systemd/system/gdm.service.d/plymouth-quit.conf
[Service]
ExecStartPre=-/usr/bin/plymouth --wait quit
INNER_EOF
    rm -rf /etc/systemd/system/display-manager.service.d 2>/dev/null || true

    # Configure GDM automatic login for live user u1
    mkdir -p /etc/gdm
    cat << 'INNER_EOF' > /etc/gdm/custom.conf
# GDM configuration storage
[daemon]
AutomaticLoginEnable=true
AutomaticLogin=u1
WaylandEnable=true
InitialSetupEnable=false

[security]

[xdmcp]

[chooser]

[debug]
Enable=true
INNER_EOF
    DM_ENABLED=1
fi

if command -v sddm &>/dev/null; then
    echo "==> Configuring SDDM settings..."
    if [ "$DM_ENABLED" -eq 0 ]; then
        systemctl set-default graphical.target 2>/dev/null || true
        systemctl enable sddm.service 2>/dev/null || true
        ln -sf /usr/lib/systemd/system/graphical.target /etc/systemd/system/default.target
        ln -sf /usr/lib/systemd/system/sddm.service /etc/systemd/system/display-manager.service
        DM_ENABLED=1
    fi
    
    # Determine default desktop session (hyprland if plasma is missing, or plasma)
    LIVE_SESSION="plasma"
    if [ ! -f /usr/share/wayland-sessions/plasma.desktop ] && [ -f /usr/share/wayland-sessions/hyprland.desktop ]; then
        LIVE_SESSION="hyprland"
    fi

    # Configure SDDM automatic login for live user u1
    mkdir -p /etc/sddm.conf.d
    cat << INNER_EOF > /etc/sddm.conf.d/autologin.conf
[Autologin]
User=u1
Session=${LIVE_SESSION}.desktop
Relogin=false
INNER_EOF
fi

# Harden SSH configuration (do not enable sshd or permit root/empty passwords by default on desktop)
rm -f /etc/ssh/sshd_config.d/permitroot.conf 2>/dev/null || true
mkdir -p /etc/ssh/sshd_config.d
cat << 'INNER_EOF' > /etc/ssh/sshd_config.d/10-gopios-hardening.conf
PermitRootLogin no
PermitEmptyPasswords no
INNER_EOF
chmod 644 /etc/ssh/sshd_config.d/10-gopios-hardening.conf
systemctl disable sshd.service 2>/dev/null || true

# Enable host firewall (UFW) by default (deny incoming, allow outgoing)
if [ -f /etc/ufw/ufw.conf ]; then
    sed -i 's/^ENABLED=.*/ENABLED=yes/' /etc/ufw/ufw.conf 2>/dev/null || true
    systemctl enable ufw.service 2>/dev/null || true
fi

# Enable AccountsService daemon explicitly to prevent race conditions during DM autologin
systemctl enable accounts-daemon.service 2>/dev/null || true

# Configure console gettys and autologin
mkdir -p /etc/systemd/system/getty.target.wants
if [ "$DM_ENABLED" -ne 0 ]; then
    # In graphical mode, keep TTY gettys on-demand so they do not steal active VT from graphical session
    rm -f /etc/systemd/system/getty.target.wants/getty@tty*.service 2>/dev/null || true
    # Remove console profile autorun so it does not hijack SDDM/Wayland login shell on tty1
    rm -f /etc/profile.d/gopios-autorun.sh 2>/dev/null || true
else
    # In headless/server mode, ensure TTY1 autologin is active so installer autoruns on console
    mkdir -p /etc/systemd/system/getty@tty1.service.d
    cat << 'INNER_EOF' > /etc/systemd/system/getty@tty1.service.d/autologin.conf
[Service]
ExecStart=
ExecStart=-/sbin/agetty -o '-p -f -- \\u' --noclear --autologin root - $TERM
INNER_EOF
    ln -sf /usr/lib/systemd/system/getty@.service /etc/systemd/system/getty.target.wants/getty@tty1.service 2>/dev/null || true
fi
# Do not statically enable serial-getty@ttyS0 with root autologin (prevents security exposure and 10s agetty crash loop)
rm -f /etc/systemd/system/getty.target.wants/serial-getty@ttyS0.service 2>/dev/null || true
rm -rf /etc/systemd/system/serial-getty@ttyS0.service.d 2>/dev/null || true

# Ensure default wayland session points to plasma or hyprland
LIVE_SESSION="plasma"
if [ ! -f /usr/share/wayland-sessions/plasma.desktop ] && [ -f /usr/share/wayland-sessions/hyprland.desktop ]; then
    LIVE_SESSION="hyprland"
fi

# Avoid duplicate default.desktop symlink in GDM session menu and hide incomplete GNOME sessions
rm -f /usr/share/wayland-sessions/default.desktop 2>/dev/null || true
if ! command -v gnome-control-center &>/dev/null; then
    for gs in /usr/share/wayland-sessions/gnome*.desktop /usr/share/xsessions/gnome*.desktop; do
        [ -f "$gs" ] || continue
        grep -q '^Hidden=' "$gs" && sed -i 's/^Hidden=.*/Hidden=true/' "$gs" || echo 'Hidden=true' >> "$gs"
    done
fi

# Disable broken Discover PackageKit notifier and KGpg login autostart
for autostart_file in /etc/xdg/autostart/org.kde.discover.notifier.desktop /etc/xdg/autostart/org.kde.kgpg.desktop; do
    if [ -f "$autostart_file" ]; then
        grep -q '^Hidden=' "$autostart_file" && sed -i 's/^Hidden=.*/Hidden=true/' "$autostart_file" || echo 'Hidden=true' >> "$autostart_file"
        grep -q '^X-GNOME-Autostart-enabled=' "$autostart_file" && sed -i 's/^X-GNOME-Autostart-enabled=.*/X-GNOME-Autostart-enabled=false/' "$autostart_file" || echo 'X-GNOME-Autostart-enabled=false' >> "$autostart_file"
    fi
done

# Configure AccountsService and .dmrc for default desktop session
mkdir -p /var/lib/AccountsService/users
chmod 700 /var/lib/AccountsService/users
cat << INNER_EOF > /var/lib/AccountsService/users/u1
[User]
Session=${LIVE_SESSION}
SessionType=wayland
XSession=${LIVE_SESSION}
Icon=/usr/share/pixmaps/faces/user-generic.png
SystemAccount=false
INNER_EOF
chmod 600 /var/lib/AccountsService/users/u1
chown -R root:root /var/lib/AccountsService

cat << INNER_EOF > /etc/skel/.dmrc
[Desktop]
Session=${LIVE_SESSION}
INNER_EOF

# Update dconf system databases (GDM branding logo / wallpaper)
if command -v dconf &>/dev/null; then
    dconf update 2>/dev/null || true
fi

# Disable unused atop timer and avoid unconditionally loading droidcam/v4l2loopback kernel modules at boot
systemctl disable atop-rotate.timer 2>/dev/null || true
rm -f /etc/systemd/system/timers.target.wants/atop-rotate.timer 2>/dev/null || true
rm -f /etc/modules-load.d/v4l2loopback.conf 2>/dev/null || true
if [ -f /etc/modules-load.d/droidcam.conf ]; then
    sed -i -E 's/^([^#])/#\1/' /etc/modules-load.d/droidcam.conf 2>/dev/null || true
fi

# Configure user systemd presets cleanly (99-default.preset has disable *; only PipeWire/WirePlumber/gpg-agent enabled)
rm -rf /etc/systemd/user/*.target.wants /etc/systemd/user/sockets.target.wants /etc/systemd/user/timers.target.wants 2>/dev/null || true
systemctl --global preset-all 2>/dev/null || true
systemctl --global enable pipewire.socket pipewire.service pipewire-pulse.socket pipewire-pulse.service wireplumber.service 2>/dev/null || true
systemctl --global disable waybar.service hypridle.service mako.service fluidsynth.service podman.service 2>/dev/null || true
rm -f /etc/systemd/user/graphical-session.target.wants/waybar.service 2>/dev/null || true
rm -f /etc/systemd/user/graphical-session.target.wants/hypridle.service 2>/dev/null || true
rm -f /etc/systemd/user/graphical-session.target.wants/mako.service 2>/dev/null || true

# Use safe Dolphin default (prompt before executing clicked scripts)
mkdir -p /etc/xdg /home/u1/.config /etc/skel/.config
cat << 'INNER_EOF' > /etc/xdg/kiorc
[Executable scripts]
behaviourOnLaunch=alwaysAsk
INNER_EOF
cp -f /etc/xdg/kiorc /home/u1/.config/kiorc
cp -f /etc/xdg/kiorc /etc/skel/.config/kiorc

# Ensure XDG menu definitions and symlinks exist for Dolphin and KDE applications
mkdir -p /etc/xdg/menus
if [ -f /etc/xdg/menus/arch-applications.menu ] && [ ! -f /etc/xdg/menus/applications.menu ]; then
    ln -sf arch-applications.menu /etc/xdg/menus/applications.menu
elif [ -f /etc/xdg/menus/plasma-applications.menu ] && [ ! -f /etc/xdg/menus/applications.menu ]; then
    ln -sf plasma-applications.menu /etc/xdg/menus/applications.menu
fi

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
                sed -i 's/^NoDisplay=.*/NoDisplay=true/' "$app_dir/$desktop_app"
            fi
        fi
    done
done

# Completely remove KWrite binary and menu entries (Kate is the default editor)
rm -f /usr/bin/kwrite
rm -f /usr/share/applications/org.kde.kwrite.desktop /usr/share/applications/kwrite.desktop
rm -f /usr/local/share/applications/org.kde.kwrite.desktop /usr/local/share/applications/kwrite.desktop

# Pre-build KSycoca database cache for Dolphin and application menus
if command -v kbuildsycoca6 &>/dev/null; then
    echo "==> Pre-building KSycoca cache for Dolphin..."
    XDG_MENU_PREFIX=arch- kbuildsycoca6 --noincremental 2>/dev/null || true
    if id -u u1 &>/dev/null; then
        su - u1 -c "XDG_MENU_PREFIX=arch- kbuildsycoca6 --noincremental" 2>/dev/null || true
    fi
fi

# Ensure install-gopios binary exists in both /usr/local/bin and /usr/bin
if [ -f /usr/local/bin/install-gopios ] && [ ! -f /usr/bin/install-gopios ]; then
    ln -sf /usr/local/bin/install-gopios /usr/bin/install-gopios
elif [ -f /usr/bin/install-gopios ] && [ ! -f /usr/local/bin/install-gopios ]; then
    ln -sf /usr/bin/install-gopios /usr/local/bin/install-gopios
fi
chmod 755 /usr/local/bin/install-gopios /usr/bin/install-gopios 2>/dev/null || true

# Ensure Install-GopiOS.desktop is present in application menus and desktop
mkdir -p /usr/share/applications /home/u1/.local/share/applications /etc/skel/.local/share/applications /home/u1/Desktop /etc/skel/Desktop
if [ -f /usr/share/applications/Install-GopiOS.desktop ]; then
    cp -f /usr/share/applications/Install-GopiOS.desktop /home/u1/Desktop/Install-GopiOS.desktop
    cp -f /usr/share/applications/Install-GopiOS.desktop /etc/skel/Desktop/Install-GopiOS.desktop
    cp -f /usr/share/applications/Install-GopiOS.desktop /home/u1/.local/share/applications/Install-GopiOS.desktop
    cp -f /usr/share/applications/Install-GopiOS.desktop /etc/skel/.local/share/applications/Install-GopiOS.desktop
fi

# Ensure gopios-installer-autorun.desktop is present in autostart locations
mkdir -p /etc/xdg/autostart /home/u1/.config/autostart /etc/skel/.config/autostart
if [ -f /etc/xdg/autostart/gopios-installer-autorun.desktop ]; then
    cp -f /etc/xdg/autostart/gopios-installer-autorun.desktop /home/u1/.config/autostart/gopios-installer-autorun.desktop
    cp -f /etc/xdg/autostart/gopios-installer-autorun.desktop /etc/skel/.config/autostart/gopios-installer-autorun.desktop
    chmod 755 /etc/xdg/autostart/gopios-installer-autorun.desktop /home/u1/.config/autostart/gopios-installer-autorun.desktop /etc/skel/.config/autostart/gopios-installer-autorun.desktop 2>/dev/null || true
fi

# Ensure user desktop directory and launcher permissions
cp -a /etc/skel/. /home/u1/ 2>/dev/null || true
chmod 755 /home/u1/Desktop/*.desktop /etc/skel/Desktop/*.desktop 2>/dev/null || true
chmod +x /etc/skel/.config/hypr/scripts/* /etc/skel/.config/waybar/scripts/* /home/u1/.config/hypr/scripts/* /home/u1/.config/waybar/scripts/* /root/src/etc/skel/.config/hypr/scripts/* /root/src/etc/skel/.config/waybar/scripts/* 2>/dev/null || true
chmod +x /root/install.sh /usr/local/bin/* /usr/bin/install-gopios /usr/bin/dag /usr/bin/google-chrome /usr/bin/onlyoffice /usr/bin/desktopeditors /usr/bin/appimage-pool /usr/bin/hyprland-share-picker /usr/bin/windows-installer /usr/local/bin/windows-installer /usr/bin/android-installer /usr/local/bin/android-installer /usr/lib/systemd/user-environment-generators/90-gopios-gpu-priority /etc/xdg/plasma-workspace/env/90-gopios-gpu-priority.sh /opt/*.sh 2>/dev/null || true
chmod 755 /usr/bin/dag /usr/local/bin/dag /usr/bin/install-gopios /usr/local/bin/install-gopios /usr/bin/hyprland-share-picker /usr/bin/windows-installer /usr/local/bin/windows-installer /usr/bin/android-installer /usr/local/bin/android-installer 2>/dev/null || true
[ -f /root/src/usr/bin/hyprland-share-picker ] && chmod 755 /root/src/usr/bin/hyprland-share-picker 2>/dev/null || true

# Trust desktop launchers via GIO metadata
if command -v gio &>/dev/null; then
    gio set /home/u1/Desktop/*.desktop metadata::trusted true 2>/dev/null || true
    gio set /etc/skel/Desktop/*.desktop metadata::trusted true 2>/dev/null || true
fi

chmod 0750 /home/u1 2>/dev/null || true
chmod 0644 /home/u1/.dmrc /etc/skel/.dmrc 2>/dev/null || true
chown -R 1000:1000 /home/u1 2>/dev/null || true
chown -R gdm:gdm /var/lib/gdm 2>/dev/null || true
chmod 750 /etc/polkit-1/rules.d 2>/dev/null || true
chmod 644 /etc/polkit-1/rules.d/*.rules 2>/dev/null || true
chown -R root:polkitd /etc/polkit-1/rules.d 2>/dev/null || chown -R root:root /etc/polkit-1/rules.d 2>/dev/null || true

# Initialize Pacman keyring for live system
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

# Clean package cache and dkms build artifacts in live image to keep SFS size minimal
rm -rf /var/cache/pacman/pkg/* /tmp/* /var/lib/dkms/*/*/build 2>/dev/null || true

# Strip unused non-English locales and documentation to minimize SquashFS size
echo "==> Stripping unused locales and documentation..."
if [ -d /usr/share/locale ]; then
    find /usr/share/locale -mindepth 1 -maxdepth 1 ! -name 'en*' ! -name 'locale.alias' -exec rm -rf {} + 2>/dev/null || true
fi
if [ -d /usr/share/help ]; then
    find /usr/share/help -mindepth 1 -maxdepth 1 ! -name 'C' ! -name 'en*' -exec rm -rf {} + 2>/dev/null || true
fi
if [ -d /usr/share/doc ]; then
    find /usr/share/doc -mindepth 1 -maxdepth 1 ! -name 'gopios' -exec rm -rf {} + 2>/dev/null || true
fi
if [ -d /usr/share/man ]; then
    find /usr/share/man -mindepth 1 -maxdepth 1 ! -name 'man*' -exec rm -rf {} + 2>/dev/null || true
fi
