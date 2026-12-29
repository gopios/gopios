# What's New in GopiOS 2.5.1

GopiOS 2.5.1 introduces a major architectural leap forward, transitioning from traditional package-by-package installation to a modern **Direct-Copy Image Architecture (SquashFS)**, completely retiring **GRUB** in favor of **systemd-boot**, and delivering a guaranteed 100% offline installation experience.

---

## 🚀 1. Direct-Copy Image Architecture (Replacing Pacstrap)

### The Problem with the Old Method
Previously, the installer executed `pacstrap` inside the live installer environment to unpack **1,360 individual package archives** one-by-one, execute hundreds of ALPM post-install triggers (`mkinitcpio`, `glib-compile-schemas`, `fc-cache`, etc.), and copy 3.3 GB of `.pkg.tar.zst` files into the target drive's cache. This resulted in an 8–10+ minute installation time, high write amplification, and susceptibility to keyring or signature timeouts.

### The New Architecture
In GopiOS 2.5.1, the entire target operating system is **pre-built and pre-configured during ISO creation** into a golden, high-compression SquashFS rootfs image (`rootfs.sfs`). 

During installation:
1. The installer partitions and formats the drive.
2. `unsquashfs -percentage` extracts the entire pre-built system directly to `/mnt` using multi-threaded decompression.
3. Post-install configuration (`genfstab`, user credentials, `bootctl`) completes in seconds.

### ⏱️ Installation Comparison

| Metric / Feature | Old Method (`pacstrap`) | New Method (Direct SquashFS Copy) |
|---|---|---|
| **Installation Time** | **8 – 10+ minutes** | **30 – 60 seconds** *(10x faster!)* |
| **Install-time Dependencies** | Requires `pacman`, `pacstrap`, keyring, pacman.conf | **Zero** (no pacman needed to install) |
| **Target Disk Write Overhead** | ~12+ GB (Cache copy + extraction + hook writes) | **~5.5 GB** (Direct extraction from image) |
| **Failure Points** | Keyring sync, PGP signatures, network timeouts | **Virtually Zero** (bulletproof sequential extraction) |
| **Target System Pacman** | Standard Arch database | **100% Authentic Arch Database** (`/var/lib/pacman/` pre-populated) |
| **Progress UX** | Long pauses during prep; 1,360-step loop | Smooth, real-time 0–100% gauge via `unsquashfs` |
| **ISO Size Efficiency** | ~3.5 GB (1,360 loose `.pkg.tar.zst` files) | **~2.4 – 2.8 GB** (single zstd-compressed SquashFS image) |

> [!NOTE]
> Because `/var/lib/pacman/` is pre-populated inside the golden rootfs image, the installed GopiOS system is 100% identical to a system installed via pacman. Future updates (`pacman -Syu`, `pacman -S`) work normally with full dependency tracking.

---

## ⚡ 2. GRUB Removal & Modernization with systemd-boot

Legacy GRUB bootloader components have been completely removed in GopiOS 2.5.1 in favor of native **systemd-boot** for UEFI installations.

### Key Benefits of Removing GRUB

1. **Blazing Fast Boot Speeds**:
   - `systemd-boot` has virtually zero bootloader latency (< 0.5s) compared to GRUB's slow module loading, disk probing, and menu initialization.
2. **Immunity to Bootloader Breakages**:
   - Eliminates the fragile, 500-line `/etc/grub.d/` shell scripts and `grub-mkconfig`.
   - Protects GopiOS from upstream GRUB regressions that have historically caused unbootable systems across the Arch ecosystem.
3. **Clean, Declarative Configuration**:
   - Boot entries are simple drop-in files (`/boot/loader/entries/gopios.conf`):
     ```ini
     title   GopiOS
     linux   /vmlinuz-linux
     initrd  /initramfs-linux.img
     options root=LABEL=gopios rw quiet splash
     ```
4. **Lightweight & Zero Bloat**:
   - Built directly into `systemd` (already present on every system).
   - Replaces over 35 MB of GRUB binary modules, fonts, and theme engines with a native EFI binary of less than 200 KB.

---

## 🔒 3. Strictly Offline Installation (Zero Fallback Logic)

- **Pure Local Repositories**: Installer pacman configurations point strictly to local storage (`file:///root/repo/packages`), with all remote fallbacks eliminated for clean, straight logic.
- **Keyring & Signature Isolation**: Defaulted to `SigLevel = Never` for the installer environment so uninitialized keyrings and missing keyserver connectivity cannot stall offline installations. Keyrings for the target OS are initialized during post-install for future updates.
- **Resumption & Cache Fixes**: Added automatic `.part` and `.sig` cleanup to avoid HTTP Range-request incompatibility with lightweight local servers.

