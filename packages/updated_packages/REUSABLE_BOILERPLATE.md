# GopiOS Reusable Package Management & Deployment Boilerplate

This directory (`updated_packages/`) serves as the standardized, isolated workspace for maintaining, building, verifying, and deploying packages to the GopiOS package repositories (hosted on `l8.off1`).

---

## 1. Directory Structure

```
updated_packages/
├── config.env                 # Centralized server, credentials, and paths configuration
├── gopi-pkg                   # Unified management CLI
├── .gitignore                 # Git ignore rules for binaries, DBs, and credentials
├── REUSABLE_BOILERPLATE.md    # Documentation and workflows
├── templates/
│   └── PKGBUILD.template      # Starter template for new custom packages
├── source/                    # Source package definitions & PKGBUILD recipes
│   ├── plymouth/              # Full Plymouth PKGBUILD recipe and hooks
│   └── hyprland/              # Upstream Hyprland PKGBUILD recipe
├── dist/                      # Staging directory for compiled .pkg.tar.zst packages
└── backups/                   # Automated pre-deployment backups (package + DBs)
```

---

## 2. Configuration (`config.env`)

The `config.env` file centralizes repository settings:
- **`REMOTE_HOST`**: Hostname of repository server (`l8.off1`).
- **`REMOTE_PORT`**: SSH port (`222`).
- **`REMOTE_USER`**: SSH user (`u1`).
- **`REMOTE_REPO_BASE`**: Base path (`/home/u1/d/gopi-repo`).
- **`DEFAULT_REPO_VERSION`**: Default target edition (`gopi-2-5`).
- **`HTTP_HOST` & `HTTP_PORT`**: Repository HTTP server endpoint (`192.168.9.8:2050`).
- **`LOCAL_CACHE`**: Path to local installer cache (`../package_cache`).
- **`SOURCE_DIR`**: Path to local source recipes (`./source`).

---

## 3. The `gopi-pkg` Command-Line Tool

`gopi-pkg` automates package management workflows.

### Command Reference

| Command | Description | Example |
|---|---|---|
| `./gopi-pkg fetch <pkgname>` | Clone official Arch package recipe into `source/<pkgname>` | `./gopi-pkg fetch plymouth` |
| `./gopi-pkg download-arch <repo> <pkgname>` | Download official prebuilt Arch `.pkg.tar.zst` into `dist/` | `./gopi-pkg download-arch extra hyprland` |
| `./gopi-pkg build <pkgname>` | Build package inside `source/<pkgname>` using `makepkg` | `./gopi-pkg build plymouth` |
| `./gopi-pkg verify <pkgfile>` | Inspect package metadata (`.PKGINFO`) and shared libraries (`.so`) | `./gopi-pkg verify dist/plymouth-26...pkg.tar.zst` |
| `./gopi-pkg deploy <pkgfile> <repo> [ver]` | Auto-backup old package/DB, upload, run `repo-add -R`, and sync `package_cache/` | `./gopi-pkg deploy dist/plymouth-26...pkg.tar.zst extra` |
| `./gopi-pkg status [ver]` | Display remote repository status and database files | `./gopi-pkg status` |

---

## 4. Standard Update Workflows

### Workflow A: Updating an Existing Package from Upstream (e.g., Plymouth 26)

1. **Download official binary** (or fetch recipe to customize):
   ```bash
   ./gopi-pkg download-arch extra plymouth
   ```
2. **Verify package dependencies and libraries**:
   ```bash
   ./gopi-pkg verify dist/plymouth-26.134.222-2-x86_64.pkg.tar.zst
   ```
3. **Deploy to target repository (`gopi-2-5`)**:
   ```bash
   ./gopi-pkg deploy dist/plymouth-26.134.222-2-x86_64.pkg.tar.zst extra
   ```
   *This automatically creates a snapshot backup under `backups/`, uploads the package, updates `extra.db.tar.gz` with `repo-add -R`, and synchronizes `../package_cache/`.*

### Workflow B: Building & Packaging a Custom GopiOS Tool

1. **Create package directory**:
   ```bash
   mkdir -p source/my-custom-tool
   cp templates/PKGBUILD.template source/my-custom-tool/PKGBUILD
   ```
2. **Edit `PKGBUILD`** with sources and build steps.
3. **Build package**:
   ```bash
   ./gopi-pkg build my-custom-tool
   ```
4. **Deploy package to `gopi_extra`**:
   ```bash
   ./gopi-pkg deploy dist/my-custom-tool-1.0.0-1-x86_64.pkg.tar.zst gopi_extra
   ```

---

## 5. Safety & Rollback Guarantee

- **Independent Repositories**: `gopi-2-4` and `gopi-2-5` are completely separate on the filesystem (`l8.off1`), preventing unintended regressions to previous releases.
- **Automated Snapshots**: Every `gopi-pkg deploy` automatically pulls down a backup of the existing package and the repository databases (`.db.tar.gz` and `.files.tar.gz`) before modifying anything on the remote server.
- **Cache Synchronization**: Whenever a package is updated, old versions in `../package_cache/` are replaced with the new version, ensuring `build.sh` always builds the ISO using the expected packages.
