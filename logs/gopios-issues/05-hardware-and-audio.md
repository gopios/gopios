# 05 — Hardware, Firmware, and Audio Issues

## 1. Missing `sof-firmware` Package — Onboard Audio Completely Non-Functional

**Severity:** High

### Evidence
- Kernel boot log:
  ```text
  kernel: sof-audio-pci-intel-apl 0000:00:0e.0: DSP detected with PCI class/subclass/prog-if 0x040100
  kernel: sof-audio-pci-intel-apl 0000:00:0e.0: Overriding topology with MCLK mask 0x2 from NHLT
  kernel: sof-audio-pci-intel-apl 0000:00:0e.0: SOF firmware and/or topology file not found.
  kernel: sof-audio-pci-intel-apl 0000:00:0e.0:  Firmware file: intel/sof/sof-glk.ri
  kernel: sof-audio-pci-intel-apl 0000:00:0e.0:  Topology file: intel/sof-tplg/sof-glk-es8336-ssp2.tplg
  kernel: sof-audio-pci-intel-apl 0000:00:0e.0: Check if you have 'sof-firmware' package installed.
  kernel: sof-audio-pci-intel-apl 0000:00:0e.0: error: sof_probe_work failed err: -2
  ```
- `pacman -Q sof-firmware` → `error: package 'sof-firmware' was not found`.
- `/usr/lib/firmware/intel/sof*` does not exist.
- `/proc/asound/cards` confirms **zero physical soundcards** exist — only the fake DroidCam loopback device:
  ```text
   0 [Loopback       ]: Loopback - Loopback
                        Loopback 1
  ```
- Downstream symptoms in journal: `gsd-media-keys: Unable to get default sink / Unable to get default source`, ALSA errors in `fluidsynth`.

### Impact
Internal speakers, headphone jack, HDMI audio, and built-in microphone do not work at all on this Intel Gemini Lake laptop (nor on any modern Intel/AMD laptop requiring Sound Open Firmware, which covers almost all post-2019 Intel laptops).

### Recommended Fix
- Include `sof-firmware` (and `alsa-firmware` if targeting broader hardware) in the GopiOS desktop base image (`pacman -S sof-firmware`).

---

## 2. Missing SoundFont Breaks `fluidsynth.service`

**Severity:** Low / Medium

### Evidence
- `fluidsynth 2.5.1-1` is installed and globally enabled as a systemd user service (see [04-systemd-and-boot-issues.md](./04-systemd-and-boot-issues.md)).
- `/usr/share/soundfonts/` does not exist.
- Journal on every login:
  ```text
  fluidsynth: error: fluid_sfloader_load(): Failed to open '/usr/share/soundfonts/default.sf2': File does not exist.
  systemd[1391]: Failed to start FluidSynth Daemon.
  ```

### Recommended Fix
- Do not globally enable `fluidsynth.service` by default (it was pulled in as a dependency of `vlc-plugin-fluidsynth`). If MIDI synthesis is desired by default, also ship a soundfont package (e.g. `soundfont-fluid`).

---

## 3. Boot-Time SATA SSD NCQ Timeout & I/O Error (`sda`)

**Severity:** Medium (Hardware / Kernel quirk)

### Evidence
Kernel boot log on `/dev/sda` (`ATA MDRM02-128GB`):
```text
kernel: ata1.00: exception Emask 0x0 SAct 0x20 SErr 0x40000 action 0x6 frozen
kernel: ata1: SError: { CommWake }
kernel: ata1.00: failed command: READ FPDMA QUEUED
kernel: ata1.00: cmd 60/08:28:50:91:b9/00:00:06:00:00/40 tag 5 ncq dma 4096 in
        res 40/00:00:00:00:00/00:00:00:00:00/00 Emask 0x4 (timeout)
kernel: sd 0:0:0:0: [sda] tag#5 FAILED Result: hostbyte=DID_OK driverbyte=DRIVER_OK cmd_age=30s
kernel: I/O error, dev sda, sector 112824656 op 0x0:(READ) flags 0x80700 phys_seg 1 prio class 2
```