---

## 📦 4. Package Ecosystem & Modernization

- **Obsolete Package Name Replacements**:
  - `dnsutils` ➔ `bind`
  - `kwrite` ➔ `kate`
  - `exa` ➔ `eza`
  - `python3` ➔ `python`
- **Complete Dependency Resolution**:
  - Repository now contains **1,360 packages** (~3.3 GB), ensuring all recursive dependencies for Plasma Desktop, graphics drivers, development tools, and multimedia utilities are bundled.

---

## 🖥️ 5. Installer UX & Dialog Enhancements

- **Real-Time Stage Feedback**: Added granular progress reporting during disk wipe, partitioning, formatting, mounting, image extraction, and configuration.
- **Native Gauge Integration**: `unsquashfs -percentage` streams integer percentages directly into `dialog --gauge` for a smooth, fluid progress bar.
- **UEFI ESP Standard**: Auto-creates a 700 MB FAT32 ESP partition and aligns the root ext4 partition with `LABEL=gopios`.

---

## 💾 6. Smart Partitioning & Free Space Installation (Dual-Boot)

- **Unallocated Free Space Detection**: Automatically inspects the selected disk for available contiguous free space without requiring destructive repartitioning.
- **Safe Dual-Boot Installation**: If free space ($\ge$ 10 GiB) is detected alongside existing partitions (such as Windows or other Linux distributions), the user is prompted to choose between:
  - **Use Free Space**: Preserves existing partitions and user data, slicing a dedicated 700 MB FAT32 ESP and ext4 root partition entirely within unallocated space.
  - **Erase Entire Drive**: Formats the full drive, completely wiping all existing data.
- **Automatic Windows Boot Manager Discovery**: In dual-boot mode, existing Windows EFI partitions are auto-detected and integrated into `systemd-boot`, with a 5-second menu timeout for seamless operating system selection at boot.

---

## 🔐 7. Full-Disk Encryption with LUKS2 & User Password

- **Seamless Install-Time Encryption**: Prompts the user during installation to optionally encrypt the root filesystem using **LUKS2 (Linux Unified Key Setup)**.
- **Unified Password Management**: Reuses the user's secure account password as the LUKS unlocking passphrase, eliminating the need to manage multiple boot credentials.
- **Automated Early Boot Decryption**: Integrates `sd-encrypt` into `/etc/mkinitcpio.conf` and dynamically configures kernel boot parameters (`rd.luks.name=<UUID>=cryptroot`) in `systemd-boot` entries.
- **Physical Data Security**: Secures all user files, application state, and root data against unauthorized offline physical access while maintaining an unencrypted FAT32 ESP for clean firmware booting.

---

## 🎨 8. GDM Login Screen Branding & Package Optimization

- **GDM Login Screen GopiOS Branding**: Configured GDM dconf database profile (`org.gnome.login-screen logo`) and system pixmaps/icons so the GopiOS logo is displayed prominently on the login screen instead of the default Arch Linux logo.
- **Application & Package Pruning**: Dropped redundant and conflicting packages (`rust` in favor of `rustup`, `bluefish`, `blueman`, `glances`, `atop`, `nmon`, `gnome-terminal`, `gnome-chess`, `nemo`, `nemo-share`).
- **Enhanced Desktop Essentials**: Added `okular` (document/PDF viewer), `mpv` (media player), `vulkan-radeon` & `lib32-vulkan-radeon` (AMD Vulkan graphics support), `plasma-firewall` (firewall management), `unrar`, and thumbnail generators (`kdegraphics-thumbnailers`, `ffmpegthumbs`) for rich file manager previews.

---

## 🚀 9. Ventoy & Universal Loopback Boot Compatibility

- **Standardized `install_dir="arch"`**: Transitioned the ISO installation directory and `archisobasedir` from `gopios` to standard `arch`. This enables **Ventoy** to automatically recognize the ISO as an Arch Linux distribution, inject its loopback device-mapper hook, and boot seamlessly.
- **Universal GRUB2 Loopback Configuration (`boot/grub/loopback.cfg`)**: Bundled standard loopback configuration with `img_dev` and `img_loop` parameter mapping for 100% compatibility with Ventoy's GRUB2 mode, Super Grub2 Disk, and other multi-boot utilities.
- **Dual Boot-Method Reliability**: Whether the ISO is written directly to a flash drive via raw image writers (`dd`, Rufus, Raspberry Pi Imager, Etcher) or placed inside a multi-boot Ventoy partition, the installer boots smoothly into the live installation environment.

---

## 🔧 10. UEFI Boot Registration, Dual-Boot NVRAM Management & Safe Shutdown (2.5.34)

