# Hyprland — Keyboard Shortcuts

Complete keybindings configured in `~/.config/hypr/hyprland.lua` on GopiOS.

---

## 1. Apps, Launcher & Bar

| Shortcut | Action |
| :--- | :--- |
| **`Super`** (tap) or **`Super + R`** | Toggle App Launcher (`rofi -show drun`) |
| **`Super + Q`** | Open Terminal (`kitty`) |
| **`Super + B`** | Toggle Waybar |
| **`Super + W`** | Open Wallpaper Switcher (`~/.config/waybar/scripts/wallpaper_menu.sh`) |

---

## 2. Window Focus & Workspaces

| Shortcut | Action |
| :--- | :--- |
| **`Super + Left / Right / Up / Down`** | Move window focus left / right / up / down |
| **`Super + Ctrl + Left / Right`** | Switch to previous / next workspace on current monitor |
| **`Super + Ctrl + Shift + Left / Right`** | Move active window to previous / next workspace |

---

## 3. Screenshots & Screen Recording

| Shortcut | Action |
| :--- | :--- |
| **`Print`** | Copy selected area to clipboard |
| **`Super + Print`** | Save active monitor screenshot to `~/Pictures/Screenshots/` |
| **`Ctrl + Shift + Print`** | Copy & save focused window screenshot |
| **`Ctrl + Shift + Super + Print`** | Copy & save all monitors screenshot |
| **`Super + Alt + R`** | Toggle screen recording (`wf-recorder`) |

See [Screenshots & Screen Recording](screenshots-and-recording.md) for details.

---

## 4. Per-Monitor Zoom

| Shortcut | Action |
| :--- | :--- |
| **`Shift + Mouse Scroll Up / Down`** | Zoom in / out on the monitor under the cursor (1.0x – 10.0x) |
| **`Super + Shift + Z`** | Reset zoom on all monitors to 1.0x |

---

## 5. Audio & Brightness Keys

| Key | Action |
| :--- | :--- |
| **`XF86AudioRaiseVolume`** / **`LowerVolume`** | Volume +/- 5% (`wpctl`, capped at 150%) |
| **`XF86AudioMute`** | Toggle audio output mute |
| **`XF86AudioMicMute`** | Toggle microphone mute |
| **`XF86MonBrightnessUp`** / **`Down`** | Screen brightness +/- 5% (`brightnessctl`) |

---

## 6. Terminal & Fish Shell Shortcuts

### Kitty & Ghostty (GopiOS clipboard defaults)
| Shortcut | Action |
| :--- | :--- |
| **`Ctrl + C`** | Copy & clear selection if text is highlighted; otherwise send `SIGINT` |
| **`Ctrl + Shift + C`** | Always copy selection to clipboard |
| **`Ctrl + V`** / **`Ctrl + Shift + V`** | Paste from clipboard |
| **`Ctrl + Alt + C`** | Force literal `SIGINT` (`^C`) |
| **`Ctrl + Alt + V`** | Send literal `Ctrl + V` (for Vim / Nano / Readline) |
