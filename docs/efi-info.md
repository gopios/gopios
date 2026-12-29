# GopiOS EFI Architecture & Dedicated Separate ESP

## 1. The Problem: Why Does the Windows EFI Partition Get Full?

When dual-booting Linux alongside Windows, the standard historical approach was to share the existing Windows **EFI System Partition (ESP)**. However, this causes severe issues on modern systems:

### The 100 MB Size Bottleneck
- Standard Windows 10 and 11 installations configure an ESP of only **100 MB** (or 260 MB on older OEM systems).
- The Windows Boot Manager and its telemetry/recovery components (`\EFI\Microsoft\Boot\`) occupy approximately **30–40 MB**.
- This leaves only **~50–60 MB of free space** on the partition.

### Modern Linux Kernel & Initramfs Requirements
GopiOS ships with a modern, high-performance kernel (CachyOS LTS) and enterprise-grade boot features:
| Boot Component | Typical Size |
| :--- | :--- |
| `vmlinuz-linux-cachyos-lts` | ~16 MB |
| `initramfs-linux-cachyos-lts.img` | ~45 MB |
| `initramfs-linux-cachyos-lts-fallback.img` | ~75 MB |
| CPU Microcode (`amd-ucode.img` / `intel-ucode.img`) | ~10 MB |
| **Total GopiOS Boot Files** | **~146 MB** |

When a Linux installer mounts the 100 MB Windows ESP to `/boot`, extracting or generating initramfs images immediately causes:
```
No space left on device
Error: write error: No space left on device
```
Even if a stripped initramfs barely squeezes in, the partition sits at **98–100% capacity**. The next Windows cumulative update or GopiOS kernel upgrade will fail catastrophically.

---

## 2. Architectural Comparison

| Architecture | How It Works | Strengths | Weaknesses |
| :--- | :--- | :--- | :--- |
| **Shared ESP** *(Legacy)* | Linux mounts the Windows 100 MB ESP to `/boot`. | Simple single partition. | • Overfills instantly.<br>• Windows updates can overwrite Linux bootloaders.<br>• Risk of corrupting Windows files. |
| **XBOOTLDR** *(Extended Bootloader)* | Windows ESP at `/efi`; a separate partition at `/boot` (`type=ea00`). | • Windows ESP gets only 200 KB.<br>• Kernels live on XBOOTLDR. | • More complex mount topology (`/efi` and `/boot`).<br>• Partition type GUID requirements. |
| **Dedicated Separate ESP** *(GopiOS Implementation)* | GopiOS creates its own independent 600 MiB ESP (`GOPI_ESP`) in free space. | • **100% isolation from Windows**.<br>• Windows ESP is never touched.<br>• Ample space (600 MiB, ~70% free) for multiple kernels & fallbacks.<br>• Clean uninstallation: deleting GopiOS cannot break Windows.<br>• Complies with 260 MiB FAT32 UEFI spec without wasting space. | Requires 600 MiB from unallocated disk space. |

---

## 3. GopiOS Dedicated Separate ESP Implementation

GopiOS implements the **Dedicated Separate ESP (600 MiB)** model across all installation modes:

```
+---------------------------------------------------------------------------------------------+
|                                    Physical Disk (GPT)                                      |
+-------------------+-------------------+--------------------+--------------------------------+
| Partition 1 (ESP) | Partition 2 & 3   | Partition 4 (ESP)  | Partition 5 (Root)             |
| Windows 100 MB    | Windows System/C: | GopiOS 600 MiB     | GopiOS Ext4 or LUKS2           |
| (100% Untouched)  | (100% Untouched)  | LABEL="GOPI_ESP"   | LABEL="gopios"                 |
|                   |                   | PARTLABEL="gopios-esp"|                             |
|                   |                   | Mount: /boot       | Mount: /                       |
+-------------------+-------------------+--------------------+--------------------------------+
```

### Key Technical Details:

1. **Partition Creation & Sizing (600 MiB)**:
   - The installer carves out **600 MiB** from the contiguous free space (or creates a 600 MiB partition on clean install).
   - Formats with: `mkfs.fat -F32 -n "GOPI_ESP" "$ESP_PART"`
   - Tags GPT PARTLABEL: `gopios-esp`
   - Sets GPT flag: `esp on` (GUID: `c12a7328-f81f-11d2-ba4b-00a0c93ec93b`)
   - **Why 600 MiB?** It safely exceeds the 260 MiB UEFI firmware FAT32 cluster minimum, provides ~420 MB of buffer for `mkinitcpio` generation and multi-kernel setups, and leaves more space for the root partition than a 1 GB layout.

2. **Windows Protection**:
   - The existing Windows ESP is **never mounted read-write**.
   - Not a single byte is written to the Windows ESP.
   - Windows ESP is never added to `/etc/fstab`.

3. **Dual-Boot Menu Integration**:
   - During installation, the installer inspects other ESP partitions on the system **read-only** (`mount -o ro`).
   - If Windows Boot Manager (`EFI/Microsoft/Boot/bootmgfw.efi`, ~30 MB) is detected, it is imported into `/mnt/boot/EFI/Microsoft`.
   - `systemd-boot` natively discovers this and automatically generates a **"Windows Boot Manager"** boot entry alongside **"GopiOS"**.
   - Users can seamlessly choose between GopiOS and Windows at boot time from the clean systemd-boot menu.

4. **Firmware NVRAM Registration**:
   - The installer runs `efibootmgr` directly from the live host environment.
   - Creates an independent UEFI NVRAM entry:
     ```bash
     efibootmgr --create --disk "$NVRAM_DISK" --part "$NVRAM_PART" \
                --label "GopiOS" --loader '\EFI\systemd\systemd-bootx64.efi'
     ```
   - Sets GopiOS as the primary boot target in `BootOrder`.
   - The original "Windows Boot Manager" NVRAM entry remains intact as a secondary fallback in firmware settings.

5. **Safe Reinstallation Handling**:
   - If the user later chooses **"Reinstall to Existing gopios Partition"**, the installer looks for `LABEL="GOPI_ESP"` or `PARTLABEL="gopios-esp"`.
   - It only formats GopiOS's dedicated ESP, guaranteeing that Windows ESP is never mistakenly wiped.
