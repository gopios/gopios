# KDE Plasma 6 — Screenshots & Screen Recording

GopiOS configures **unified screenshot shortcuts** across KDE Plasma 6 (via `/usr/local/bin/gopios-screenshot` + **Spectacle**) and Hyprland, so the same 4 keys work identically in both environments.

---

## 1. Screenshot Shortcuts

| Shortcut | Action | Destination |
| :--- | :--- | :--- |
| **`Print`** (or `PrtScn`) | Select area | Clipboard only (does not save a file) |
| **`Super + Print`** (`Meta + Print`) | Active monitor | Saves PNG to `~/Pictures/Screenshots/` only (does not copy to clipboard) |
| **`Ctrl + Shift + Print`** | Active window | Copies to clipboard **and** saves to `~/Pictures/Screenshots/` |
| **`Ctrl + Shift + Super + Print`** | All monitors | Copies to clipboard **and** saves to `~/Pictures/Screenshots/` |
| **`Super + Shift + S`** (`Meta + Shift + S`) | Open Spectacle GUI | Interactive overlay (annotate, delay, edit) |

> [!TIP]
> These bindings are configured via `/usr/share/kglobalaccel/gopios-screenshot.desktop` and `/etc/xdg/kglobalshortcutsrc` (plus `/etc/skel/.config/kglobalshortcutsrc`). You can customize them anytime in **System Settings → Keyboard → Shortcuts → GopiOS Screenshot**.

---

## 2. Screen Recording (Spectacle)

| Shortcut | Action |
| :--- | :--- |
| **`Meta + Shift + R`** (or **`Meta + R`**) | Start / stop Rectangular Region recording |
| **`Meta + Alt + R`** | Start / stop Full Screen recording |
| **`Meta + Ctrl + R`** | Start / stop Window recording |

Or interactively:
1. Press **`Super + Shift + S`** to open Spectacle.
2. Switch to the **Recording** tab.
3. Choose **Rectangular Region**, **Window**, or **Full Screen** and click **Start Recording**.
4. Click the recording indicator in the system tray to stop. Recordings are saved to `~/Videos/Screencasts/` (or your configured Spectacle save directory).

---

## 3. Advanced Recording & Streaming (OBS Studio)

For multi-source recording, microphone + desktop audio mixing, or streaming:
1. Install OBS Studio via **KDE Discover** (Flatpak) or `flatpak install flathub com.obsproject.Studio`.
2. Add a **Screen Capture (PipeWire)** source — PipeWire portal capture is enabled out of the box on GopiOS.
