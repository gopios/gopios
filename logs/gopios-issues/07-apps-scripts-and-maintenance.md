# 07 — Bundled Scripts, Missing Core Utilities, and System Maintenance Issues

Additional bugs uncovered across Hyprland/Waybar scripts, `/etc/skel` defaults, boot/storage maintenance, and missing standard desktop utilities.

---

## 1. Broken Hyprland & Waybar Scripts / Configs

**Severity:** High (Hyprland UX)

### 1.1 Wallpaper Switcher Calls Non-Existent `awww` Binary
- **Evidence:** `/etc/skel/.config/hypr/hyprland.lua` starts `swww-daemon` (`/usr/bin/swww` is installed), but `/etc/skel/.config/waybar/scripts/wallpaper_menu.sh` calls `awww img ...` — and `awww` is **not installed** (`command -v awww` → missing).
- **Also:** `wallpaper_menu.sh` hardcodes `eDP-1 (Laptop)` and `HDMI-A-1 (Extended)` instead of querying `hyprctl monitors`.
- **Fix:** Replace `awww` with `swww` and query connected monitors dynamically.

### 1.2 Waybar Hardcodes `"output": "HDMI-A-1"` and `"output": "eDP-1"`
- **Evidence:** `/etc/skel/.config/waybar/config.jsonc` defines two separate bars pinned specifically to `"output": "HDMI-A-1"` (line 3) and `"output": "eDP-1"` (line 168).
- **Impact:** On desktops or laptops using `DP-1`, `DP-2`, `HDMI-A-2`, etc., **Waybar will not render on screen at all**. The `HDMI-A-1` bar also lacks the `pulseaudio` module and hardcodes `"UTC"` in its clock format (`"{:%H:%M} UTC"`).
- **Fix:** Remove hardcoded `"output"` constraints (or provide a single default bar that attaches to all outputs).

### 1.3 Invalid `hyprctl` Syntax in `hypridle.conf` (Idle Screen-Off Broken)
- **Evidence:** `/etc/skel/.config/hypr/hypridle.conf`:
  ```ini
  listener {
      timeout = 240
      on-timeout = hyprctl dispatch "hl.dsp.dpms({ action = 'disable' })"
      on-resume = hyprctl dispatch "hl.dsp.dpms({ action = 'enable' })"
  }
  ```
- **Bug:** `hl.dsp.dpms(...)` is Lua config syntax, **not** a valid `hyprctl dispatch` command (`hyprctl dispatch dpms off` / `hyprctl dispatch dpms on`). Additionally, there is no idle screen-lock (`hyprlock`) listener even though `hyprlock` is installed.
- **Fix:** Use `hyprctl dispatch dpms off` / `hyprctl dispatch dpms on` and add a `hyprlock` listener.

### 1.4 No Hardware Volume / Brightness Keybindings in Hyprland (+ Missing `brightnessctl`)
- **Evidence:** `/etc/skel/.config/hypr/hyprland.lua` has **zero** `XF86Audio*` or `XF86MonBrightness*` keybindings, and `brightnessctl` is not installed (`command -v brightnessctl` → missing).
- **Impact:** Laptop volume and screen-brightness keys do nothing in Hyprland.
- **Fix:** Ship `brightnessctl` and add standard `XF86AudioRaiseVolume` / `LowerVolume` / `Mute` (`wpctl`) and `XF86MonBrightnessUp` / `Down` (`brightnessctl`) bindings to `hyprland.lua`.

### 1.5 Waybar `weather.py` Renders Literal `\n` and Leaks IP Unconditionally
- **Evidence:** `/etc/skel/.config/waybar/scripts/weather.py` builds tooltips using double-escaped `"\\n"` inside Python strings and then passes them to `json.dumps()`, producing literal `\n` text instead of line breaks in Waybar tooltips. It also polls `https://wttr.in/?format=j1` unconditionally (IP-based geolocation with no opt-in/config).
- **Fix:** Use `\n` (not `\\n`) before `json.dumps()` and make external weather fetching opt-in or configurable.

