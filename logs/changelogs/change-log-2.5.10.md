# GopiOS 2.5.10 — Changelog (Systemd, Boot & Packaging Hygiene)

- **Date:** 2026-12-16
- **Scope:** Audit Report `04-systemd-and-boot-issues.md`

---

## Changes

### 1. Eliminated Global Over-Enabling of Systemd User Units (`99-default.preset`)
- Added `/etc/systemd/user-preset/99-default.preset` containing `disable *` so `systemctl --global preset-all` no longer enables every installed user unit globally (including inside `gdm-greeter`).
- Updated `/etc/systemd/user-preset/00-pipewire.preset` to explicitly enable PipeWire/WirePlumber/`gpg-agent.socket` and disable `waybar.service`, `hypridle.service`, and `mako.service`.
- Cleared stale `/etc/systemd/user/*.target.wants` symlinks before running `systemctl --global preset-all` in both `customize_airootfs.sh` and `setup-gopios.sh`, stopping `fluidsynth.service`, `podman.service`, `podman-restart.service`, `app-com.mitchellh.ghostty.service`, `mpris-proxy.service`, `filter-chain.service`, and `p11-kit-server.service` from auto-starting/failing across sessions.

### 2. Removed Leftover Debug & Live-ISO Artifacts on Installed Systems
- Disabled and removed `serial-getty@ttyS0.service` (and added `disable serial-getty@ttyS0.service` to `/etc/systemd/system-preset/10-gopios.preset`), eliminating the 10-second `agetty` crash loop.
- Added explicit removal of leftover `gopios-boot-diag.service`, `/usr/local/bin/install-gopios`, `/usr/bin/install-gopios`, and `Install-GopiOS.desktop` (Desktop, `/usr/share/applications/`, and `/etc/skel/.local/share/applications/`) during target installation in `install.sh`.
- Guarded `gopios-autorun-installer` in `hyprland.lua` so it only runs when present on the live ISO.

### 3. Stopped Unconditional Boot Loading of DroidCam / `v4l2loopback` Modules
- Removed unconditional `/etc/modules-load.d/v4l2loopback.conf` creation and commented out boot-time loading in `/etc/modules-load.d/droidcam.conf` so fake `Loopback 1` ALSA soundcards and out-of-tree kernel taints are not created unless explicitly used.

### 4. System Hygiene Fixes
- Deduplicated `dag` binary: install once at `/usr/bin/dag` and symlink `/usr/local/bin/dag -> /usr/bin/dag` (saves ~6.6 MB).
- Changed `groupadd sambashare` to `groupadd -r sambashare` (system GID < 1000) so the first human user gets aligned `1000:1000` UID/GID.
- Deduplicated `en_US.UTF-8 UTF-8` writes to `/etc/locale.gen`.
- Removed empty `/etc/systemd/system/getty@tty2.service.d` and duplicate `display-manager.service.d/plymouth-quit.conf` drop-in.
- Disabled unused `atop-rotate.timer` via `10-gopios.preset` and setup scripts.
- Added `/etc/systemd/journald.conf.d/10-gopios-limits.conf` (`SystemMaxUse=200M`, `RuntimeMaxUse=100M`).
- Fixed missing trailing newlines in `/etc/issue`, `/etc/default/useradd`, `/etc/lsb-release`, and `/opt/nix.conf`.
