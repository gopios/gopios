# Wi-Fi Slow Connection & 3-Attempt Fix (`2026-12-15`)

## Symptom
Connecting to `kar POVA Curve 5G` from the Waybar network menu ([wifi_menu.sh](file:///home/kar/.config/waybar/scripts/wifi_menu.sh)) appeared to hang for ~1–2 minutes and required 3 attempts before finally showing as connected.

---

## Root Causes

1. **Blocking `notify-send` with no notification daemon running (25–60s freeze before `nmcli` even ran)**
   - `wifi_menu.sh` called `notify-send "Wi-Fi" "Connecting to $ssid..."` synchronously **before** running `nmcli`.
   - Under Hyprland, no Wayland notification daemon (`mako`, `dunst`, `swaync`) was running, so D-Bus fell back to `/usr/share/dbus-1/services/org.kde.plasma.Notifications.service`, which launches `/usr/bin/plasma_waitforname org.freedesktop.Notifications` and blocks for 60 seconds until timing out (`WaitForName: Service was not registered within timeout`).
   - Clicking the menu again while blocked spawned 3 concurrent `wifi_menu.sh` processes queued behind the same D-Bus timeout (at `14:31`, `14:32`, and `14:33`). The first `nmcli` command didn't even start until `14:33:25`.

2. **`nmcli -w 15` timed out 2 seconds before a handshake retry succeeded**
   - Once `nmcli` started at `14:33:25`, the first WPA2 4-way handshake with the 5 GHz phone hotspot (`72:33:b0:ab:cd:e7`, 5180 MHz) stalled for 10s (`Authentication with 72:33:b0:ab:cd:e7 timed out`), then automatically retried and succeeded at `14:33:42` (**17s total**).
   - Because `wifi_menu.sh` passed `-w 15`, `nmcli` exited as failed at `14:33:40` (2s early) even though NetworkManager succeeded right after.

3. **Duplicate queued attempts failed with missing `key-mgmt`**
   - When the 2nd and 3rd queued instances finally unblocked at `14:34:25` and `14:34:50`, a profile for `kar POVA Curve 5G` already existed from attempt 1, causing `nmcli device wifi connect` to fail with `802-11-wireless-security.key-mgmt: property is missing`.

---

## Permanent Fix Applied

Updated [wifi_menu.sh](file:///home/kar/.config/waybar/scripts/wifi_menu.sh):

1. **Non-blocking, D-Bus-safe `notify()` wrapper**
   - Checks whether `org.freedesktop.Notifications` actively has a live D-Bus owner via `busctl --user call ... NameHasOwner` (~3–4 ms, never triggers `plasma_waitforname` auto-activation).
   - When a notification daemon is running, invokes `timeout 2 notify-send ... >/dev/null 2>&1 9>&- &` asynchronously so notifications can never freeze Wi-Fi actions.
2. **Single-instance locking (`flock`)**
   - Uses a non-blocking lock at `${XDG_RUNTIME_DIR:-/tmp}/wifi_menu.lock` (FD 9) so repeated clicks while a connection is already in progress exit cleanly instead of stacking duplicate `nmcli` calls.
   - Background subprocesses close FD 9 (`9>&-`) so they never hold the lock.
3. **Longer connection timeout + live verification**
   - Raised `CONNECT_TIMEOUT` from `15`s to `30`s (`nmcli -w 30`).
   - Added `is_connected_to_ssid()` fallback check so a connection finishing right on the timeout boundary is not misreported as a failure.
4. **Clean profile replacement before password-based connects**
   - Added `delete_saved_wifi_profiles()` to remove any existing/stale profiles for the target SSID immediately before `nmcli device wifi connect`, avoiding `802-11-wireless-security.key-mgmt: property is missing`.

---

## Verification
- `bash -n ~/.config/waybar/scripts/wifi_menu.sh` passed.
- Verified `notify()` executes in **~4 ms** (down from 25–60s) and does **not** trigger `plasma_waitforname`.
- Verified `is_connected_to_ssid()` matches the active SSID (`kar POVA Curve 5G`) and rejects non-matching SSIDs.

---

## Optional System-Wide Note
Other scripts (`audio_switcher.sh`, `wallpaper_menu.sh`, `screen_record.sh`, `grimblast --notify`) also call `notify-send`. If you want desktop toast notifications across Hyprland (and to stop those scripts from hitting `plasma_waitforname`), install and autostart a lightweight Wayland notification daemon such as `mako` or `dunst` in `~/.config/hypr/hyprland.lua` (e.g., `sudo pacman -S mako` and `hl.exec_cmd("mako")`). `wifi_menu.sh` will automatically start showing notifications as soon as one is running.

---

## Rescan & Input Text Field Improvements

Also updated [wifi_menu.sh](file:///home/kar/.config/waybar/scripts/wifi_menu.sh) to fix rescan reliability and Rofi input-box UX:

### Rescan
1. **Real synchronous scan (`--rescan yes`)**: Replaced `nmcli device wifi rescan` (which returned asynchronously in ~16 ms, leaving the menu displaying stale cached networks) with `nmcli ... device wifi list ifname "$wifi_dev" --rescan yes` (blocks ~2–5s until NetworkManager finishes scanning and returns the fresh AP list directly, avoiding a redundant query). Applied to both manual rescan and the empty-cache fallback.
2. **Cancellable status popup & scan timestamp**: Displays a compact message-only `rofi -markup -e` popup while scanning; pressing `Esc` (or clicking Waybar again) cancels the scan and exits cleanly. After scanning, the menu status line shows `Rescanned HH:MM:SS`.
3. **`Alt+R` shortcut**: Added `-kb-custom-1 "Alt+r"` so you can trigger a rescan from anywhere in the network menu without scrolling to the rescan row.

### Input Text Field
1. **Context-specific placeholders & focused borders**: Overrode the global `"Search applications..."` placeholder from [config.rasi](file:///home/kar/.config/rofi/config.rasi) via `-theme-str` (`"Search Wi-Fi networks..."`, `"Enter Wi-Fi password..."`, `"Type Yes or No..."`), added an accent border around `inputbar`, and set `cursor: text`.
2. **Compact password prompt**: Replaced the giant `620x460` empty-list window with a compact `480x145` prompt (`mainbox { children: [ message, inputbar ]; }`), moving the network name into a Pango-escaped `-mesg` header and keeping the prompt short (`󰌋 Password`) so the password input box has plenty of space (`</dev/null` prevents stdin waits).
3. **Strict menu filtering (`-no-custom`)**: Added `-no-custom` to the main network menu and disconnect confirmations so typing partial filter text and pressing `Enter` can never be submitted as a bogus SSID.
4. **Compact disconnect & scanning dialogs**: Replaced full-height `620x460` dialogs with dedicated compact layouts (and removed the fake input bar from the scanning popup).