- **Direct Host-Level UEFI NVRAM Registration**: Runs `efibootmgr` and `bootctl` from the live host environment with `--efi-boot-option-description="GopiOS"` and explicit NVRAM entry creation with label `"GopiOS"`. This solves the issue where `SYSTEMD_IN_CHROOT=1` inside chroot skipped all EFI variable creation and prevented GopiOS from appearing in the UEFI boot menu.
- **Boot Priority & Duplicate Windows Boot Manager Cleanup**: Automatically places `GopiOS` at index 0 of `BootOrder` so the system boots into the `systemd-boot` dual-boot selector by default. Detects and purges duplicate NVRAM entries for "Windows Boot Manager" pointing to the newly created GopiOS ESP while preserving the original Windows EFI entry, eliminating the confusing "Windows appears 2 times" bug.
- **Process Teardown & Clean Unmount**: Kills lingering background daemons (`gpg-agent`, `dirmngr`) before unmounting `/mnt`, syncs filesystem caches to disk, and uses fallback lazy unmounting to eliminate unmount busy errors.
- **Interactive Action Menu & Reliable Power Management**: Replaced hardcoded `poweroff` with an interactive dialog offering "Reboot System (Recommended)", "Power Off System", or "Exit to Shell". Bypasses ArchISO shutdown prompt hangs using `systemctl --no-wall --force reboot/poweroff`.

---

## 🛠️ 11. Format & Extraction Reliability, Image Auto-Discovery & Verbose Logging (2.5.35)

- **Pre-Installation Cleanup**: Automatically unmounts leftover mounts on `/mnt`, turns off active swap, and closes leftover cryptroot devices before partitioning/formatting begins.
- **Robust Partition Detection**: Replaced `comm -13` with `grep -vxFf` to eliminate sort-order failures when discovering newly created partition numbers in free space.
- **Device Settle Verification**: Added kernel block device polling to ensure partition nodes are fully registered and ready before formatting.
- **Multi-Source SFS Discovery with Live Fallback**: Dynamically searches for `airootfs.sfs` across `/run/archiso/bootmnt`, `/run/archiso/copytoram`, loop devices, and auto-mounted media by volume label, with automated fallback to copying directly from `/run/archiso/airootfs` if the raw squashfs file is inaccessible.
- **Non-Fatal Warning Tolerance in Extraction**: Equipped `unsquashfs` with `-ignore-errors` and `-no-exit-code` so benign xattr and permission warnings do not abort the installation.
- **Full Trace Logging & Detailed Error Dialog**: Logs all installer steps to `/tmp/install.log` and renders the exact error output in the failure dialog.

---

## 💻 12. Global `install-gopios` Shell Command & Session Loop Prevention (2.5.36)

- **System-wide `install-gopios` Command**: Added `/usr/local/bin/install-gopios` and `/usr/bin/install-gopios` to `$PATH`. Users can invoke or restart the installer from any terminal or working directory simply by typing `install-gopios`.
- **Boot Session Loop Guard (`/tmp/.installer_ran`)**: Updated `.zlogin` to track whether the installer has launched during the current boot session. If the installer is cancelled or exits to the shell, `agetty` will not trap the user in an automatic loop restarting the installer if they logout or exit.
- **Informative Exit Handlers & Banners**: Added an EXIT cleanup trap in `install.sh` that prints clean console instructions, exit status, and log file path (`/tmp/install.log`). Updated `/etc/motd` and `/etc/issue` to instruct users on how to run `install-gopios`.
- **Target OS Cleanliness**: The live installer wrappers (`install-gopios`) and live configs are cleanly stripped from `/mnt` after installation, ensuring the installed system contains no temporary live scripts.

---

## 🔄 13. Existing GopiOS Auto-Detection & Safe Replacement Mode (2.5.37)

- **Drive-Level Detection Flags**: The drive selection menu scans all connected disks and highlights drives containing GopiOS with `[GopiOS installed]`.
- **Comprehensive GopiOS Probing (`detect_existing_gopios`)**: Probes filesystem labels (`LABEL=gopios`), GPT partition labels (`PARTLABEL=gopios`), and non-destructively mounts Linux partitions read-only to inspect `/etc/os-release`. Extracts the installed edition, version, and partition size.
- **Interactive "Replace GopiOS" Installation Mode**: When an existing GopiOS is found, the installer automatically provides a prominent choice to replace the existing installation:
  1. `Replace GopiOS (Reinstall on /dev/xxx, preserve other partitions)`
  2. `Use Free Space (keep all partitions)` *(if unallocated space >= 10 GiB is available)*
  3. `Erase Entire Drive (Format full drive, erase all data)`
