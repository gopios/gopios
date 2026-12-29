# 04 — Systemd, Boot, and Packaging Hygiene Issues

## 1. `serial-getty@ttyS0.service` Crash-Looping Every 10 Seconds Forever

**Severity:** High

### Evidence
Journal logs show `serial-getty@ttyS0.service` failing and restarting continuously (114+ restarts within ~20 minutes of boot):
```text
05:56:50 systemd[1]: Started Serial Getty on ttyS0.
05:56:50 agetty[10792]: could not get terminal name: -22
05:56:50 agetty[10792]: -: failed to get terminal attributes: Input/output error
05:57:00 systemd[1]: serial-getty@ttyS0.service: Deactivated successfully.
05:57:01 systemd[1]: serial-getty@ttyS0.service: Scheduled restart job, restart counter is at 112.
```
Cause: `/etc/systemd/system/getty.target.wants/serial-getty@ttyS0.service` is statically enabled (with `/etc/systemd/system/serial-getty@ttyS0.service.d/autologin.conf`) on a laptop without a usable `ttyS0` UART.

### Impact
Constant process spawning, wakeups/power drain, and continuous journal log spam (hundreds of lines per hour), in addition to the root-autologin security risk noted in [03-security-and-hardening.md](./03-security-and-hardening.md).

### Recommended Fix
- Disable `serial-getty@ttyS0.service` and remove `/etc/systemd/system/serial-getty@ttyS0.service.d/autologin.conf`. (Systemd automatically starts serial gettys via `systemd-getty-generator` only when `console=ttyS0` is passed on the kernel command line.)

---

## 2. Missing User `99-default.preset` (`disable *`) Globally Enabled Every Systemd User Unit

**Severity:** High

### Evidence
- `/etc/systemd/user-preset/` contains only `00-pipewire.preset` (enabling PipeWire/WirePlumber and disabling `waybar.service` and `hypridle.service`).
- `/usr/lib/systemd/user-preset/` contains only `90-systemd.preset`.
- **Neither directory has a `99-default.preset` with `disable *`.** In systemd, the implicit fallback preset policy is `enable *`.
- Consequently, `/etc/systemd/user/default.target.wants/` and `graphical-session.target.wants/` have **every user service in `/usr/lib/systemd/user/` enabled globally**, including for `gdm-greeter`!

Enabled units that should **not** be globally enabled:
- `fluidsynth.service` → **fails on every login** (no `/usr/share/soundfonts/default.sf2` exists).
- `podman.service` → **fails on every login with `status=125`** (`Error: unexpected fd received from systemd: cannot listen on it`) because `podman.service` is socket-activated via `podman.socket`, never directly enabled in `default.target.wants`.
- `podman-restart.service`, `podman-auto-update.service`, `podman-clean-transient.service` → run even inside `gdm-greeter`, creating container overlay storage under `/run/gdm/home/gdm-greeter/.local/share/containers/` and logging `overlayfs` kernel warnings + failing on exit.
- `app-com.mitchellh.ghostty.service` → enabled in `graphical-session.target.wants/`, fails inside `gdm-greeter` and on session teardown.
- `mpris-proxy.service` → fails inside `gdm-greeter`.
- `filter-chain.service` → PipeWire example audio filter chain started unnecessarily for all users.
- `gcr-ssh-agent.service`, `gcr-ssh-agent.socket`, `ssh-agent.socket`, `gnome-keyring-daemon.service`, `p11-kit-server.service` → multiple conflicting SSH/secret agents all enabled simultaneously (`p11-kit-server.service` also fails on teardown).

### Recommended Fix
1. Add `/etc/systemd/user-preset/99-default.preset` containing:
   ```text
   disable *
   ```
2. Remove unintended symlinks from `/etc/systemd/user/{default,graphical-session,sockets,timers}.target.wants/` and re-run `systemctl --global preset-all` with clean presets (only PipeWire, WirePlumber, `xdg-user-dirs`, `systemd-tmpfiles-setup`, etc.).

---

## 3. Debug Service `gopios-boot-diag.service` Left Enabled in Production

**Severity:** Medium

### Evidence
`/etc/systemd/system/graphical.target.wants/gopios-boot-diag.service`:
```ini
[Service]
Type=oneshot
ExecStart=/bin/sh -c 'sleep 10; echo "=== GOPIS_BOOT_DIAG: GDM & USER SESSION ===" > /dev/ttyS0 2>/dev/null || true; journalctl -u gdm.service -u "user@1000.service" --no-pager > /dev/ttyS0 2>/dev/null || true; echo "=== GOPIS_BOOT_DIAG: END ===" > /dev/ttyS0 2>/dev/null || true'
```

