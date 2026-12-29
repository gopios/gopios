# GopiOS 2.5.11 — Changelog (Hardware, Firmware & Audio)

- **Date:** 2026-12-16
- **Scope:** Audit Report `05-hardware-and-audio.md`

---

## Changes

### 1. Shipped `sof-firmware` & `alsa-firmware` for Onboard Audio
- Added `sof-firmware` and `alsa-firmware` to Desktop and NVIDIA package lists so modern Intel/AMD SOF DSP laptops (including Gemini Lake ES8336 and post-2019 Intel systems) have working speakers, headphone jack, HDMI audio, and built-in microphones out of the box.

### 2. Fixed `fluidsynth.service` Startup Failure
- Ensured `fluidsynth.service` is no longer globally enabled via systemd user presets (handled by `/etc/systemd/user-preset/99-default.preset`), preventing login failures due to missing `/usr/share/soundfonts/default.sf2`.

### 3. Realtek USB SD Card Reader (`0bda:0129` / `rtsx_usb`) Stability & `exfatprogs`
- Added `exfatprogs` (`mkfs.exfat`, `fsck.exfat`, `dump.exfat`) across Desktop, NVIDIA, and Server package sets.
- Added `/etc/udev/rules.d/50-rtsx-usb-no-autosuspend.rules` disabling USB runtime autosuspend (`power/control="on"`) for Realtek RTS5129 (`0bda:0129`).
- Added `/etc/modprobe.d/rtsx-usb.conf` (`options rtsx_usb polling_pipe=0`, verified against kernel `6.12.63-1-cachyos-lts`) to prevent silent read corruption on exFAT/SDXC cards.

### 4. Hardware-Specific Quirks Note
- SATA SSD NCQ timeouts (`libata.force=noncq` / `ahci.mobile_lpm_policy=1`) are drive-specific and are intentionally not forced globally so healthy SATA drives retain NCQ performance; affected hosts can add the kernel parameter in `/boot/loader/entries/gopios.conf`.
