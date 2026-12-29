# Hyprland — Screenshots & Screen Recording

Hyprland on GopiOS uses **`grimblast`** (backed by `grim` + `slurp` + `wl-clipboard`) for screenshots and **`wf-recorder`** for screen recording, configured in `~/.config/hypr/hyprland.lua`.

---

## 1. Screenshot Shortcuts (`grimblast`)

| Shortcut | Action | Destination |
| :--- | :--- | :--- |
| **`Print`** | Select rectangular area | Clipboard only (with notification) |
| **`Super + Print`** | Active monitor (full screen) | Saves to `~/Pictures/Screenshots/screenshot_<date>.png` |
| **`Ctrl + Shift + Print`** | Focused window | Copies to clipboard & saves to `~/Pictures/Screenshots/` |
| **`Ctrl + Shift + Super + Print`** | All monitors (entire desktop) | Copies to clipboard & saves to `~/Pictures/Screenshots/` |

---

## 2. Screen Recording (`wf-recorder`)

| Shortcut | Action | Destination |
| :--- | :--- | :--- |
| **`Super + Alt + R`** | Start / stop screen recording (`~/.config/hypr/scripts/screen_record.sh`) | Saves to `~/Videos/` |

> [!TIP]
> To paste an image or text you copied earlier, Hyprland runs `cliphist` automatically (`wl-paste --watch cliphist store`).
