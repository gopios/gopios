# 02 — Wi-Fi Registration Delay, Instability, and Networking Conflicts

Wi-Fi registration on this host takes **tens of seconds to over 1.5 minutes** and suffers repeated drops after connecting. Journal and system analysis revealed **five distinct, compounding root causes**.

---

## 1. Missing `wireless-regdb` Package (`regulatory.db` Load Failure)

**Severity:** High

### Evidence
- Kernel boot log:
  ```text
  kernel: cfg80211: Loading compiled-in X.509 certificates for regulatory database
  kernel: platform regulatory.0: Direct firmware load for regulatory.db failed with error -2
  kernel: cfg80211: failed to load regulatory.db
  ```
- `pacman -Q wireless-regdb` → `error: package 'wireless-regdb' was not found`.
- `/usr/lib/firmware/regulatory*` does not exist.

### Impact
Without the regulatory database, `cfg80211` falls back to restrictive `WORLD` (`00`) defaults where 5 GHz channels are marked `no_ir=1` (No Initiate Radiation). On every scan or reconnect, `wpa_supplicant` must passively wait for AP beacons to unlock channels:
```text
05:39:08 NetworkManager: supplicant interface state: inactive -> scanning
05:39:12 wpa_supplicant: wlp1s0: CTRL-EVENT-REGDOM-BEACON-HINT before freq=5805 max_tx_power=2000 no_ir=1
05:39:12 wpa_supplicant: wlp1s0: CTRL-EVENT-REGDOM-BEACON-HINT after freq=5805 max_tx_power=2000
```
This adds **4–8+ seconds** to every single scan/connection attempt.

### Recommended Fix
- Include `wireless-regdb` in the GopiOS base package set (`pacman -S wireless-regdb`).

---

## 2. Realtek `rtw_8821ce` Firmware LPS Hang, 5 GHz Association Timeouts, and Beacon Loss

**Severity:** High

### Evidence
Hardware: PCI `0000:01:00.0`, driver `rtw_8821ce` (`rtw88_pci` + `rtw88_core`).

Kernel logs show continuous firmware power-save failures every ~2 seconds after connecting:
```text
05:39:44 kernel: rtw_8821ce 0000:01:00.0: unhandled firmware c2h interrupt
05:39:55 kernel: rtw_8821ce 0000:01:00.0: firmware failed to leave lps state
05:40:05 kernel: rtw_8821ce 0000:01:00.0: failed to send h2c command
... (repeats continuously every 2 seconds)
```
On 5 GHz (`freq=5805 MHz`), association repeatedly times out and causes 10–60s BSSID blacklisting before falling back to 2.4 GHz:
```text
05:39:13 kernel: wlp1s0: associating to AP dc:ea:e7:6c:eb:40 with corrupt beacon and probe response
05:39:13 kernel: wlp1s0: association with dc:ea:e7:6c:eb:40 timed out
05:39:13 wpa_supplicant: wlp1s0: Added BSSID dc:ea:e7:6c:eb:40 into ignore list, ignoring for 10 seconds
```
Once connected, `wpa_supplicant` frequently logs `CTRL-EVENT-BEACON-LOSS` followed by carrier loss (`reason=4` / `reason=7`) and full DHCP restarts.

No modprobe options exist for `rtw88_pci`/`rtw88_core` in `/etc/modprobe.d/`, and Wi-Fi power saving is not disabled in `/etc/NetworkManager/NetworkManager.conf`.

### Verified Module Parameters (`modinfo`)
- `rtw88_pci`: `disable_aspm` (bool), `disable_msi` (bool)
- `rtw88_core`: `disable_lps_deep` (bool)

### Recommended Fix
1. Ship `/etc/modprobe.d/rtw88.conf` (or apply for affected Realtek chips):
   ```conf
   options rtw88_pci disable_aspm=1
   options rtw88_core disable_lps_deep=1
   ```
2. Disable NetworkManager Wi-Fi power saving in `/etc/NetworkManager/conf.d/wifi-powersave-off.conf`:
   ```ini
   [connection]
   wifi.powersave = 2
   ```
3. Also fix missing trailing newline in `/etc/NetworkManager/NetworkManager.conf` (`wifi.scan-rand-mac-address=no` has no newline at EOF).

---

## 3. Waybar `wifi_menu.sh` Blocks for 60–120+ Seconds Per Connection in Hyprland

**Severity:** High

### Evidence
In `/etc/skel/.config/waybar/scripts/wifi_menu.sh`:
```bash
notify-send "Wi-Fi" "Connecting to: $ssid..." --icon=network-wireless-symbolic -t 3000

if nmcli device wifi connect "$ssid" >/dev/null 2>&1; then
    ...
else
    password=$(rofi -dmenu -p "Password for $ssid:" -password -i)
    if [ -n "$password" ]; then
        notify-send "Wi-Fi" "Connecting to $ssid with password..." --icon=network-wireless-symbolic -t 3000
        nmcli connection delete id "$ssid" >/dev/null 2>&1
        if nmcli device wifi connect "$ssid" password "$password"; then
```

