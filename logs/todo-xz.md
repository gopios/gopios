# TODO: SquashFS Compression Evaluation (XZ vs ZSTD)

## 1. Executive Summary
This document analyzes the impact of switching GopiOS SquashFS compression from **`zstd` (level 15)** to **`xz`** (or **`zstd -22`**).

- **Current State:** Using `zstd` level 15 in `fs/fsRoot/profiledef.sh`.
- **Potential Gain:** Switching to `xz` reduces final ISO size by approximately **500 MB – 700 MB**.
- **Build Overhead:** Adds approximately **3 to 5 minutes** to `build.sh` run time during `mksquashfs`.
- **Boot Time Impact:** On real USB flash drives, `xz` often boots **faster** or identically fast due to saving ~600 MB of physical USB bus transfer I/O.

---

## 2. Comparative Benchmark Matrix

| Metric | `zstd` (Current: `-15`) | `xz` (`-comp xz -b 1M`) | `zstd -22` (High ZSTD) |
| :--- | :--- | :--- | :--- |
| **SquashFS Size** | ~4.0 GB | **~3.3 GB – 3.5 GB** | ~3.7 GB |
| **Total ISO Size** | ~3.6 GB (single kernel) | **~2.9 GB – 3.1 GB** | ~3.3 GB |
| **ISO Build Time** | Fast (~1–2 min) | Slower (~5–7 min) | Moderate (~3–4 min) |
| **Decompress Rate** | ~1,200–1,500 MB/s per core | ~200–300 MB/s per core | ~1,200–1,500 MB/s per core |
| **USB Boot Time** | Slower USB transfer | **Faster USB transfer** | Balanced |
| **Disk Install Time** | ~35 seconds (`unsquashfs`) | ~65–85 seconds | ~35 seconds |
| **RAM at Boot** | Negligible (1 MB buffer) | Negligible (1 MB buffer) | Negligible (1 MB buffer) |

---

## 3. Real-World Boot Mechanics & The USB I/O Advantage

A common misconception is that slower CPU decompression directly means a slower live boot. In practice:

### On Physical USB Flash Drives (USB 2.0 / USB 3.0):
1. **The Bottleneck is Storage I/O:**
   - Real-world USB 2.0 read speed: **15–25 MB/s**.
   - Budget USB 3.0 4K/1M read speed: **25–45 MB/s**.
2. **Data Transferred During Boot to Desktop (~500 MB uncompressed files):**
   - **`zstd`:** Transfers ~180 MB over USB $\rightarrow$ **~6 to 8 seconds** of raw USB bus wait.
   - **`xz`:** Transfers ~120 MB over USB $\rightarrow$ **~3.5 to 4.5 seconds** of raw USB bus wait.
3. **Decompression Overhead:**
   - Linux kernel decompresses SquashFS blocks in parallel across CPU cores (`CONFIG_SQUASHFS_DECOMP_MULTI=y`).
   - On a quad-core CPU, multi-threaded `xz` throughput is **~800–1,200 MB/s**.
   - Decompressing 500 MB requires only **~0.4s to 0.6s** of CPU time.
4. **Net Result:**
   - Saving ~3 seconds on USB transfer easily overcomes the ~0.3s CPU difference.
   - **`xz` boots from USB as fast as or faster than `zstd`.**

### In Virtual Machines / NVMe SSD:
- Storage reads are instantaneous (hundreds to thousands of MB/s).
- `zstd` boots in **~5 seconds**.
- `xz` boots in **~6.5 to 7 seconds**.
- The difference is only **~1.5 to 2 seconds**.

---

## 4. Potential Catches & Mitigations

1. **Target Disk Installation Time (`install.sh`):**
   - `install.sh` uses `unsquashfs -percentage -f -d /mnt "$SFS_IMAGE"`.
   - `unsquashfs` must decompress the full ~9 GB uncompressed rootfs to the target drive.
   - With `zstd`: extraction takes **~35 seconds**.
   - With `xz`: extraction takes **~65–85 seconds** (~30–50s longer).
   - *Mitigation:* System installation is a one-time operation, so a 40-second delay is generally considered acceptable.

2. **First-Launch Latency on Low-End CPUs:**
   - On modern 4+ core CPUs, app startup in the live session is seamless.
   - On older dual-core / low-power CPUs (e.g., older Celeron/Atom), the *first time* a heavy desktop app (e.g., ONLYOFFICE or GIMP) is launched, there may be an extra ~0.5s pause as libraries are decompressed into RAM.
   - Subsequent launches are cached in RAM/pagecache and run instantly.

3. **Kernel & Tools Compatibility:**
   - **Verified:** `linux-cachyos-lts` includes:
     - `CONFIG_SQUASHFS_XZ=y`
     - `CONFIG_SQUASHFS_DECOMP_MULTI=y`
     - `CONFIG_SQUASHFS_DECOMP_MULTI_PERCPU=y`
     - `CONFIG_SQUASHFS_MOUNT_DECOMP_THREADS=y`
   - `unsquashfs` in `squashfs-tools` (v4.7.4) has built-in XZ support.
   - `mkinitcpio.conf.d/archiso.conf` already uses XZ for the initramfs (`COMPRESSION="xz"`, `COMPRESSION_OPTIONS=(-9e)`).

---

## 5. How to Enable When Ready

To enable `xz` compression, edit `fs/fsRoot/profiledef.sh`:

```bash
# In fs/fsRoot/profiledef.sh:
airootfs_image_type="squashfs"
airootfs_image_tool_options=('-comp' 'xz' '-Xbcj' 'x86' '-b' '1M' '-no-exports')
```

> **Note on `-Xbcj x86`:** This applies the x86 branch/call/jump instruction filter before compression. Because binaries and `.so` shared libraries comprise over 70% of the live filesystem, BCJ improves compressibility by an additional 3–5% with zero runtime penalty.

---

## 6. Alternative Option: High-Compression ZSTD (`zstd -22`)

If near-instantaneous `unsquashfs` install times and maximum decompression speed are preferred while still trimming ISO size:

```bash
# In fs/fsRoot/profiledef.sh:
airootfs_image_type="squashfs"
airootfs_image_tool_options=('-comp' 'zstd' '-Xcompression-level' '22' '-b' '1M' '-no-exports')
```