### 1.6 Waybar `temp_hover.sh` Hardcoded to Intel Dual-Core Dell Laptops
- **Evidence:** `/etc/skel/.config/waybar/scripts/temp_hover.sh` only checks `coretemp` (`temp1_input`..`temp3_input`, i.e., Package + Core 0 & Core 1 only) and `dell_smm` (Dell-only sensor).
- **Impact:** Shows `N/A` on AMD CPUs (`k10temp` / `zenpower`), ignores Cores 2+ on quad/octa-core Intel CPUs, and always shows `N/A` for RAM/Ambient/Other on non-Dell machines.
- **Fix:** Enumerate all `temp*_input` sensors dynamically and support `k10temp`/`zenpower`/`acpitz`.

---

## 2. Missing Core System & Desktop Utilities

**Severity:** Medium

| Missing Package / Tool | Impact |
|---|---|
| `man-db` + `man-pages` | `man` command is completely missing, even though `/etc/skel/.config/fish/config.fish` explicitly configures `MANPAGER="sh -c 'col -bx | bat -l man -p'"`! |
| `exfatprogs` | Not shipped in base image (`dosfstools` and `ntfs-3g` are, `exfatprogs` is not) — no `fsck.exfat` / `mkfs.exfat` / `dump.exfat` for removable exFAT USB/SD media. |
| `cups` | No printing subsystem installed on a desktop OS. |
| `gvfs-mtp` | `gvfs` is installed, but without `gvfs-mtp`, Android phones over USB (MTP) cannot be browsed in GTK file managers. |
| `pacman-contrib` | No `paccache` / `paccache.timer`; `/var/cache/pacman/pkg` (already 189 MB) grows unbounded on small SSDs. |
| `brightnessctl` | Missing backlight CLI needed for Hyprland brightness keys. |

---

## 3. Storage, Boot Recovery, and Memory Maintenance Gaps

**Severity:** Medium

### 3.1 No Fallback Initramfs
- **Evidence:** `/etc/mkinitcpio.d/linux-cachyos-lts.preset` only builds `PRESETS=('default')` while `/etc/mkinitcpio.conf` uses the `autodetect` hook.
- **Impact:** If the drive is moved to another machine, storage controller mode changes, or `autodetect` drops a needed module, there is no fallback initramfs to boot into for recovery.
- **Fix:** Enable `PRESETS=('default' 'fallback')` (or document why fallback is omitted if `/boot` ESP space is constrained).

### 3.2 Automatic SSD TRIM Disabled (`fstrim.timer` Not Enabled)
- **Evidence:** Neither `/etc/systemd/system/timers.target.wants/fstrim.timer` nor a `discard` option in `/etc/fstab` is configured for the ext4 root SSD (`sda5`).
- **Impact:** SSD write performance and endurance degrade over time without periodic TRIM.
- **Fix:** Enable `fstrim.timer` (`systemctl enable fstrim.timer`).

### 3.3 Suboptimal `vm.swappiness = 20` for ZRAM-Only Swap on Low-RAM Hosts
- **Evidence:** `sysctl vm.swappiness` is `20` (with `vm.page-cluster = 0`) on a 3.7 GiB RAM machine whose *only* swap is compressed in-RAM `zram0` (`zstd`, 1.8 GiB).
- **Impact:** Low `swappiness` is tuned for slow disk swap; on zram-only systems, `vm.swappiness = 20` causes the kernel to evict useful disk page cache instead of cheaply compressing cold anonymous pages in zram.
- **Fix:** Ship `/etc/sysctl.d/99-zram.conf` with `vm.swappiness = 100` (or `150`–`180`, matching Arch Wiki / CachyOS / Fedora zram guidance).

