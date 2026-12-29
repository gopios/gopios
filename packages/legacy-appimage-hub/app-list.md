# AppImage Application Catalog & Build List

> **Note:** Apps that ship official upstream `.deb` or Linux tarballs (`google-chrome`, `brave`, `claude-desktop`, `antigravity`, `freedownloadmanager`, `vscode`, `discord`, `obsidian`, `zed`) are now installed directly via **DAG** (`dag get <app>` using `dag_package_url.yml` in `github.com/aka-kar/dag`) and have been removed from the legacy AppImage catalog.

This catalog documents remaining applications supported by `build-appimage.sh` in the **GopiOS `appimage-hub`** build system.

---

## Quick Start

```bash
# Build Google Chrome AppImage
./build-appimage.sh google-chrome

# Build Mozilla Firefox AppImage
./build-appimage.sh firefox

# Build Opera AppImage
./build-appimage.sh opera

# Build LibreOffice AppImage
./build-appimage.sh libreoffice

# List all supported recipes
./build-appimage.sh --list

# Clean build artifacts and temporary files
./build-appimage.sh --clean
```

All generated AppImages are placed in `./dist/`.

---

## Application Directory

### 🌐 Web Browsers

| App Identifier | Name | Source / Strategy | Description | Status |
| :--- | :--- | :--- | :--- | :---: |
| `firefox` | Mozilla Firefox | Official Mozilla Standalone Tarball | Fast, private, open-source browser from Mozilla | **Ready** |
| `opera` | Opera Browser | Official Opera Deb Repository | Feature-packed browser with built-in VPN, ad blocker, and AI | **Ready** |
| `microsoft-edge` | Microsoft Edge | Official Microsoft Deb | Microsoft's Chromium-based browser | Planned |
| `vivaldi` | Vivaldi Browser | Official Vivaldi Deb | Highly customizable power-user web browser | Planned |
| `tor-browser` | Tor Browser | The Tor Project Official Tarball | Privacy-focused browser routing traffic through the Tor network | Planned |
| `chromium` | Chromium | Arch / Official Binaries | Open-source foundation for Chrome and other modern browsers | Planned |

---

### 💼 Office & Productivity

| App Identifier | Name | Source / Strategy | Description | Status |
| :--- | :--- | :--- | :--- | :---: |
| `libreoffice` | LibreOffice | Official Document Foundation Linux packages | Full-featured open-source office suite (Writer, Calc, Impress, Draw) | **Ready** |
| `onlyoffice` | OnlyOffice Desktop Editors | Official OnlyOffice Deb / Release | Highly compatible MS Office alternative with modern interface | Planned |
| `notion` | Notion Desktop | Official / AUR Desktop wrapper | Workspace for notes, tasks, wikis, and databases | Planned |
| `xournalpp` | Xournal++ | GitHub Releases / Standalone | Handwriting and PDF annotation application | Planned |

---

### 💬 Communication & Collaboration

| App Identifier | Name | Source / Strategy | Description | Status |
| :--- | :--- | :--- | :--- | :---: |
| `telegram` / `telegram-desktop` | Telegram Desktop | Official Telegram Linux 64-bit Tarball | Fast and secure cloud-based messaging app | **Ready** |
| `whatsapp` / `whatsie` | WhatsApp Desktop | Official Whatsie Releases (GitHub) | Feature-rich WhatsApp Web desktop client | **Ready** |
| `slack` / `slack-desktop` | Slack | Official Slack Deb | Team collaboration and business messaging platform | Planned |
| `zoom` | Zoom Workplace | Official Zoom Deb | Video conferencing, webinars, and team chat | Planned |
| `thunderbird` | Mozilla Thunderbird | Official Mozilla Linux Tarball | Free and open-source email, calendar, and contacts client | Planned |
| `signal-desktop` | Signal Desktop | Official Signal APT Repository Deb | End-to-end encrypted private messaging | Planned |
| `element-desktop` | Element | Official Element Releases | Secure, decentralized Matrix collaboration app | Planned |

---

### 💻 Development & Text Editors

