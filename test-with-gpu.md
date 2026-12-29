# Testing GopiOS ISOs with RX 550 GPU Passthrough (`test-with-gpu.sh`)

`test-with-gpu.sh` automates host VFIO configuration and launches GopiOS ISOs (via [`test.sh`](./test.sh)) with full PCIe passthrough for the **AMD Radeon RX 550** (`01:00.0` + HDMI/DP Audio `01:00.1`), including non-root VFIO access and `vendor-reset` support for the AMD Polaris reset bug.

---

## Hardware Verified on This Host

| Component | Device | PCI Address / IDs | Role |
|---|---|---|---|
| **CPU** | Intel Core i5-10400 | VT-x & VT-d supported | Host + KVM virtualization |
| **Motherboard** | Gigabyte H410M H | PCIe x16 root port `00:01.0` | Dedicated IOMMU group for GPU |
| **Host iGPU** | Intel UHD Graphics 630 | `00:02.0` (`8086:9bc5`) | Keeps driving host desktop monitor |
| **Passthrough GPU** | AMD Radeon RX 550 (Baffin/Polaris) | `01:00.0` (`1002:67ff`) | Passed through to VM via `vfio-pci` |
| **Passthrough Audio** | AMD Baffin HDMI/DP Audio | `01:00.1` (`1002:aae0`) | Passed through alongside GPU |

---

## Quick Start

### 1. Run one-time host setup (as your normal user, not root)
```bash
./test-with-gpu.sh --setup
```
> Run without `sudo` so `makepkg` can build `vendor-reset-dkms-git` cleanly; the script invokes `sudo` internally only for system configuration steps.

### 2. Reboot and enable Intel VT-d in BIOS
1. Reboot the host and enter BIOS (`Del` on Gigabyte H410M H).
2. Navigate to **Settings → IO Ports → VT-d** and set it to **Enabled**.
3. Save & exit BIOS, then boot back into GopiOS.

> **Is a host restart required?**  
> **Yes — one full reboot is mandatory** after `--setup`:
> - BIOS **VT-d** can only be enabled across a reboot.
> - Kernel parameters (`intel_iommu=on iommu=pt vfio-pci.ids=1002:67ff,1002:aae0`) and early `vfio-pci` initramfs binding only take effect on boot.
> - `kvm` group membership and unlimited `memlock` limits require a fresh session/reboot.

### 3. Verify readiness & cache VBIOS ROM after cold reboot
```bash
./test-with-gpu.sh --status
./test-with-gpu.sh --dump-rom
```
Every check should show `✅` (BIOS VT-d, IOMMU group, `vfio-pci` bound to `01:00.0` & `01:00.1`, `disable_idle_d3=1`, `power_state=D0`, patched `vendor-reset`, `/dev/vfio/<group>` writable without root, `memlock=unlimited`, QEMU, and OVMF). Dumping the VBIOS ROM once (`out/vm/vbios-1002-67ff.rom`) ensures `amdgpu` in the guest never hits `Unable to locate a BIOS ROM` (`error -22`) across repeated VM restarts.

### 4. Launch a VM with the RX 550
```bash
# Hybrid mode: VirtIO GTK window on your host monitor + real RX 550 inside guest
# (GopiOS auto-configures KWIN_DRM_DEVICES + DRI_PRIME to render on the RX 550 first)
./test-with-gpu.sh desktop

# Dedicated monitor mode: disables virtual VGA (-vga none), outputs directly
# to a physical monitor plugged into the RX 550
./test-with-gpu.sh desktop --gpu-only

# Boot the installed virtual disk instead of the installer ISO
./test-with-gpu.sh desktop --disk
```

---

## What `./test-with-gpu.sh --setup` Configures

1. **QEMU Desktop + UEFI Firmware + Build Tools**
   - Installs `qemu-desktop` (includes `qemu-system-x86`, GTK UI, VirtIO GPU, audio), `edk2-ovmf`, `dkms`, `git`, `base-devel`, and matching kernel headers (`linux-cachyos-lts-headers`).
