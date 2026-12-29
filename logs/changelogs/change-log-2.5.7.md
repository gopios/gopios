# GopiOS Desktop LTS 2.5.17 — Changelog

- **Release Date:** 2026-12-16
- **Edition:** Desktop (UEFI, KDE Plasma + Hyprland, `linux-cachyos-lts`)
- **ISO File:** `gopios-desktop-LTS-2.5.17.iso`
- **Size:** 2.8 GiB
- **SHA-256:** `f7c377dfcdad90b4b9d925682d4d6cd34d90be250a1f0675249399d6ff137fe3`

---

## Wi-Fi & Networking Fixes

### 1. Shipped `wireless-regdb` (`regulatory.db`)
- Added `wireless-regdb` to the Desktop, NVIDIA, and Server package sets so `/usr/lib/firmware/regulatory.db` and `regulatory.db.p7s` are present out of the box.
- Eliminates `cfg80211: failed to load regulatory.db` boot errors and the 4–8+ second passive beacon wait on 5 GHz channels.

### 2. Realtek `rtw88` (`rtw_8821ce`) Stability & Wi-Fi Power-Save Fix
- Added `/etc/modprobe.d/rtw88.conf` (`options rtw88_pci disable_aspm=1`, `options rtw88_core disable_lps_deep=1`) to prevent Realtek firmware LPS hangs, `failed to send h2c command` loops, and 5 GHz association drops.
- Added `/etc/NetworkManager/conf.d/wifi-powersave-off.conf` (`wifi.powersave = 2`) to disable Wi-Fi power saving across connections.
- Fixed the missing trailing newline in `/etc/NetworkManager/NetworkManager.conf`.

### 3. Waybar `wifi_menu.sh` & Hyprland Notification Daemon (`mako`)
- Updated `/etc/skel/.config/waybar/scripts/wifi_menu.sh` to fix 60–120s hangs, multi-attempt failures, stale scans, and Rofi input UX:
  - Added a D-Bus-safe, non-blocking `notify()` wrapper (`busctl ... NameHasOwner` check + asynchronous `timeout 2 notify-send`) so notifications never trigger `plasma_waitforname` stalls.
  - Added single-instance `flock` locking to prevent stacked concurrent `nmcli` connection attempts.
  - Raised connection timeout from `15`s to `30`s with live SSID verification (`is_connected_to_ssid()`).
  - Added saved-profile fast path (`find_saved_wifi_profile()`) and clean stale-profile removal (`delete_saved_wifi_profiles()`) before password connects (preventing `802-11-wireless-security.key-mgmt: property is missing` and avoiding dropping active Wi-Fi before prompting).
  - Replaced asynchronous rescan with real synchronous `--rescan yes`, cancellable scanning popup, scan timestamp, and `Alt+R` shortcut.
  - Added context-specific placeholders, focused accent borders, compact password/confirm/scan Rofi dialogs, and `-no-custom` strict menu filtering.
- Installed `mako` and autostarted `hl.exec_cmd("mako")` in `/etc/skel/.config/hypr/hyprland.lua` while disabling `mako.service` globally in systemd user presets so it does not conflict with KDE Plasma notifications.
- Restored executable (`+x`) permissions on `/etc/skel/.config/{waybar,hypr}/scripts/*`, `/home/u1/.config/{waybar,hypr}/scripts/*`, and `/root/src/...` during live ISO customization.

### 4. Eliminated `systemd-networkd` 120s Boot Timeout Conflict
- Added `/etc/systemd/system-preset/10-gopios.preset` disabling `systemd-networkd.service`, `systemd-networkd.socket`, and `systemd-networkd-wait-online.service`.
- Explicitly disabled those units and removed residual `.wants` symlinks in both the live ISO (`customize_airootfs.sh`) and target installer (`setup-gopios.sh`), leaving `NetworkManager` as the sole network manager.

### 5. Unified DNS on `systemd-resolved`
- Added `systemd-resolvconf`, enabled `systemd-resolved.service`, and configured `/etc/resolv.conf -> /run/systemd/resolve/stub-resolv.conf` on both the live ISO and installed systems to eliminate split-brain DNS between glibc (`nss-resolve`) and direct `/etc/resolv.conf` readers.

---

## Download & Verification

```bash
curl -LO https://gopi-os.siliconpin.in/gopi-2-5/iso/gopios-desktop-LTS-2.5.17.iso
curl -LO https://gopi-os.siliconpin.in/gopi-2-5/iso/gopios-desktop-LTS-2.5.17.iso.sha256
sha256sum -c gopios-desktop-LTS-2.5.17.iso.sha256
```
