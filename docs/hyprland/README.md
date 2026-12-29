# Hyprland on GopiOS

GopiOS configures Hyprland with a **Lua configuration** (`~/.config/hypr/hyprland.lua`), **Waybar**, **Rofi**, **Mako** notifications, **swww** wallpapers, **cliphist** clipboard history, and **hypridle/hyprlock**.

## Guides in This Folder

- **[Screenshots & Screen Recording](screenshots-and-recording.md)** — `grimblast` and `wf-recorder` shortcuts.
- **[Shortcuts & Hotkeys](shortcuts.md)** — Complete keybindings from `~/.config/hypr/hyprland.lua`.
- **[Waybar & Hyprland Dependencies](waybar-dependencies.md)** — Package, font, and systemd service checklist.

---

## 1. Configuration Files

- **Main Hyprland config:** `~/.config/hypr/hyprland.lua`
- **Monitor overrides (optional):** `~/.config/hypr/monitors.lua` (loaded automatically; falls back to auto-detected preferred mode/scale if absent)
- **Idle / lock daemon:** `~/.config/hypr/hypridle.conf`
- **Waybar config & scripts:** `~/.config/waybar/config.jsonc` and `~/.config/waybar/scripts/`
- **Rofi config:** `~/.config/rofi/`

### Autostart Services (`hyprland.lua`)
On session start, Hyprland launches:
- `hypridle` (idle DPMS off/on + `hyprlock`)
- `mako` (Wayland notifications)
- `waybar` (status bar)
- `swww-daemon` (wallpaper daemon)
- `wl-paste --watch cliphist store` (text + image clipboard history)
- `/usr/lib/polkit-kde-authentication-agent-1` (authentication prompts)

---

## 2. Reloading Components

```bash
# Reload Waybar after editing ~/.config/waybar/config.jsonc or style.css
pkill -USR2 waybar

# Or toggle Waybar with Super + B
```

---

## 3. Troubleshooting

### Nix GUI apps failing to open (`EGL` / `GLFW` error 65542)
- **Cause:** Nix-installed GPU-accelerated apps on non-NixOS hosts cannot access host OpenGL/Vulkan drivers cleanly.
- **Fix:** Use native packages (or Flatpak / DAG) for GPU-accelerated apps instead of Nix:
  ```bash
  nix profile remove kitty
  sudo pacman -S kitty
  ```

### Waybar weather widget
- External `wttr.in` weather lookups are opt-in on GopiOS. Set `GOPIOS_WEATHER_ENABLE=1` (and optionally `GOPIOS_WEATHER_LOCATION="City"`) in your environment if you want live weather in Waybar.

### Missing icons in Waybar
- Ensure `ttf-jetbrains-mono-nerd` is installed and rebuild the font cache (`fc-cache -fv`). See [Waybar & Hyprland Dependencies](waybar-dependencies.md).
