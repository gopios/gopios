#!/usr/bin/env bash
# Generates apps.json manifest for appimage-hub repository
set -eo pipefail

BASE_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DIST_DIR="${BASE_DIR}/dist"
ICONS_DIR="${BASE_DIR}/icons"
OUTPUT_JSON="${DIST_DIR}/apps.json"

mkdir -p "${DIST_DIR}" "${ICONS_DIR}"

cat << 'EOF' > "${OUTPUT_JSON}"
[
  {
    "id": "firefox",
    "name": "Mozilla Firefox",
    "filename": "Firefox-156.0.1-x86_64.AppImage",
    "version": "156.0.1",
    "size": "121M",
    "description": "Fast, private, and independent web browser by Mozilla",
    "category": "Web Browser",
    "icon": "icons/firefox.png",
    "exec": "firefox"
  },
  {
    "id": "opera",
    "name": "Opera Browser",
    "filename": "Opera-136.0.6008.22-x86_64.AppImage",
    "version": "136.0.6008.22",
    "size": "173M",
    "description": "Fast and secure web browser with built-in VPN and ad blocker",
    "category": "Web Browser",
    "icon": "icons/opera.png",
    "exec": "opera"
  },
  {
    "id": "libreoffice",
    "name": "LibreOffice",
    "filename": "LibreOffice-26.8.0-x86_64.AppImage",
    "version": "26.8.0",
    "size": "332M",
    "description": "Full-featured open-source office productivity suite",
    "category": "Office & Productivity",
    "icon": "icons/libreoffice.png",
    "exec": "libreoffice"
  },
  {
    "id": "sublime-text",
    "name": "Sublime Text 4",
    "filename": "Sublime-Text-4213-x86_64.AppImage",
    "version": "4213",
    "size": "27M",
    "description": "A sophisticated text editor for code, markup and prose",
    "category": "Development",
    "icon": "icons/sublime-text.png",
    "exec": "sublime_text"
  },
  {
    "id": "telegram",
    "name": "Telegram Desktop",
    "filename": "Telegram-7.2.9-x86_64.AppImage",
    "version": "7.2.9",
    "size": "99M",
    "description": "Fast and secure cloud-based messaging app",
    "category": "Communication",
    "icon": "icons/telegram.png",
    "exec": "Telegram"
  },
  {
    "id": "whatsapp",
    "name": "WhatsApp Desktop",
    "filename": "WhatsApp-6.1.1-x86_64.AppImage",
    "version": "6.1.1",
    "size": "159M",
    "description": "Feature-rich desktop messaging client for WhatsApp",
    "category": "Communication",
    "icon": "icons/whatsapp.png",
    "exec": "whatsie"
  },
  {
    "id": "twitch",
    "name": "Twitch Desktop",
    "filename": "Twitch-2.5.3-x86_64.AppImage",
    "version": "2.5.3",
    "size": "148M",
    "description": "Desktop stream browser and application for Twitch.tv",
    "category": "Media & Entertainment",
    "icon": "icons/twitch.png",
    "exec": "streamlink-twitch-gui"
  }
]
EOF

echo "==> Generated ${OUTPUT_JSON}"
