# GopiOS 2.5.8 — Changelog (`PATH` & Shell Environment)

- **Date:** 2026-12-16
- **Scope:** Audit Report `01-path-and-shell-environment.md`

---

## Changes

### 1. System-Wide `$HOME/.local/bin` in `PATH` Across All Shells & GUI Sessions
- Created `/etc/skel/.local/bin` (and ensured `/home/$USERNAME/.local/bin` is created during installation) so fresh accounts always start with `~/.local/bin` present.
- Added `/etc/profile.d/local-bin.sh` to unconditionally prepend `$HOME/.local/bin` for POSIX `sh`, `bash`, `zsh`, and login sessions.
- Added `/etc/fish/conf.d/local-bin.fish` using `set -gx PATH` (no pre-existence requirement, so binaries installed into `~/.local/bin` mid-session are immediately found).
- Added `/etc/environment.d/20-local-bin.conf` (`PATH=${HOME}/.local/bin:${PATH}`) so systemd user services, KDE Plasma, Hyprland, Rofi, Waybar, and `.desktop` launchers inherit `$HOME/.local/bin`.
- Updated `/etc/skel/.config/hypr/hyprland.lua` to pass `PATH` in `dbus-update-activation-environment --systemd`.

### 2. Consolidated Redundant Nix & `XDG_RUNTIME_DIR` Definitions
- Kept canonical system-wide environment configuration in `/etc/profile.d/`, `/etc/fish/conf.d/`, `/etc/environment.d/`, `/etc/bash.bashrc`, and `/etc/zsh/zshrc`.
- Removed duplicate Nix / `XDG_RUNTIME_DIR` / conditional `~/.local/bin` snippets from `/etc/skel/.bashrc`, `/etc/skel/.zshrc`, `/etc/skel/.config/fish/config.fish`, `/etc/skel/.config/fish/conf.d/nix.fish`, and `/etc/skel/.config/fish/conf.d/xdg-runtime-dir.fish`.
- Stopped `setup-gopios.sh` from re-appending duplicate `XDG_RUNTIME_DIR` blocks into skeleton/user rc files.