| App Identifier | Name | Source / Strategy | Description | Status |
| :--- | :--- | :--- | :--- | :---: |
| `sublime-text` | Sublime Text 4 | Official Sublime HQ Standalone Tarball | Sophisticated text editor for code, markup, and prose | **Ready** |
| `dbeaver` | DBeaver Community | Official DBeaver Deb / GitHub Releases | Universal database tool for developers and DBAs | Planned |
| `postman` | Postman | Official Postman Linux 64-bit Tarball | API platform for building and using APIs | Planned |
| `insomnia` | Insomnia | Official Insomnia Deb / GitHub Releases | Open-source API client for GraphQL, REST, WebSockets | Planned |

---

### 🎨 Media, Graphics & Entertainment

| App Identifier | Name | Source / Strategy | Description | Status |
| :--- | :--- | :--- | :--- | :---: |
| `vlc` | VLC Media Player | VideoLAN Standalone / Arch Package | Universal multimedia player and framework | Planned |
| `twitch` / `streamlink-twitch-gui` | Twitch Desktop | Official Streamlink Releases (GitHub) | Desktop application and stream browser for Twitch.tv | **Ready** |
| `spotify` | Spotify Desktop | Official Spotify APT Repository Deb | Digital music service giving access to millions of songs | Planned |
| `gimp` | GIMP | Official GIMP Flatpak/AppImage / Arch Package | GNU Image Manipulation Program | Planned |
| `inkscape` | Inkscape | Official Inkscape AppImage / Standalone | Professional vector graphics editor | Planned |
| `kdenlive` | Kdenlive | Official KDE / Arch Package | Powerful open-source non-linear video editor | Planned |
| `audacity` | Audacity | Official Audacity GitHub Releases | Multi-track audio editor and recorder | Planned |
| `obs-studio` | OBS Studio | Official OBS Project Releases | Free software for video recording and live streaming | Planned |
| `blender` | Blender | Official Blender Standalone Linux Tarball | 3D creation suite: modeling, rigging, animation, simulation | Planned |
| `mpv` | MPV Media Player | Arch / Standalone Release | Lightweight, highly configurable CLI/GUI media player | Planned |

---

### 🛠️ System Utilities & Security

| App Identifier | Name | Source / Strategy | Description | Status |
| :--- | :--- | :--- | :--- | :---: |
| `bitwarden` | Bitwarden Desktop | Official Bitwarden GitHub Releases | Secure open-source password manager | Planned |
| `keepassxc` | KeePassXC | Official KeePassXC AppImage / Standalone | Secure, cross-platform offline password manager | Planned |
| `filezilla` | FileZilla | Official FileZilla Standalone Tarball | Fast and reliable cross-platform FTP, FTPS, and SFTP client | Planned |
| `qbittorrent` | qBittorrent | Official / Standalone AppImage | Feature-rich, free, and open-source BitTorrent client | Planned |
| `peazip` | PeaZip | Official PeaZip Standalone Tarball | Free archiver and file manager | Planned |
| `balena-etcher` | balenaEtcher | Official Balena GitHub Releases | Flash OS images to SD cards & USB drives safely and easily | Planned |

---

## Build System Architecture

```
appimage-hub/
├── build-appimage.sh       # Unified entry point script
├── app-list.md             # This catalog documentation
├── tools/
│   └── appimagetool        # Official AppImage creation utility (x86_64)
├── recipes/                # Application-specific download and packaging recipes
│   ├── google-chrome.sh
│   ├── firefox.sh
│   ├── opera.sh
│   ├── libreoffice.sh
│   ├── brave.sh
│   ├── visual-studio-code.sh
│   ├── sublime-text.sh
│   ├── telegram.sh
│   ├── discord.sh
│   ├── whatsapp.sh
│   ├── twitch.sh
│   └── obsidian.sh
├── build/                  # Intermediate extraction and AppDir assembly (cleanable)
└── dist/                   # Final output directory containing generated .AppImage files
```

### Recipe Design Principles
1. **Always fetch latest stable upstream**: Pull canonical release binaries or repository packages directly without stale hardcoded revisions where possible.
2. **Proper Sandbox & Namespace Handling**: Chromium-based browsers (Chrome, Opera, Brave, VS Code, Discord) are automatically checked for unprivileged user namespaces (`unshare --user`) and gracefully configured so they run smoothly on all host environments.
3. **Desktop & Icon Integration**: High-resolution icons (256x256 or SVG) and `.desktop` files are properly populated at the AppDir root and in standard XDG locations so desktop integration and menus work seamlessly.
4. **Self-Contained & Reproducible**: Intermediate files are cached cleanly in `build/<app>/` and can be wiped with `--clean`.
