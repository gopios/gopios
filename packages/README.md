# GopiOS Packages Workspace

Unified packaging repository for GopiOS system and legacy packages:

- **`gopi_extra/`** — Pacman `[gopi_extra]` repo tooling (`build-aur.sh`, `sync-r2.sh`, `gopi_extra.list.txt`, and local `PKGBUILD`s such as `local/boxbuddy/PKGBUILD`).
- **`updated_packages/`** — Custom Arch PKGBUILD recipes (`gopi-pkg`, `templates/`, `source/*/`).
- **`legacy-appimage-hub/`** — Remaining standalone AppImage recipes (`firefox`, `opera`, `libreoffice`, `sublime-text`, `telegram`, `whatsapp`, `twitch`).

*(Rolling user desktop apps installed rootlessly via `dag`—`google-chrome`, `brave`, `claude-desktop`, `antigravity`, `freedownloadmanager`, `vscode`, `discord`, `obsidian`, `zed`—live in the standalone [`dag`](https://github.com/aka-kar/dag) repository.)*
