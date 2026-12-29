# GopiOS 2.5 Host Issue Audit

Audit performed on a live **GopiOS 2.5 Fixed Release** (`VERSION_ID=2.5.4`, edition: `desktop`) host (`l0`).

- **Kernel:** `6.12.63-1-cachyos-lts` (`x86_64`)
- **Base:** Arch-derived (`ID_LIKE=arch`), fixed snapshot repos at `gopi-os.siliconpin.in/gopi-2-5`
- **Desktops / DM:** GDM `49.2-1`, KDE Plasma `6.5.4-1`, Hyprland `0.56.2-2`
- **Default user shell:** `/usr/bin/fish` (root shell: `/usr/bin/zsh`)
- **Hardware observed:** Intel Gemini Lake SoC (`i915`), Realtek RTL8821CE Wi-Fi/BT (`rtw_8821ce`), Intel SOF ES8336 audio DSP, 128 GB SATA SSD (`MDRM02-128GB`), 3.7 GiB RAM + 1.8 GiB zram

## Issue Index

| # | Report | Highlights | Highest Severity |
|---|---|---|---|
| 1 | [01-path-and-shell-environment.md](./01-path-and-shell-environment.md) | `$HOME/.local/bin` missing from `PATH` across shells, GUI sessions, and fresh accounts; 7x redundant Nix `PATH` definitions | High |
| 2 | [02-wifi-and-networking.md](./02-wifi-and-networking.md) | Slow Wi-Fi registration & drops: missing `wireless-regdb`, `rtw_8821ce` LPS firmware hang, Waybar `wifi_menu.sh` 60s blocking `notify-send` hangs, `systemd-networkd-wait-online` 120s boot timeout, split-brain DNS (`nsswitch` vs `/etc/resolv.conf`) | Critical / High |
| 3 | [03-security-and-hardening.md](./03-security-and-hardening.md) | SSH root login + empty passwords, serial `ttyS0` root autologin, Pacman `SigLevel = Optional TrustAll`, anonymous `0777` Samba share, firewall (`ufw`) disabled, nopasswd `wheel` sudo, plaintext Chromium passwords | Critical |
| 4 | [04-systemd-and-boot-issues.md](./04-systemd-and-boot-issues.md) | `serial-getty@ttyS0` crash-looping every 10s, missing user preset `99-default.preset` enabling every user service globally (including in `gdm-greeter`), leftover debug/live-ISO services & scripts | High |
| 5 | [05-hardware-and-audio.md](./05-hardware-and-audio.md) | Missing `sof-firmware` leaving onboard audio completely non-functional (only DroidCam loopback exists), `rtsx_usb_sdmmc` (`0bda:0129`) SD read corruption, missing `exfatprogs` & soundfont, boot-time SATA NCQ timeout/I/O error | High |
| 6 | [06-desktop-gdm-kde-hyprland.md](./06-desktop-gdm-kde-hyprland.md) | Missing `/etc/gdm/custom.conf`, no notification daemon in Hyprland, broken KDE Discover PackageKit notifier, hardcoded dual-monitor Hyprland skel config, `OnlyoOffice.AppImage` typo | Medium / High |
| 7 | [07-apps-scripts-and-maintenance.md](./07-apps-scripts-and-maintenance.md) | Broken `wallpaper_menu.sh` (`awww` missing), invalid `hypridle.conf` Lua-in-`hyprctl` syntax, Waybar hardcoded `HDMI-A-1`/`eDP-1` outputs, missing Hyprland media/brightness keys, `man`/`cups`/`fstrim.timer`/`paccache`/fallback initramfs missing, broken `Install-GopiOS.desktop`, Dolphin `behaviourOnLaunch=execute`, Kitty/Ghostty/Konsole clipboard review, `android-installer` (`qdbus` missing, `pacman -Sy`) & `windows-installer` (LAN `0.0.0.0:8006` exposure, `4G` default RAM, missing `--stop-timeout`) | High |
| — | [wifi-fix.md](./wifi-fix.md) | Permanent fix for slow Wi-Fi connection / 3-attempt hang in Waybar `wifi_menu.sh` (non-blocking `notify-send`, `flock` lock, 30s timeout, stale profile cleanup) | High |

## Top Immediate Fixes (Quick Checklist)

1. **Security:** Remove `/etc/ssh/sshd_config.d/permitroot.conf`, disable `serial-getty@ttyS0.service` (and remove its `autologin.conf`), enable `ufw`, disable `smb`/`nmb` unless explicitly opted in, restore signed repo verification in `/etc/pacman.conf`, and drop `behaviourOnLaunch=execute` in `kiorc`.
2. **Wi-Fi, Audio & SD Hardware:** Ship `wireless-regdb`, `sof-firmware`, and `exfatprogs` in the base image; add `rtw88_pci`/`rtw88_core` modprobe workarounds, disable USB autosuspend for `0bda:0129` (`rtsx_usb`), and disable `systemd-networkd` + `systemd-networkd-wait-online.service` when `NetworkManager` is active.
3. **Hyprland / Waybar Fixes:** Install and autostart a Wayland notification daemon (`mako`/`swaync`/`dunst`), fix `wifi_menu.sh` (`notify-send` blocking), replace `awww` with `swww` in `wallpaper_menu.sh`, remove hardcoded `HDMI-A-1`/`eDP-1` outputs in `waybar/config.jsonc`, fix `hypridle.conf` DPMS commands, and add `brightnessctl` + media/brightness keybindings.
4. **PATH (`$HOME/.local/bin`):** Add `$HOME/.local/bin` system-wide in `/etc/profile.d/`, `/etc/fish/conf.d/`, and `/etc/environment.d/` (and create `/etc/skel/.local/bin`).
5. **Systemd User Units:** Add `/usr/lib/systemd/user-preset/99-default.preset` (or `/etc/systemd/user-preset/99-default.preset`) with `disable *` and clean up accidental global symlinks in `/etc/systemd/user/`.
6. **Base Packages & Maintenance:** Ship `man-db`, `man-pages`, `cups`, `gvfs-mtp`, and `pacman-contrib`; enable `fstrim.timer` and `paccache.timer`, add a `fallback` initramfs preset, tune `vm.swappiness` for zram-only swap, and remove leftover `Install-GopiOS.desktop` / `install-gopios`.