- **Zero-Repartition In-Place Reinstallation**: In Replace mode, existing partition boundaries are kept strictly intact. Only the designated GopiOS root partition is formatted and populated with the new system, eliminating any risk to Windows, data drives, or other OS installations.
- **Dual-Boot ESP Protection**: Checks if the target EFI System Partition is shared with Windows (`/EFI/Microsoft`). If shared, the ESP is preserved (never reformatted), and only old GopiOS bootloader files are refreshed. If dedicated, it is cleanly formatted with `mkfs.fat -F32`.
- **Automatic Dual-Boot Re-Registration**: Re-chains Windows Boot Manager into `systemd-boot` and uses `efibootmgr` to register a clean UEFI NVRAM entry for GopiOS at index 0 of `BootOrder`.

---

## 🔁 14. Full Drive Option Access, Interactive Restart Loop & Ventoy Guidance (2.5.38)

- **Always-Available Full Drive Option**: Removed the restrictive yes/no modal when unallocated free space is insufficient. The installation mode menu is always presented with "Erase Entire Drive" prominently available, ensuring users can format the full disk whenever desired.
- **Clear Dual-Boot Space Guidance**: When an existing OS (like Windows) is present but unallocated space is under 10 GiB, the menu clearly explains that space inside an existing Windows NTFS volume is not automatically usable for dual-booting; users must shrink volume C: in Windows Disk Management to create unallocated space.
- **Interactive Setup Loop**: Wrapped the pre-installation configuration flow in an interactive loop allowing users to easily choose "Select a Different Drive" or "Restart Installer from the beginning" at any point without exiting the application.
- **Post-Failure Restart Dialog**: If any stage of installation encounters an error, users are presented with an interactive choice to "Restart Installer from the beginning" or "Exit to Shell" to view logs.
- **Global `restart-installer` Command**: Installed `/usr/local/bin/restart-installer` and `/usr/bin/restart-installer` into `$PATH` so users can reboot or re-run the installer with either `restart-installer` or `install-gopios`.
- **Ventoy Boot Architecture**: Documented that ArchISO-based distributions require Ventoy's GRUB2 Mode (`Ctrl+r` in Ventoy) to boot via loopback.cfg, avoiding label resolution timeouts present in Ventoy's Normal Mode emulation.

---

## 🎨 15. GDM Login Screen Logo Scaling Fix (2.5.39)

- **Login Screen Logo Overflow Resolution**: Rescaled the GDM greeter logo in `/usr/share/pixmaps/gopios.png` (and related pixmaps) to the GNOME standard 48px height. Previously, the 486x509 image loaded at full native dimensions, taking over 600px of vertical space with theme margins and overflowing onto the user selection box. With the standardized 48px height, the logo sits cleanly at the bottom center of the display with ample spacing across all resolutions.

---

## 🚀 16. Release 2.5.4 Updates

- **Waybar Suppression on KDE Plasma**: Resolved issue where Waybar appeared inappropriately inside KDE Plasma sessions. Waybar's systemd user service (`waybar.service`) had been globally enabled under `graphical-session.target.wants` by `preset-all`. Added an explicit disable preset in `/etc/systemd/user-preset/00-pipewire.preset`, disabled `waybar.service` globally in systemd configuration, and removed rogue graphical-session wants links. Hyprland continues to launch Waybar cleanly via `hyprland.conf` (`exec-once = waybar`).
- **DAG AppImage Download & Permission Fix**: Fixed `/opt/appimages/` permission denied errors when downloading AppImages with DAG. Downloads are now buffered into a dedicated user-writable temporary location before atomic/elevated movement into `/opt/appimages/`, and `/opt/appimages/` is initialized with sticky permissions (`1777`).
- **DAG Taskbar Icon Integration**: Enhanced DAG desktop entry with `StartupWMClass=dag`, added full hicolor icon resolution suite (`32x32`, `48x48`, `64x64`, `128x128`, `256x256`, `512x512`), and configured `kdialog` invocations with `--desktopfile dag.desktop` so the DAG icon reliably displays on the KDE Plasma taskbar and titlebars.
- **Natural (Reverse) Scrolling on Touchpads**: Enabled natural/reverse scrolling and tap-to-click across all desktop environments:
  - **KDE Plasma (KWin Wayland)**: Configured default touchpad group `[Libinput][Defaults][Touchpad]` with `NaturalScroll=true`, `TapToClick=true`, and `TapAndDrag=true` in `~/.config/kcminputrc`, and installed an autostart daemon (`/usr/local/bin/gopios-touchpad-setup`) for active hardware detection.
  - **Hyprland**: Configured `input.touchpad` block with `natural_scroll = true` in `hyprland.conf`.
  - **X11 / Xorg**: Added `/etc/X11/xorg.conf.d/30-touchpad.conf` with `Option "NaturalScrolling" "true"`.