### 3.4 Timezone Hardcoded to `UTC`
- **Evidence:** `/etc/localtime -> ../usr/share/zoneinfo/UTC` on the installed host (and Waybar's `HDMI-A-1` bar hardcodes `"UTC"` in its clock label).
- **Fix:** Ensure the installer prompts for/configures the user's local timezone and Waybar displays local time cleanly.

---

## 4. Broken Leftover Launcher & Unsafe Dolphin Script Execution Default

**Severity:** Medium

### 4.1 Broken `Install-GopiOS.desktop` in `/etc/skel/.local/share/applications/`
- **Evidence:**
  ```ini
  Name=Install GopiOS
  Exec=konsole --noclose -e /usr/bin/install-gopios
  ```
- **Bugs:**
  1. Left in `/etc/skel/.local/share/applications/` on already-installed hosts, so every user gets an "Install GopiOS" app launcher.
  2. Points to `/usr/bin/install-gopios`, which **does not exist** (only `/usr/local/bin/install-gopios` exists, and it fails because `/root/install.sh` is gone).
- **Fix:** Remove `Install-GopiOS.desktop` and `/usr/local/bin/install-gopios` during target installation.

### 4.2 Dolphin Configured to Auto-Execute Clicked Scripts Without Prompting
- **Evidence:** `/etc/skel/.config/kiorc`:
  ```ini
  [Executable scripts]
  behaviourOnLaunch=execute
  ```
- **Impact:** Overrides KDE's safe default (`alwaysAsk`), so clicking any executable shell/Python script in Dolphin immediately runs it without asking whether to open in an editor or execute.
- **Fix:** Remove this override or set `behaviourOnLaunch=alwaysAsk`.

---

## 5. Kitty Clipboard & Keybinding Traps (`/etc/skel/.config/kitty/kitty.conf`)

**Severity:** Medium (Terminal UX / Ergonomics)

### Evidence
`/etc/skel/.config/kitty/kitty.conf` currently sets:
```ini
copy_on_select yes
map ctrl+c copy_or_interrupt
map ctrl+v paste_from_clipboard
map ctrl+shift+c send_text all \x03
```

### Issues Identified
1. **`copy_or_interrupt` can get stuck refusing to send `SIGINT`:** `copy_or_interrupt` does **not** clear the selection. Combined with `copy_on_select yes`, if any text remains highlighted on screen, pressing `Ctrl+C` (even repeatedly) just re-copies the selection and never sends `SIGINT` until the user manually clicks to deselect. Use `copy_and_clear_or_interrupt` instead.
2. **`copy_on_select yes` clobbers the clipboard and pollutes `cliphist`:** Any accidental mouse drag overwrites the system `CLIPBOARD` (not just `PRIMARY`) and floods Hyprland's `cliphist` history, causing `Ctrl+V` to paste unintended text.
3. **`map ctrl+v paste_from_clipboard` has no escape hatch:** Unconditionally intercepts `Ctrl+V` needed by Vim/Neovim (Visual Block / literal insert), Nano (Page Down), Emacs, and Readline (`quoted-insert`), with no fallback binding to send `\x16`.
4. **`map ctrl+shift+c send_text all \x03` breaks Linux muscle memory dangerously:** On every other Linux terminal (including GopiOS's own Konsole and Ghostty), `Ctrl+Shift+C` is **Copy**. Reflexively pressing `Ctrl+Shift+C` in Kitty kills the foreground process (`SIGINT`).
5. **Cross-terminal inconsistency:** GopiOS ships `kitty`, `ghostty`, and `konsole`, but only `kitty` configures these shortcuts.

### Recommended Kitty Config
```ini
copy_on_select no
strip_trailing_spaces smart

map ctrl+c copy_and_clear_or_interrupt
map ctrl+shift+c copy_to_clipboard

map ctrl+v paste_from_clipboard
map ctrl+shift+v paste_from_clipboard

# Escape hatches for Vim/Nano/Readline and forced SIGINT
map ctrl+alt+v send_text all \x16
map ctrl+alt+c send_text all \x03
```

### Cross-Terminal Portability on GopiOS

GopiOS ships three terminals: `kitty` (`0.44.0`), `ghostty` (`1.2.3`), and `konsole` (`25.12.0`).

| Terminal | Select-to-copy | `Ctrl+V` paste | Smart `Ctrl+C` (copy if selected, else `SIGINT`) |
|---|---|---|---|
| **Kitty** *(installed)* | Yes (`copy_on_select`) | Yes | Yes (`copy_and_clear_or_interrupt`) |
| **Ghostty** *(installed)* | Yes (`copy-on-select`) | Yes | Yes (`performable:ctrl+c=copy_to_clipboard` + `selection-clear-on-copy = true`) |
| **Konsole** *(installed)* | Yes (`AutoCopySelectedText=true`) | Yes | **No** (unconditionally swallows `Ctrl+C`, breaking `SIGINT`) |
| **WezTerm** *(not installed)* | Yes | Yes | Yes (via Lua `get_selection_text_for_pane` check) |
| **Alacritty** *(not installed)* | Yes (`save_to_clipboard`) | Yes | **No** |
| **Foot** *(not installed)* | PRIMARY only | Yes | **No** |

#### Recommended Ghostty Config (`/etc/skel/.config/ghostty/config`)
```ini
# `true` (Linux default) copies to PRIMARY selection only (middle-click paste, won't pollute cliphist).
# Use `clipboard` instead if you specifically want select-to-copy into the system clipboard.
copy-on-select = true
selection-clear-on-copy = true

# Ctrl+C copies & clears if text is selected; otherwise passes SIGINT through
keybind = performable:ctrl+c=copy_to_clipboard
keybind = ctrl+shift+c=copy_to_clipboard

# Ctrl+V and Ctrl+Shift+V paste from clipboard
keybind = ctrl+v=paste_from_clipboard
keybind = ctrl+shift+v=paste_from_clipboard

# Escape hatches for Vim/Nano/Readline and forced SIGINT
keybind = ctrl+alt+v=text:\x16
keybind = ctrl+alt+c=text:\x03
```

#### Konsole Limitation & Recommendation
- **Konsole (`25.12.0`):** Supports `AutoCopySelectedText=true` (`[Interaction Options]` in profile) and remapping `Ctrl+V` to paste, but cannot do conditional copy-or-interrupt on `Ctrl+C`.
- For consistent clipboard UX across both KDE Plasma and Hyprland on GopiOS, standardize on **Ghostty** or **Kitty** (or ship matching configs for both).

---

## 6. Bugs in Custom GopiOS Subsystem Installers (`android-installer` & `windows-installer`)

**Severity:** High (Security + Broken GUI + Data Safety)

### 6.1 `android-installer` (`/usr/local/bin/android-installer`)
1. **Progress dialog never updates or closes (`qdbus` missing):**
   - Uses `kdialog --progressbar` and calls `qdbus $dbusRef ...` to update/close it, but `qdbus` is **not installed** (`command -v qdbus` → missing; only `/usr/bin/qdbus6` exists on Plasma 6). The progress window stays stuck indefinitely.
2. **Arch partial-upgrade anti-pattern (`pacman -Sy`):**
   - Runs `pacman -Sy --noconfirm --needed waydroid lxc python-gbinder libgbinder dnsmasq nftables $target_pkg`. Syncing the package DB (`-Sy`) without upgrading (`-u`) risks shared-library ABI mismatches whenever the snapshot repo advances.

### 6.2 `windows-installer` (`/usr/local/bin/windows-installer`)
1. **Exposes Windows VM screen (VNC/Web UI) & RDP to the entire LAN/Wi-Fi:**
   - Runs `podman run -d ... -p 8006:8006 -p 3389:3389 ...` binding to **`0.0.0.0`** instead of `127.0.0.1` — combined with `ufw` disabled, anyone on the same network can access `http://<host-ip>:8006` and view/control the Windows session without authentication.
   - **Fix:** Bind loopback only: `-p 127.0.0.1:$WEB_PORT:8006 -p 127.0.0.1:$RDP_PORT:3389`.
2. **Unsafe `4G` default RAM with no host memory check:**
   - Defaults to `RAM_SIZE="4G"` without checking `/proc/meminfo` (this host only has 3.7 GiB total RAM, triggering OOM or boot failure).
3. **Missing `--stop-timeout` and `/dev/net/tun`:**
   - Default 10-second container stop timeout SIGKILLs QEMU before Windows finishes shutting down, risking NTFS corruption inside `gopios_win_data` (`dockur/windows` recommends `--stop-timeout 120` and `--device /dev/net/tun`).

### 6.3 Other Script & Virtualization Minor Issues
- **VirtualBox `vboxusers` group is empty:** `/etc/group` shows `vboxusers:x:108:` with no members (`kar` is not added), breaking VirtualBox USB passthrough out of the box even though `vboxdrv`/`vboxnetflt`/`vboxnetadp` are loaded at boot.
- **Dead Debian fallback in `bluetooth_menu.sh`:** Falls back to `x-terminal-emulator` (Debian/Ubuntu-only; missing on Arch/GopiOS).
- **Unused scripts left in `/etc/skel/.config/waybar/scripts/`:** `audio_switcher.py` and `weather.py` are shipped in `/etc/skel` without being referenced in `waybar/config.jsonc`.