2. **`vendor-reset-dkms-git` (AMD Polaris Reset & Linux 6.x D3hot Fix)**
   - Clones and builds `vendor-reset-dkms-git` from the AUR (or patches an already-installed `/usr/src/vendor-reset-*` DKMS tree in place).
   - Patches `src/amd/amdgpu/atom.c` (`<asm/unaligned.h>` → `<linux/unaligned.h>`) for **Linux 6.12+**.
   - Patches `src/amd/common.c` (`PCI_D3hot` → `PCI_D0` in `amd_common_post_reset()`) so `vendor-reset` does not drop the RX 550 and its HDMI audio into `D3hot` right before QEMU boots the guest (which otherwise causes `Invalid PCI ROM header signature: got 0x0000` and `amdgpu` probe `error -22`).
   - Enables auto-loading via `/etc/modules-load.d/vendor-reset.conf`.
   - Adds `/etc/udev/rules.d/99-vendor-reset.rules` so the RX 550 automatically sets `reset_method=device_specific`, `d3cold_allowed=0`, and `power/control=on` on both GPU (`01:00.0`) and HDMI audio (`01:00.1`).
3. **Early VFIO Binding (`/etc/modprobe.d/vfio.conf` + `/etc/mkinitcpio.conf`)**
   - `/etc/modprobe.d/vfio.conf`: binds `1002:67ff,1002:aae0` to `vfio-pci` with `disable_idle_d3=1` and `softdep` ordering (`vendor-reset` before `vfio-pci`, and `vfio-pci` before `amdgpu`/`radeon`/`snd_hda_intel`).
   - `/etc/mkinitcpio.conf`: backs up to `/etc/mkinitcpio.conf.vfio.bak`, prepends `vfio_pci vfio vfio_iommu_type1` directly to `MODULES=(...)`, runs `mkinitcpio -P`, and verifies `vfio-pci` is packed inside the initramfs via `lsinitcpio`. (Arch/CachyOS presets with `ALL_config="/etc/mkinitcpio.conf"` ignore `/etc/mkinitcpio.conf.d/` drop-ins.)
4. **Bootloader Kernel Parameters**
   - Automatically detects **systemd-boot** (`/boot/loader/entries/*.conf` & `/etc/sdboot-manage.conf`), **Limine**, or **GRUB**, backs up the config (`.vfio.bak`), and adds:
     ```text
     intel_iommu=on iommu=pt vfio-pci.ids=1002:67ff,1002:aae0 vfio-pci.disable_idle_d3=1
     ```
   - If your bootloader lives in a non-standard location, `--setup` prints the exact line to add manually.
5. **Non-Root VFIO Access & VBIOS ROM Cache**
   - Adds your user to the `kvm` group.
   - `/etc/udev/rules.d/10-vfio.rules`: grants `GROUP="kvm", MODE="0660"` on `/dev/vfio/*`.
   - `/etc/security/limits.d/99-vfio.conf`: sets `@kvm soft/hard memlock unlimited` so QEMU can pin guest RAM for VFIO DMA.
   - `/etc/systemd/user.conf.d/99-vfio-memlock.conf`: sets `DefaultLimitMEMLOCK=infinity` so terminals launched inside Wayland/X11 desktop sessions also inherit unlimited memlock.
   - Attempts to dump and validate (`0x55aa`) the RX 550 VBIOS ROM to `out/vm/vbios-1002-67ff.rom` (also runnable manually via `./test-with-gpu.sh --dump-rom`).

---

## Command Reference

