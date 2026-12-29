# GopiOS 2.5.13 — Changelog (Bundled Scripts, Utilities, Maintenance & Terminals)

- **Date:** 2026-12-16
- **Scope:** Audit Report `07-apps-scripts-and-maintenance.md`

---

## Changes

### 1. Fixed Hyprland & Waybar Scripts / Configs
- Fixed `/etc/skel/.config/hypr/hypridle.conf` to use valid `hyprctl dispatch dpms off` / `on` commands and added a `hyprlock` screen-lock listener.
- Added `brightnessctl` and standard `XF86Audio*` (`wpctl`) + `XF86MonBrightness*` (`brightnessctl`) keybindings to `/etc/skel/.config/hypr/hyprland.lua`.
- Fixed `/etc/skel/.config/waybar/scripts/weather.py` to use real newlines (`\n`) before `json.dumps()` and made external `wttr.in` queries opt-in (`GOPIOS_WEATHER_LOCATION` or `GOPIOS_WEATHER_ENABLE=1`).
- Replaced dead Debian `x-terminal-emulator` fallback in `/etc/skel/.config/waybar/scripts/bluetooth_menu.sh` with `ghostty` / `konsole`.
- Verified `wallpaper_menu.sh` uses `swww` with dynamic `hyprctl monitors`, `waybar/config.jsonc` uses a single output-agnostic bar, and `temp_hover.sh` enumerates Intel/AMD/ACPI sensors dynamically.

### 2. Shipped Missing Core Utilities
- Added `man-db`, `man-pages`, and `pacman-contrib` across Desktop, NVIDIA, and Server editions.
- Added `cups`, `gvfs-mtp`, and `brightnessctl` to Desktop and NVIDIA editions (with `cups.socket` enabled on demand).

### 3. Storage, Boot Recovery, Memory & Timezone Maintenance
- Enabled fallback initramfs (`PRESETS=('default' 'fallback')`) and created `/boot/loader/entries/gopios-fallback.conf` on installed systems for recovery.
- Enabled `fstrim.timer` (weekly SSD TRIM) and `paccache.timer` (automatic Pacman cache pruning).
- Added `/etc/sysctl.d/99-zram.conf` (`vm.swappiness = 150`, `vm.page-cluster = 0`) tuned for zram-only swap.
- Added interactive timezone selection in `install.sh` (persisted via `TIMEZONE` in `setup-gopios.sh`).

### 4. Dolphin Safety & Terminal Clipboard Ergonomics
- Changed Dolphin script execution policy in `/etc/skel/.config/kiorc` and `/etc/xdg/kiorc` from `behaviourOnLaunch=execute` to `behaviourOnLaunch=alwaysAsk`.
- Updated `/etc/skel/.config/kitty/kitty.conf`: disabled `copy_on_select`, switched `Ctrl+C` to `copy_and_clear_or_interrupt`, restored `Ctrl+Shift+C` as copy, and added `Ctrl+Alt+V`/`Ctrl+Alt+C` escape hatches.
- Added matching `/etc/skel/.config/ghostty/config` with consistent clipboard and `Ctrl+C`/`Ctrl+V` behavior.

### 5. Subsystem Installers & Virtualization Groups
- Updated `/usr/local/bin/android-installer` (and `/usr/bin/android-installer`) to use `qdbus6` (fixing stuck `kdialog --progressbar` windows on Plasma 6) and `pacman -Syu` instead of partial-upgrade `pacman -Sy`.
- Added primary user (and live `u1`) to `kvm` and `vboxusers` groups for KVM (`windows-installer`) and VirtualBox USB passthrough out of the box.

---

## Final Release ISOs (2.5.7–2.5.13 Cumulative Build)

| Edition | ISO File | Size | SHA-256 |
|---|---|---|---|
| Desktop | `gopios-desktop-LTS-2.5.17.iso` | 2.8 GiB | `f7c377dfcdad90b4b9d925682d4d6cd34d90be250a1f0675249399d6ff137fe3` |
| NVIDIA | `gopios-nvidia-LTS-2.5.17.iso` | 3.6 GiB | `2fba80b0496aba455fd198834eae9034894f3e0f24516d1e540ede972e359948` |
| Server | `gopios-server-LTS-2.5.17.iso` | 1.1 GiB | `52cbd693057afbe229cdfae357a2a7f89f7f39308fe678162b2330d9d8e4a434` |