### Impact
- Leftover VM/CI diagnostic unit that sleeps 10 seconds and dumps `gdm` and `user@1000` logs to `/dev/ttyS0` on every boot (even blocking `graphical.target` completion until finished).

### Recommended Fix
- Disable and remove `/etc/systemd/system/gopios-boot-diag.service` from installed images.

---

## 4. Leftover Live-ISO Installer Scripts & Broken References

**Severity:** Low / Medium

### Evidence
1. `/usr/local/bin/install-gopios` is left installed on the target system, but points to `/root/install.sh` (or `/usr/local/bin/install.sh`), which does not exist on an installed host.
2. `/etc/skel/.config/hypr/hyprland.lua` runs:
   ```lua
   hl.exec_cmd("/usr/local/bin/gopios-autorun-installer")
   ```
   `/usr/local/bin/gopios-autorun-installer` does not exist.
3. `/etc/skel/.config/autostart/gopios-first-setup.desktop` and `gpg-first-run.desktop` invoke `/opt/gopios-first-setup.sh` and `/opt/generate-gpg-key.sh` on every login unless those scripts self-remove their `.desktop` entries.

### Recommended Fix
- Clean up live-ISO installer binaries and Hyprland `gopios-autorun-installer` autostart during installation.

---

## 5. Unconditional Loading of Out-of-Tree / Unused Kernel Modules at Boot

**Severity:** Medium

### Evidence
- `/etc/modules-load.d/droidcam.conf` unconditionally loads `videodev` and `snd-aloop` on every boot (creating a permanent fake `Loopback 1` ALSA soundcard even when DroidCam is never used).
- `/etc/modules-load.d/v4l2loopback.conf` unconditionally loads out-of-tree `v4l2loopback`, tainting the kernel (`loading out-of-tree module taints kernel`).
- VirtualBox DKMS modules (`VBoxNetAdp`, `VBoxNetFlt`) are loaded at boot even when VirtualBox is not in use.

### Recommended Fix
- Load `snd-aloop` and `v4l2loopback` on demand (when DroidCam/OBS virtual camera is actually started) rather than unconditionally at boot.

---

## 6. Minor System Hygiene Issues

**Severity:** Low

- **Duplicate `dag` binary:** `/usr/bin/dag` (6.6 MB) and `/usr/local/bin/dag` (6.6 MB) are two separate identical binaries instead of one installed location (or a symlink), risking version drift during updates.
- **Primary user GID mismatch:** `sambashare` was created with GID `1000`, forcing the first human user `kar` to be created with `uid=1000(kar) gid=1001(kar)`. Creating `sambashare` as a system group (`groupadd -r`, GID < 1000) keeps standard `1000:1000` UID/GID alignment.
- **Duplicate entry in `/etc/locale.gen`:** `en_US.UTF-8 UTF-8` is uncommented twice.
- **Empty drop-in directory:** `/etc/systemd/system/getty@tty2.service.d/` exists but is completely empty.
- **Missing trailing newlines:** `/etc/NetworkManager/NetworkManager.conf`, `/etc/nix/nix.conf`, `/etc/default/useradd`, `/etc/lsb-release`, and `/etc/issue` lack trailing newlines. In particular, `/etc/issue` (`Welcome to GopiOS` with no newline) causes TTY login prompts to render mashed together (`Welcome to GopiOSl0 login:`), and appending to `/etc/default/useradd` or `nix.conf` corrupts the last directive.
- **Unused `atop-rotate.timer` enabled:** `atop 2.12.1-1` is installed and `atop-rotate.timer` fires daily even though `atop.service` is disabled and `/var/log/atop` is empty.
- **Duplicate `plymouth-quit.conf` drop-ins:** Identical drop-in exists in both `/etc/systemd/system/display-manager.service.d/plymouth-quit.conf` and `/etc/systemd/system/gdm.service.d/plymouth-quit.conf` (and `display-manager.service` symlinks to `gdm.service`).
- **Missing `journald` size cap:** `/etc/systemd/journald.conf` leaves `SystemMaxUse=` unset; combined with the `agetty` + `rtw_8821ce` log spam, journals can grow large on small SSDs.
