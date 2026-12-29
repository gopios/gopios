# GopiOS 2.5.9 — Changelog (Critical Security & Hardening)

- **Date:** 2026-12-16
- **Scope:** Audit Report `03-security-and-hardening.md`

---

## Changes

### 1. OpenSSH Hardened & Disabled by Default on Desktop
- Removed `/etc/ssh/sshd_config.d/permitroot.conf` (`PermitRootLogin yes`, `PermitEmptyPasswords yes`) from live and installed images.
- Added `/etc/ssh/sshd_config.d/10-gopios-hardening.conf` explicitly enforcing `PermitRootLogin no` and `PermitEmptyPasswords no`.
- Disabled `sshd.service` by default on Desktop and NVIDIA editions (remains enabled on Server edition with the hardened configuration).

### 2. Removed Unauthenticated Serial Console (`ttyS0`) Root Autologin
- Removed static enablement of `serial-getty@ttyS0.service` and deleted `/etc/systemd/system/serial-getty@ttyS0.service.d/autologin.conf` across both live and installed systems.

### 3. Host Firewall (`ufw`) Enabled by Default
- Configured `/etc/ufw/ufw.conf` with `ENABLED=yes` (default deny incoming, allow outgoing) and enabled `ufw.service` on Desktop/NVIDIA live and installed images.

### 4. Samba Disabled by Default & Hardened
- Disabled `smb.service` and `nmb.service` by default on Desktop/NVIDIA installations (opt-in only).
- Hardened `/etc/samba/smb.conf`: disabled anonymous guest access (`map to guest = Never`, `guest ok = no`, `valid users = @sambashare`) and tightened masks from `0777` to `0664` / `0775`.

### 5. Removed Passwordless `sudo` on Installed Systems
- Removed `/etc/sudoers.d/10-wheel-nopasswd` from `gopios/src` and stopped `setup-gopios.sh` from re-creating it on installed systems (standard password-authenticated `%wheel ALL=(ALL:ALL) ALL` is used; passwordless sudo remains live-ISO-only for `u1`).

### 6. Removed Plaintext Browser Password Store Override
- Removed `--password-store=basic` from `/etc/chromium-flags.conf`, `/etc/skel/.config/chrome-flags.conf`, and `/etc/skel/.config/chromium-flags.conf`.
- Re-enabled KWallet (`Enabled=true`) in `/etc/skel/.config/kwalletrc` and `/etc/xdg/kwalletrc` for encrypted credential storage.

### 7. Scoped Desktop Launcher Auto-Trust to One-Time Bundled Files
- Updated `/etc/skel/.config/autostart/trust-desktop.desktop` to trust only bundled `Get-Chrome.desktop` and `Get-Office.desktop` once and then remove itself, instead of trusting arbitrary `~/Desktop/*.desktop` files on every login.

### 8. Bound `windows-installer` VNC & RDP Ports to Loopback Only
- Updated `/usr/local/bin/windows-installer` (and `/usr/bin/windows-installer`) to bind `-p 127.0.0.1:8006:8006` and `-p 127.0.0.1:3389:3389` instead of `0.0.0.0`, added host `/proc/meminfo` RAM checks, `--stop-timeout 120`, and `--device /dev/net/tun`.

### 9. Pacman Keyring & Signature Verification Note
- Enabled `pacman-key --populate archlinux` alongside `gopios` keyring setup during live and target initialization.
- Note: Repo-level `SigLevel = Required DatabaseOptional` in `/etc/pacman.conf` requires signing the R2 `gopi-2-5` snapshot `.db` and `.pkg.tar.zst` files server-side first (currently `.db.sig` files are absent on the snapshot server).
