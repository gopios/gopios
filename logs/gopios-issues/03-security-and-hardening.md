# 03 — Critical Security & Hardening Issues

Multiple development/live-ISO debug overrides remain active on installed GopiOS 2.5 desktop hosts, creating **critical remote and local privilege-escalation exposures** out of the box.

---

## 1. OpenSSH Enabled with `PermitRootLogin yes` and `PermitEmptyPasswords yes`

**Severity:** Critical

### Evidence
- `sshd.service` is enabled in `/etc/systemd/system/multi-user.target.wants/sshd.service` and actively listening on `0.0.0.0:22` and `[::]:22`.
- `/etc/ssh/sshd_config.d/permitroot.conf`:
  ```sshconfig
  PermitRootLogin yes
  PermitEmptyPasswords yes
  ```
- No firewall is enabled (see #5 below).

### Impact
Any device on the local network (or public Wi-Fi) can connect to port 22 and attempt root login, including with an empty password if root or any account has no password set.

### Recommended Fix
- Remove `/etc/ssh/sshd_config.d/permitroot.conf` from installed systems (and restrict it strictly to isolated QEMU/CI test images if needed).
- Do not enable `sshd.service` by default on a desktop OS; let users opt in.
- Explicitly enforce `PermitRootLogin no` and `PermitEmptyPasswords no`.

---

## 2. Unauthenticated Root Autologin on Serial Console (`ttyS0`)

**Severity:** Critical (Security + Stability)

### Evidence
- `/etc/systemd/system/getty.target.wants/serial-getty@ttyS0.service` is enabled.
- `/etc/systemd/system/serial-getty@ttyS0.service.d/autologin.conf`:
  ```ini
  [Service]
  ExecStart=
  ExecStart=-/sbin/agetty -o '-p -f -- \\u' --noclear --autologin root - $TERM
  ```

### Impact
- Anyone with physical/hardware/hypervisor access to `ttyS0` immediately receives an unauthenticated root shell.
- On hosts without an active `ttyS0`, this also causes a permanent 10-second `agetty` crash loop (see [04-systemd-and-boot-issues.md](./04-systemd-and-boot-issues.md)).

### Recommended Fix
- Remove `/etc/systemd/system/serial-getty@ttyS0.service.d/autologin.conf` and disable `serial-getty@ttyS0.service` in production/installed images.

---

## 3. Pacman Signature Verification Completely Disabled (`SigLevel = Optional TrustAll`)

**Severity:** Critical

### Evidence
In `/etc/pacman.conf`, although `[options]` sets `SigLevel = Required DatabaseOptional`, **every single repository section overrides it** with `SigLevel = Optional TrustAll`:
- `[core]` → `SigLevel = Optional TrustAll`
- `[extra]` → `SigLevel = Optional TrustAll`
- `[gopi_extra]` → `SigLevel = Optional TrustAll`
- `[multilib]` → `SigLevel = Optional TrustAll`

### Impact
Pacman accepts completely unsigned or forged packages/databases from `gopi-os.siliconpin.in` without cryptographic verification. Any server compromise or TLS/MITM issue allows arbitrary root code execution on all GopiOS hosts.

### Recommended Fix
- Sign the GopiOS snapshot repositories and packages with a dedicated GopiOS signing key distributed via a `gopios-keyring` package, and restore `SigLevel = Required DatabaseOptional` (or `DatabaseRequired`) across all repos.

---

## 4. World-Writable Anonymous Guest Samba Share Enabled by Default

**Severity:** High

### Evidence
- Both `smb.service` and `nmb.service` are enabled in `/etc/systemd/system/multi-user.target.wants/`.
- `/etc/samba/smb.conf`:
  ```ini
  [global]
     workgroup = WORKGROUP
     security = user
     map to guest = Bad User

  [public]
     path = /srv/samba/public
     browseable = yes
     writable = yes
     guest ok = yes
     create mask = 0777
     directory mask = 0777
  ```
- Additionally, `nmbd` logs NetBIOS subnet conflicts (`Multiple (2) responses received for a query on subnet ... for name WORKGROUP<1d>`).

### Impact
Exposes SMB/NetBIOS ports (`137/udp`, `138/udp`, `139/tcp`, `445/tcp`) to every network the laptop connects to (including untrusted Wi-Fi) with unauthenticated read/write guest access and `0777` file/directory permissions.

### Recommended Fix
- Disable `smb.service` and `nmb.service` by default on desktop installs; require explicit user opt-in with authentication and safer masks (`0664` / `0775`).

---

## 5. Firewall (`ufw`) Installed But Disabled

**Severity:** High

### Evidence
- Both `ufw 0.36.2-5` and `gufw 26.04-1` are installed.
- `/etc/ufw/ufw.conf` has `ENABLED=no`.
- `ufw.service` is **not** enabled in `/etc/systemd/system/multi-user.target.wants/`.

### Impact
All listening services (`sshd`, `smbd`, `nmbd`, `kdeconnectd`, etc.) are directly exposed on all network interfaces with zero host-level packet filtering.

### Recommended Fix
- Enable `ufw.service` with a safe default desktop policy (`default deny incoming`, `default allow outgoing`, optionally allowing KDE Connect / mDNS only if needed).

---

## 6. Passwordless `sudo` for `wheel` Group

**Severity:** High (for a general-purpose desktop OS)

### Evidence
- `/etc/sudoers.d/10-wheel-nopasswd` exists on the installed system, and the primary user `kar` is in group `wheel`.

### Impact
Any compromised user-space process, browser exploit, or malicious script running as the desktop user can silently escalate to `root` via `sudo` without a password prompt.

### Recommended Fix
- Remove `10-wheel-nopasswd` on installed systems and use standard password-authenticated `%wheel ALL=(ALL:ALL) ALL`.

---

## 7. Chrome / Chromium Configured to Store Passwords in Plaintext

**Severity:** High

### Evidence
- `/etc/skel/.config/chrome-flags.conf`:
  ```text
  --password-store=basic
  ```
- `/etc/skel/.config/chromium-flags.conf`:
  ```text
  --password-store=basic
  ```
- `/etc/skel/.config/kwalletrc`:
  ```ini
  [Wallet]
  Default Wallet=kdewallet
  Enabled=false
  First Use=false
  ```

### Impact
`--password-store=basic` disables OS keyring encryption so Chromium/Chrome stores saved credentials and session cookies with no user keyring protection. Any process with read access to `~/.config/google-chrome` / `~/.config/chromium` can read all browser secrets.

### Recommended Fix
- Remove `--password-store=basic` and properly configure PAM auto-unlock for either `kwallet-pam` (with KWallet enabled) or `gnome-keyring`, avoiding keyring popups securely rather than disabling encryption.

---

## 8. Auto-Trusting All `~/Desktop/*.desktop` Files on Every Login

**Severity:** Medium

### Evidence
`/etc/skel/.config/autostart/trust-desktop.desktop`:
```ini
Exec=bash -c 'gio set ~/Desktop/*.desktop metadata::trusted true 2>/dev/null; chmod +x ~/Desktop/*.desktop 2>/dev/null'
```

### Impact
Runs on **every** login (not just first login), automatically marking any `.desktop` file downloaded or extracted to `~/Desktop` as executable and trusted, bypassing desktop launcher execution warnings.

### Recommended Fix
- Mark only the bundled `Get-Chrome.desktop` and `Get-Office.desktop` files as trusted once during user provisioning/first-run setup, then remove the autostart entry.

---

## 9. `windows-installer` Exposes Unauthenticated Windows Web VNC (`8006`) & RDP (`3389`) on `0.0.0.0`

**Severity:** High (when used)

### Evidence
`/usr/local/bin/windows-installer` launches `docker.io/dockur/windows` with `-p 8006:8006 -p 3389:3389` (binding all interfaces) while `ufw` is disabled.

### Recommended Fix
Bind loopback only (`-p 127.0.0.1:8006:8006 -p 127.0.0.1:3389:3389`); see [07-apps-scripts-and-maintenance.md](./07-apps-scripts-and-maintenance.md#L189-L216).
