# `[gopi_extra]` Pacman Repository (`gopi_extra/` → R2 `gopi_extra/os/x86_64/`)

GopiOS keeps `[core]`, `[extra]`, and `[multilib]` pinned to kernel 6.12 and frozen libraries. Packages in `[gopi_extra]` are system-wide pacman packages hosted at **`r2g:/gopi-os/gopi-2-5/gopi_extra/os/x86_64/`** — including custom kernels/drivers (`linux-cachyos-lts`, `nvidia-580xx-*`), desktop utilities (`mpvpaper`, `wlogout`, `dag`, `boxbuddy`), and apps that require pacman dependency resolution, `/usr/lib` paths, or setuid helpers.

*(Rootless desktop apps installed via `dag` into `~/.local/opt/dag/` live in [../../../dag/README.md](../../../dag/README.md) / `github.com/aka-kar/dag`.)*

## Build & Publish Workflow

1. **Build AUR packages** (as a regular user, never root):
   ```bash
   # Build all packages listed in packages/gopi_extra/gopi_extra.list.txt
   ./packages/gopi_extra/build-aur.sh --all --nodeps

   # Or build specific packages
   ./packages/gopi_extra/build-aur.sh --nodeps claude-desktop

   # Build and immediately push to [gopi_extra] on R2
   ./packages/gopi_extra/build-aur.sh --all --nodeps --push
   ```
   - Local custom `PKGBUILD`s in `packages/gopi_extra/local/<pkg>/PKGBUILD` automatically take precedence over AUR.

2. **Publish to R2 `gopi-os/gopi-2-5/gopi_extra/os/x86_64/`**:
   ```bash
   # Preview first
   ./packages/gopi_extra/sync-r2.sh --push --dry-run

   # Upload .pkg.tar.zst archives + updated gopi_extra.db/.files (and prune superseded old archives)
   ./packages/gopi_extra/sync-r2.sh --push
   ```

3. **Inspect or remove packages from `[gopi_extra]`**:
   ```bash
   ./packages/gopi_extra/sync-r2.sh --list
   ./packages/gopi_extra/sync-r2.sh --remove <pkgname>
   ```