### Impact
Adds a **30-second stall** during early boot and risks filesystem corruption or hangs under disk load.

### Recommended Actions
- Check SMART health (`smartctl -a /dev/sda`) to rule out a failing SSD.
- If the drive is healthy but its controller has broken NCQ/ALPM firmware (common on budget 128 GB M.2 SATA SSDs in Gemini Lake laptops), test kernel parameters `libata.force=noncq` or `ahci.mobile_lpm_policy=1`.

---

## 4. Realtek USB SD Card Reader (`0bda:0129` / `rtsx_usb_sdmmc`) Silent Read Corruption

**Severity:** High (Data integrity / Removable media broken)

### Evidence
- Hardware: Realtek RTS5129 USB 2.0 Card Reader (`usb 1-4`, `idVendor=0bda`, `idProduct=0129`, driver `rtsx_usb` + `rtsx_usb_sdmmc`), running a 64 GB Ventoy exFAT SDXC card (`mmc1:59b4 SD64G`) in `ultra high speed SDR50` mode.
- The SD card opens cleanly on Windows, yet on GopiOS mounting `/dev/mmcblk1p1` failed with **different** read errors across consecutive retries without removing or writing to the card:
  - `05:40:42` & `06:39:25`:
    ```text
    exFAT-fs (mmcblk1p1): invalid boot record signature
    exFAT-fs (mmcblk1p1): failed to read boot sector
    exFAT-fs (mmcblk1p1): failed to recognize exfat type
    ```
  - `06:43:33` (sector 0–3 succeeded, then sector 4 zeroed + checksum mismatch):
    ```text
    exFAT-fs (mmcblk1p1): Invalid exboot-signature(sector = 4): 0x00000000
    exFAT-fs (mmcblk1p1): Invalid boot checksum (boot checksum : 0x284509e0, checksum : 0xa845090b)
    exFAT-fs (mmcblk1p1): invalid boot region
    ```
  - `06:47`: `fsck.exfat -r /dev/mmcblk1p1` got past the boot region and reported `ERROR: the cluster chain of root is broken. Truncate (y/N)?`.
- USB runtime power management is enabled on the reader (`/sys/bus/usb/devices/1-4/power/control` = `auto`, `autosuspend` = `2`).
- Additionally, `exfatprogs` is not shipped in the GopiOS base image.

### Impact
- Valid Windows-readable exFAT/Ventoy SD cards fail to mount on GopiOS.
- **Data-loss hazard:** Running `fsck.exfat -r` and accepting repair/truncation while the card reader returns corrupted reads can overwrite valid filesystem metadata and destroy data on the SD card.

### Recommended Actions
- Include `exfatprogs` in the base image.
- Ship a udev rule disabling USB autosuspend for Realtek `0bda:0129` (`ACTION=="add", SUBSYSTEM=="usb", ATTR{idVendor}=="0bda", ATTR{idProduct}=="0129", ATTR{power/control}="on"`) and test `options rtsx_usb polling_pipe=0`.
- Verify deterministic reads (`dd if=/dev/mmcblk1p1 bs=512 count=2048 iflag=direct | sha256sum` twice) before mounting or running `fsck`.

---

## 5. Other Hardware / Kernel Quirks Noted in Boot Logs

**Severity:** Informational / Low

- **Intel `i915` GPU:**
  - `i915 0000:00:02.0: [drm] *ERROR* conflict detected with stolen region: [mem 0x7c000000-0x7fffffff]`
  - `i915 0000:00:02.0: [drm] RC6 and powersaving disabled by BIOS` (higher idle power draw / battery drain unless BIOS enables RC6).
- **Touchpad (`HTIX5288:00 0911:5288`):**
  - `kwin_wayland: Libinput: event7 - HTIX5288:00 0911:5288 Touchpad: kernel bug: clickpad advertising right button.` (Needs a libinput quirk or kernel HID quirk if right-click behavior is off.)
- **Onboard MMC controller (`mmc0`):**
  - `mmc0: Failed to initialize a non-removable card` at boot.
- **ACPI lid switch:**
  - `ACPI: button: The lid device is not compliant to SW_LID.`
