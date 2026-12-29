# Managing Applications on GopiOS

GopiOS keeps `[core]`, `[extra]`, and `[multilib]` pinned to a tested kernel and frozen shared libraries to prevent broken rolling-release updates. Applications are layered on top of that stable base so everyday software stays up to date without risking system stability.

---

## At a Glance: Which Tool Should You Use?

| What You Want to Install | Recommended Tool | How to Access | Why It Is Best |
| :--- | :--- | :--- | :--- |
| **Everyday Desktop Apps** (Spotify, Steam, Discord, VLC, LibreOffice, OBS) | **Flatpak** | **KDE Discover** or `flatpak install` | Sandboxed, self-contained runtimes, never breaks on OS updates. |
| **Curated Rolling Apps** (Google Chrome, Brave, Zed, Antigravity, Claude Desktop, Free Download Manager) | **DAG** | **DAG** app or `dag` CLI | Rootless per-user install (`~/.local/opt/dag/`), no `sudo`, automatic desktop launcher & CLI wrapper. |
| **Compilers & Dev Toolchains** (Go, Node.js, Rust, Python, Zig) | **DAG (`dag dev`) / Nix** | **DAG → Developer Tools** or `dag dev` | Multi-version & isolated from base OS, no root required. |
| **System-Integrated Extra Packages** (kernels, drivers, `boxbuddy`) | **Pacman (`[gopi_extra]`)** | `sudo pacman -S <pkg>` | System-wide packages managed alongside the pinned GopiOS base. |
| **Ubuntu / Debian / Fedora Apps** (`.deb`, `.rpm`, or PPA software) | **Linux Installer** | **Linux Installer** (BoxBuddy / Distrobox) | Runs full Linux containers and exports GUI apps to your desktop menu. |
| **Kernel, Drivers & Core OS** | **Pacman** | `sudo pacman -Syu` | Base OS maintenance only (always full upgrade, never partial `-Sy <pkg>`). |

---

## 1. Flatpak (Flathub) — Everyday Desktop Apps

For general desktop apps, gaming, media, and office tools, **Flatpak** is the primary method on GopiOS.

### Graphical Software Center (KDE Discover)
1. Open **Discover** from the Application Launcher.
2. Search for an app (e.g., *Spotify*, *Steam*, *Discord*, *VLC*, *Obsidian*, *GIMP*, *OBS Studio*).
3. Click **Install**.

### Command Line (`flatpak`)
```bash
# Search Flathub
flatpak search spotify

# Install an app
flatpak install flathub com.spotify.Client
flatpak install flathub com.valvesoftware.Steam

# Update all Flatpak apps
flatpak update
```

---

## 2. DAG — Curated Rolling Apps & Developer Toolchains

**DAG** (`dag` / `gopi`) is GopiOS's native app and developer gateway.

### A. Rootless Rolling Desktop Apps & Local `.deb` / `.pkg.tar.zst` Packages
Apps published to the GopiOS `dag/` catalog (such as `google-chrome`, `brave-bin`, `zed-bin`, `antigravity`, `claude-desktop`, and `freedownloadmanager`) — as well as standalone `.deb` or `.pkg.tar.zst` files — install rootlessly into your home directory (no `sudo` needed):
- **App files:** `~/.local/opt/dag/<id>/`
- **CLI wrappers:** `~/.local/bin/<bin>`
- **Desktop launcher & icon:** `~/.local/share/applications/dag-<id>.desktop` and `~/.local/share/icons/dag/<id>.png`

```bash
# Install from the GopiOS DAG rolling catalog
dag install claude-desktop
dag install google-chrome

# Install a local .deb, .pkg.tar.zst, or direct download URL rootlessly
dag -i ./app.deb
dag install ./package.pkg.tar.zst
dag install https://example.com/app.deb

# List, update, or remove DAG apps
dag list --available
dag update
dag remove claude-desktop
```

Open **DAG** from the Application Launcher (or run `dag` in a terminal) for the interactive menu. *(If a `.deb` reports missing Ubuntu-specific shared libraries during `dag`'s automatic `ldd` check, use **Linux Installer (BoxBuddy / Distrobox)** instead.)*

### B. Developer Toolchains via Nix (`dag dev`)
Manage compilers and runtimes without touching `/usr`:

```bash
# Check status of compilers, runtimes, and the Nix daemon
dag dev status

# Install the standard developer stack (Go, Node.js, Rust, Cargo)
dag dev install all

# Install specific compilers or tools
dag dev install go
dag dev install node
dag dev install rust

# Upgrade all Nix-installed tools
dag dev update

# Reclaim disk space by garbage-collecting old Nix generations
dag dev clean

# Launch an ephemeral dev shell
dag dev shell go
dag dev shell all
```

See [Working with Compilers on GopiOS](working-with-compilers-on-gopios.md) for the full compiler guide.

---

## 3. `[gopi_extra]` Pacman Packages

System-wide packages that integrate directly with the OS (custom kernels, drivers, `boxbuddy`, `dag`) live in GopiOS's `[gopi_extra]` pacman repository:

```bash
# Refresh databases and install a [gopi_extra] package safely
sudo pacman -Syu <pkg>
```

*(For Claude Desktop's host virtualization prerequisites shipped in Desktop/NVIDIA editions, see [Claude Desktop Requirements](claude-requirement.md).)*

---

## 4. Linux Installer (BoxBuddy / Distrobox)

When software only ships `.deb`, `.rpm`, or Ubuntu/Fedora instructions, use **Linux Installer** from the Application Launcher (or `distrobox` in a terminal):

```bash
# Create and enter an Ubuntu container
distrobox create --name ubuntu-env --image ubuntu:latest
distrobox enter ubuntu-env

# Install software inside the container and export its GUI launcher to GopiOS
sudo apt update && sudo apt install -y my-software
distrobox-export --app my-software
```

---

## 5. Safe Pacman Rules (Core OS Layer)

GopiOS pins `[core]`, `[extra]`, and `[multilib]` to verified snapshots.
- **Always run full upgrades:** `sudo pacman -Syu` (or `sudo pacman -Syu <pkg>` when installing a system package).
- **Never run partial upgrades:** avoid `sudo pacman -Sy <pkg>` without `-u`, which can cause shared library mismatches.
- Prefer **Flatpak**, **DAG**, or **Linux Installer** over Pacman whenever an app is available there.
