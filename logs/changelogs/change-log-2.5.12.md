# GopiOS 2.5.12 — Changelog (Desktop Environment: GDM, KDE Plasma & Hyprland)

- **Date:** 2026-12-16
- **Scope:** Audit Report `06-desktop-gdm-kde-hyprland.md`

---

## Changes

### 1. Restored Valid `/etc/gdm/custom.conf` on Installed Systems
- Replaced `rm -f /mnt/etc/gdm/custom.conf` in `install.sh` (and added a fallback guard in `setup-gopios.sh`) with a clean default `/etc/gdm/custom.conf` (`WaylandEnable=true`, `InitialSetupEnable=false`, no `AutomaticLogin`), eliminating the repeated `gdm_settings_get_value: assertion 'settings->backends != NULL' failed` journal errors.

### 2. Cleaned Up GDM Session Menu Entries
- Removed creation of the redundant `/usr/share/wayland-sessions/default.desktop` symlink that caused a duplicate `Plasma (Wayland)` entry in GDM.
- Marked incomplete `gnome*.desktop` session entries (`Hidden=true`) when full GNOME (`gnome-control-center`) is not installed so GDM cleanly presents only `Plasma (Wayland)` and `Hyprland`.

### 3. Disabled Broken KDE Discover PackageKit Notifier & KGpg Autostart
- Marked `/etc/xdg/autostart/org.kde.discover.notifier.desktop` as hidden/disabled, eliminating `DiscoverPackageKitNotifier.so: libpackagekitqt6.so.2: cannot open shared object file` errors on every Plasma login.
- Marked `/etc/xdg/autostart/org.kde.kgpg.desktop` as hidden/disabled to reduce unnecessary background tray/RAM overhead on 4 GB laptops.

### 4. Fixed Desktop Config & Launcher Bugs
- Fixed `OnlyoOffice.AppImage` typo to `OnlyOffice.AppImage` in `/etc/skel/Desktop/Get-Office.desktop` and `/usr/bin/onlyoffice`.
- Updated `/usr/local/bin/gopios-touchpad-setup` to only write touchpad defaults into `kcminputrc` when keys are unset, preserving user customizations.
- Renamed `/usr/share/plasma/look-and-feel/kar` to `/usr/share/plasma/look-and-feel/Kar` to match `Id: "Kar"` in `metadata.json` and `LookAndFeelPackage=Kar` in `kdeglobals`.
- Verified `/etc/skel/.config/hypr/monitors.lua` uses generic auto-detection (`output = ""`) and `mako` is installed and autostarted in Hyprland.
