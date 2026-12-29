# Claude Desktop Requirements on GopiOS

`claude-desktop` (Anthropic's official Electron desktop app — Chat, Cowork, and Claude Code) is distributed as a rootless **DAG** package (`dag/` catalog), provided GopiOS Desktop and NVIDIA editions ship the host virtualization packages required by **Claude Cowork's** local micro-VM.

---

## Why Host Packages Are Needed

Out of `claude-desktop`'s **38 direct pacman dependencies**, **35 are already installed** on GopiOS Desktop and NVIDIA editions (including `gtk3`, `mesa`, `libpipewire`, `libsecret`, `xdg-desktop-portal`, `socat` via `kwallet-pam`, and `bubblewrap` via `flatpak`).

Only **3 direct virtualization packages** are missing from the base Desktop/NVIDIA package lists:
- **`qemu-system-x86`** — x86_64 QEMU emulator for Cowork's local VM
- **`edk2-ovmf`** — UEFI firmware for the Cowork VM
- **`virtiofsd`** — VirtioFS daemon for sharing workspace directories with the VM

---

## Full Package List & Size Estimate

Installing those 3 direct packages pulls in **15 transitive dependencies** (**18 packages total**):

| Package | Type | Repo | Download (`.pkg.tar.zst`) | Installed Size |
| :--- | :--- | :--- | ---: | ---: |
| `qemu-system-x86` | Direct | `extra` | 6.06 MiB | 53.32 MiB |
| `edk2-ovmf` | Direct | `extra` | 8.34 MiB | 27.05 MiB |
| `virtiofsd` | Direct | `extra` | 0.93 MiB | 2.55 MiB |
| `capstone` | Transitive (`qemu-system-x86`) | `extra` | 0.96 MiB | 14.33 MiB |
| `rdma-core` | Transitive (`qemu-system-x86`) | `extra` | 2.48 MiB | 9.64 MiB |
| `qemu-common` | Transitive (`qemu-system-x86`) | `extra` | 1.87 MiB | 4.43 MiB |
| `wolfssl` | Transitive (`qemu-system-x86`) | `extra` | 0.94 MiB | 4.37 MiB |
| `seabios` | Transitive (`qemu-system-x86`) | `extra` | 0.17 MiB | 1.04 MiB |
| `ndctl` | Transitive (`qemu-system-x86`) | `extra` | 0.37 MiB | 0.94 MiB |
| `vde2` | Transitive (`qemu-system-x86`) | `extra` | 0.20 MiB | 0.69 MiB |
| `dtc` | Transitive (`qemu-system-x86`) | `extra` | 0.15 MiB | 0.56 MiB |
| `libxdp` | Transitive (`qemu-system-x86`) | `extra` | 0.09 MiB | 0.43 MiB |
| `libtraceevent` | Transitive (`ndctl`) | `extra` | 0.16 MiB | 0.40 MiB |
| `libtracefs` | Transitive (`ndctl`) | `extra` | 0.22 MiB | 0.38 MiB |
| `libcbor` | Transitive (`qemu-system-x86`) | `extra` | 0.04 MiB | 0.17 MiB |
| `libslirp` | Transitive (`qemu-system-x86`) | `extra` | 0.07 MiB | 0.16 MiB |
| `qemu-system-x86-firmware` | Transitive (`qemu-system-x86`) | `extra` | 0.02 MiB | 0.12 MiB |
| `libaio` | Transitive (`qemu-system-x86`) | `core` | 0.02 MiB | 0.04 MiB |
| **Total (18 packages)** | | | **23.09 MiB** | **120.63 MiB** |

### Estimated Size Impact
- **GopiOS ISO impact (compressed)**: **~23 MiB**
- **Installed disk footprint (uncompressed)**: **~121 MiB**
- **Claude Desktop app itself (installed on demand via DAG)**: **~235 MiB** download / **~644 MiB** extracted under `~/.local/opt/dag/claude-desktop/`

---

## Runtime Integration Notes (DAG Rootless Setup)

1. **`/usr/bin/virtiofsd` symlink**: Arch's `virtiofsd` package installs `/usr/lib/virtiofsd`. GopiOS creates `/usr/bin/virtiofsd -> ../lib/virtiofsd` in `setup-gopios.sh` / `customize_airootfs.sh` when `/usr/lib/virtiofsd` is present so Cowork finds `virtiofsd` on `PATH`.
2. **DAG entrypoint**: `sync-dag-r2.sh` points `claude-desktop` directly to `usr/lib/claude-desktop/claude-desktop` (bypassing the pacman wrapper script that hardcodes `/usr/lib/claude-desktop/`).
3. **Sandbox**: Rootless `dag` extracts without setuid root on `chrome-sandbox`; Electron uses unprivileged user namespaces on GopiOS just like `google-chrome`, `brave-bin`, and `antigravity`.
4. **Included editions**: Added to `gopi-desktop.packages.amd64` and `gopi-nvidia.packages.amd64` (excluded from `gopi-server.packages.amd64`).