| Command | Description |
|---|---|
| `./test-with-gpu.sh --status` | Show complete host passthrough readiness checklist |
| `./test-with-gpu.sh --setup` | Run full one-time host setup |
| `./test-with-gpu.sh --setup --skip-vendor-reset` | Run setup without building `vendor-reset-dkms-git` |
| `./test-with-gpu.sh --setup --skip-packages` | Run setup without calling `pacman` |
| `./test-with-gpu.sh --dump-rom` | Dump & validate RX 550 VBIOS ROM to `out/vm/vbios-1002-67ff.rom` |
| `./test-with-gpu.sh desktop` | Boot latest desktop ISO with RX 550 + VirtIO GTK window |
| `./test-with-gpu.sh desktop --gpu-only` | Boot latest desktop ISO outputting exclusively to RX 550 monitor |
| `./test-with-gpu.sh desktop --romfile <path>` | Boot with an explicit VBIOS ROM file |
| `./test-with-gpu.sh desktop --disk` | Boot already-installed desktop VM disk with RX 550 |
| `./test-with-gpu.sh --pci 01:00.0 desktop` | Override the auto-detected GPU PCI address |
| `./test-with-gpu.sh --revert` | Remove all host drop-in files created by `--setup` |

---

## Display Modes Explained

- **Default (`./test-with-gpu.sh desktop`) — Hybrid Mode (`-vga virtio -display gtk` + RX 550):**  
  Best when no monitor is plugged into the RX 550. You see the VM in the normal QEMU GTK window on your host Intel iGPU monitor while the guest OS still has direct PCIe access to the real RX 550 (`amdgpu`, Vulkan, OpenGL offload via `DRI_PRIME=1`, installer GPU detection, etc.).
- **Dedicated Monitor (`./test-with-gpu.sh desktop --gpu-only`) — Pure Passthrough (`-vga none`):**  
  Best when a monitor (or HDMI/DP dummy plug + remote desktop/Looking Glass) is attached directly to the RX 550. The guest desktop renders directly out of the RX 550 ports; the QEMU GTK window remains available to capture keyboard/mouse input (`Ctrl+Alt+G` to release).

---

## Verifying the RX 550 Inside the Guest VM

Once the guest boots, run:

```bash
# Confirm the RX 550 is visible and bound to amdgpu inside the guest
lspci -nnk | grep -A3 -iE "vga|display|amd"

# In hybrid mode, test OpenGL / Vulkan on the RX 550
DRI_PRIME=1 glxinfo -B | grep -iE "vendor|renderer"
vulkaninfo --summary
```

---

## Troubleshooting

- **`Devices in IOMMU group 2 are not bound to vfio-pci: 0000:01:00.0 (1002:67ff) -> amdgpu` (while `01:00.1` is on `vfio-pci`)**  
  The `kms` hook loaded `amdgpu` in the initramfs before `vfio-pci` was available (for example if `vfio_pci` was only placed in `/etc/mkinitcpio.conf.d/`, which `mkinitcpio` ignores whenever a preset defines `ALL_config="/etc/mkinitcpio.conf"`). Re-run:
  ```bash
  ./test-with-gpu.sh --setup --skip-packages --skip-vendor-reset
  ```
  Verify `lsinitcpio` reports `vfio-pci` inside your initramfs, then reboot.
- **`VFIO_MAP_DMA failed: Cannot allocate memory`**  
  Your current session still has a low `ulimit -l` (check with `ulimit -l`). Log out and back in (or reboot) after `--setup` so `/etc/security/limits.d/99-vfio.conf` and `/etc/systemd/user.conf.d/99-vfio-memlock.conf` apply.
- **VM hangs or RX 550 shows `(rev ff)` on second VM boot**  
  That is the classic AMD Polaris reset bug. Verify `vendor-reset` is active:
  ```bash
  lsmod | grep vendor_reset
  cat /sys/bus/pci/devices/0000:01:00.0/reset_method
  ```
  It should include `device_specific`. If not, run:
  ```bash
  sudo modprobe vendor-reset
  echo device_specific | sudo tee /sys/bus/pci/devices/0000:01:00.0/reset_method
  ```
- **VirtualBox conflict**  
  Do not run a VirtualBox VM at the same time as QEMU/KVM (`vboxdrv` and `kvm_intel` cannot both hold VMX hardware virtualization simultaneously).
- **Reverting the host back to normal**  
  Run `./test-with-gpu.sh --revert`, remove `intel_iommu=on iommu=pt vfio-pci.ids=...` from your bootloader entry (`.vfio.bak` backups are kept alongside modified bootloader files), and reboot.