### Root Causes (Two Bugs Interacting)
1. **Synchronous `notify-send` hangs for 60 seconds each call:** Hyprland has **no notification daemon installed** (`mako`, `dunst`, and `swaync` are all missing). Every `notify-send` triggers D-Bus activation of `org.kde.plasma.Notifications.service`, which hangs for **60 seconds** and exits with status 1:
   ```text
   05:46:09 systemd[3852]: Started dbus-:1.1-org.freedesktop.Notifications@1.service.
   05:47:09 systemd[3852]: dbus-:1.1-org.freedesktop.Notifications@1.service: Failed with result 'exit-code'.
   05:47:09 systemd[3852]: Started dbus-:1.1-org.freedesktop.Notifications@2.service.
   05:48:09 systemd[3852]: dbus-:1.1-org.freedesktop.Notifications@2.service: Failed with result 'exit-code'.
   05:48:09 systemd[3852]: Started dbus-:1.1-org.freedesktop.Notifications@3.service.
   05:49:09 systemd[3852]: dbus-:1.1-org.freedesktop.Notifications@3.service: Failed with result 'exit-code'.
   ```
   Because `wifi_menu.sh` calls `notify-send` synchronously *before* `nmcli device wifi connect`, clicking a Wi-Fi network stalls for **60+ seconds** before `nmcli` even runs (and another 60 seconds after entering the password!).
2. **Disconnects active Wi-Fi before prompting for password:** Calling `nmcli device wifi connect "$ssid"` unconditionally on an unsaved WPA network immediately drops the current connection (`o1`), fails with `no secrets: No agents were available for this request`, triggers NM auto-reconnect back to `o1`, and only then asks for the password via `rofi`.

### Recommended Fix
1. Install and autostart a lightweight Wayland notification daemon (`mako` or `swaync`/`dunst`) in Hyprland.
2. In `wifi_menu.sh`:
   - Run `notify-send ... &` in the background (or use a short timeout) so notification issues can never stall network activation.
   - Check if a saved NM profile exists (`nmcli -t -f NAME connection show | grep -Fx "$ssid"`) first: if saved, use `nmcli connection up "$ssid"`; if unsaved and secured, prompt for the password *before* calling `nmcli device wifi connect`.

---

## 4. `systemd-networkd` and `systemd-networkd-wait-online.service` Conflict with `NetworkManager` (120s Boot Timeout)

**Severity:** High

### Evidence
- `/etc/systemd/system/multi-user.target.wants/` has **both** `NetworkManager.service` **and** `systemd-networkd.service` enabled.
- `/etc/systemd/system/network-online.target.wants/` has **both** `NetworkManager-wait-online.service` **and** `systemd-networkd-wait-online.service` enabled.
- `/etc/systemd/network/` is empty (no `.network` files).
- On boot, `/usr/lib/systemd/system-preset/90-systemd.preset` enabled `systemd-networkd` and `systemd-networkd-wait-online.service` (because GopiOS has no `/etc/systemd/system-preset/` override disabling them).
- Result in journal:
  ```text
  05:36:53 systemd[1]: Starting Wait for Network to be Online...
  05:38:53 systemd-networkd-wait-online[382]: Timeout occurred while waiting for network connectivity.
  05:38:53 systemd[1]: systemd-networkd-wait-online.service: Failed with result 'exit-code'.
  05:38:53 systemd[1]: Failed to start Wait for Network to be Online.
  ```
  This stalls `network-online.target` and dependent services (`smb`, `nmb`, etc.) for **2 full minutes (120s)** on every boot, and leaves `systemd-networkd-wait-online.service` in a permanent `failed` state.
- Additionally, `NetworkManager-wait-online.service` finishes in 0.4s (`05:36:56`) *before* `wpa_supplicant` starts (`05:36:57`), while `wlp1s0` is still being renamed from `wlan0`.

### Recommended Fix
1. Disable `systemd-networkd.service`, `systemd-networkd.socket`, and `systemd-networkd-wait-online.service` on NetworkManager-managed desktop installs.
2. Ship `/etc/systemd/system-preset/10-gopios.preset` explicitly disabling `systemd-networkd*` so systemd first-boot presetting does not re-enable them.

---

## 5. Split-Brain DNS: `systemd-resolved` via NSS vs Plain NM-Managed `/etc/resolv.conf`

**Severity:** Medium

### Evidence
- `systemd-resolved.service` is enabled and running (`sysinit.target.wants/systemd-resolved.service`).
- `/etc/nsswitch.conf` routes glibc name resolution directly to `systemd-resolved`:
  ```text
  hosts: mymachines resolve [!UNAVAIL=return] files myhostname dns
  ```
- Yet `/etc/resolv.conf` is a regular file managed by NetworkManager, **not** a symlink to `/run/systemd/resolve/stub-resolv.conf`:
  ```text
  -rw-r--r-- 1 root root 56 Dec  5 05:49 /etc/resolv.conf
  # Generated by NetworkManager
  nameserver 103.211.23.130
  ```
- `systemd-resolvconf` is not installed.

### Impact
Glibc programs resolve via `systemd-resolved` (using its cache/fallback/split-DNS), while non-glibc programs (Go binaries, static/musl tools, `dig`, containers) read `/etc/resolv.conf` directly and bypass `systemd-resolved`, leading to inconsistent DNS behavior (especially with VPNs or local domains).

### Recommended Fix
Pick one clean DNS architecture:
- Either symlink `/etc/resolv.conf -> /run/systemd/resolve/stub-resolv.conf` (and install `systemd-resolvconf`) so DNS caching, split-DNS, and DNSSEC via `systemd-resolved` actually work;
- Or disable `systemd-resolved.service` and let `NetworkManager` manage `/etc/resolv.conf` directly.
