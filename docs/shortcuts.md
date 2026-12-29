# GopiOS Essential Shortcuts & Quick Reference

Quick reference for screenshots, screen recording, software installation, and terminal hotkeys.

For full desktop-environment guides, see:
- **KDE Plasma 6:** `/usr/share/doc/gopios/kde/shortcuts.md` & `/usr/share/doc/gopios/kde/screenshots-and-recording.md`
- **Hyprland:** `/usr/share/doc/gopios/hyprland/shortcuts.md` & `/usr/share/doc/gopios/hyprland/screenshots-and-recording.md`

---

## 1. Screenshots & Screen Recording

### Unified Screenshot Shortcuts (KDE Plasma 6 & Hyprland)
| Shortcut | Action | Destination |
| :--- | :--- | :--- |
| **`Print`** | Select area | Clipboard only (does not save a file) |
| **`Super + Print`** | Active monitor | Saves PNG to `~/Pictures/Screenshots/` only (no clipboard) |
| **`Ctrl + Shift + Print`** | Active window | Copies to clipboard & saves to `~/Pictures/Screenshots/` |
| **`Ctrl + Shift + Super + Print`** | All monitors | Copies to clipboard & saves to `~/Pictures/Screenshots/` |

- **KDE Spectacle GUI:** `Super + Shift + S`

### Screen Recording
| Environment | Shortcut | Action |
| :--- | :--- | :--- |
| **KDE Plasma 6 (Spectacle)** | **`Meta + Shift + R`** / **`Meta + Alt + R`** / **`Meta + Ctrl + R`** | Record Region / Screen / Window |
| **Hyprland (`wf-recorder`)** | **`Super + Alt + R`** | Start / stop screen recording (`~/Videos/`) |

---

## 2. Installing Software & Dev Tools

| Need | Tool / Command |
| :--- | :--- |
| Everyday desktop apps (Flatpak) | **KDE Discover** or `flatpak install flathub <app-id>` |
| Curated rolling apps (Chrome, Brave, Zed, Antigravity, FDM) | **DAG** (`dag`) |
| System-integrated `[gopi_extra]` apps (e.g. Claude Desktop) | `sudo pacman -Syu claude-desktop` |
| Developer toolchains (Go, Node, Rust via Nix) | `dag dev install all` / `dag dev status` / `dag dev update` |
| Ubuntu / Fedora `.deb` & `.rpm` apps | **Linux Installer** (BoxBuddy / Distrobox) |

See `/usr/share/doc/gopios/managing-application-on-gopios.md` for details.

---

## 3. Terminal & Fish Shell Hotkeys

### Kitty & Ghostty
| Shortcut | Action |
| :--- | :--- |
| **`Ctrl + C`** | Copy selection if highlighted; otherwise send `SIGINT` |
| **`Ctrl + Shift + C`** | Always copy selection |
| **`Ctrl + V`** / **`Ctrl + Shift + V`** | Paste from clipboard |
| **`Ctrl + Alt + C`** / **`Ctrl + Alt + V`** | Force literal `SIGINT` / literal `Ctrl + V` |

### Fish Shell
| Shortcut | Action |
| :--- | :--- |
| **`Right Arrow`** (or `Ctrl + F`) | Accept inline autosuggestion |
| **`Alt + Right Arrow`** | Accept next word of autosuggestion |
| **`Tab`** | Interactive completion menu |
| **`Ctrl + R`** | Search command history |
| **`Ctrl + L`** | Clear terminal screen |

---

## 4. Key GopiOS Locations

- `/usr/share/doc/gopios/`: Full offline GopiOS docs (`kde/`, `hyprland/`, app & compiler guides).
- `~/Documents/osDocs/`: Per-user copy of quick shortcuts and GPG info.
- `~/.local/opt/dag/`: Rootless apps installed via `dag`.
- `~/.config/`: User configs (Fish, Kitty, Ghostty, Hyprland, Waybar, KDE).
