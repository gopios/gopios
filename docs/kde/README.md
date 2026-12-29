# KDE Plasma 6 on GopiOS

GopiOS ships **KDE Plasma 6 (Wayland)** as its default desktop environment.

## Guides in This Folder

- **[Screenshots & Screen Recording](screenshots-and-recording.md)** — Spectacle hotkeys, screen capture, and OBS Studio.
- **[Shortcuts & Hotkeys](shortcuts.md)** — Window tiling, KRunner, Dolphin, Konsole/Kitty/Ghostty, and Fish shell shortcuts.

## Key KDE Defaults on GopiOS

- **Software Center (KDE Discover):** Backed by **Flatpak (Flathub)** for everyday desktop apps. For GopiOS rolling apps (Chrome, Brave, Zed, Antigravity, Free Download Manager), use **DAG** (`dag`); for `[gopi_extra]` system apps like `claude-desktop`, use `pacman`. See [Managing Applications](../managing-application-on-gopios.md).
- **Dolphin File Manager:** Configured to prompt before executing clicked scripts (`behaviourOnLaunch=alwaysAsk`) for safety.
- **Terminals:** Kitty and Ghostty are preconfigured so `Ctrl+C` copies selected text (or sends `SIGINT` when nothing is selected) and `Ctrl+V` pastes. Use `Ctrl+Alt+C` for forced `SIGINT` and `Ctrl+Alt+V` for literal `Ctrl+V`.
- **Audio & Video:** PipeWire + WirePlumber are enabled by default for Wayland screen sharing and audio routing.
