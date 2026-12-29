# Waybar Dependencies & Needed Software for Arch Linux

This document lists all software packages, system services, and fonts required to run this Waybar configuration and its helper scripts on a fresh Arch Linux installation.

---

## 🚀 Quick Install Command

Run the following command in terminal to install all official Arch repository packages at once:

```bash
sudo pacman -S --needed \
    waybar \
    hyprland \
    networkmanager \
    bluez \
    bluez-utils \
    util-linux \
    rofi-wayland \
    libnotify \
    pipewire \
    pipewire-pulse \
    wireplumber \
    libpulse \
    power-profiles-daemon \
    lm_sensors \
    python \
    ttf-jetbrains-mono-nerd \
    ttf-roboto
```

---

## 📋 Categorized Package Breakdown

### 1. Core Compositor & Status Bar
* **`waybar`**: The status bar itself.
* **`hyprland`**: Wayland compositor (provides workspace, window, and submap integration via `hyprctl`).

### 2. Connectivity (Networking & Bluetooth)
* **`networkmanager`**: Provides `nmcli` for Wi-Fi and Wired network management.
* **`bluez` & `bluez-utils`**: Bluetooth protocol stack and CLI utility (`bluetoothctl`).
* **`util-linux`**: Provides `rfkill` to quickly toggle wireless/bluetooth hardware states.
* **`rofi-wayland`**: Provides the interactive GUI menu for network switcher, bluetooth menu, power menu, and audio switcher.
* **`libnotify`**: Provides `notify-send` for desktop status popups when switching networks/bluetooth/audio/power states.

### 3. Audio & Sound Controls
* **`pipewire` & `pipewire-pulse`**: Wayland audio server.
* **`wireplumber`**: Session manager for PipeWire (provides `wpctl` for volume and mute control).
* **`libpulse`**: Provides `pactl` used by `scripts/audio_switcher.sh` to switch audio output sinks.

### 4. Power & Hardware Monitoring
* **`power-profiles-daemon`**: Manages power profiles (Performance / Balanced / Power Saver).
* **`lm_sensors`**: Reads CPU and hardware thermal sensors via `/sys/class/hwmon`.

### 5. Script Dependencies
* **`python`**: Runs `scripts/weather.py` (weather forecast) and `scripts/media.py` (MPRIS media playback tracking via DBus).
* **`systemd`**: Provides `busctl` (built into systemd) for MPRIS DBus media controls.

### 6. Fonts & Icons (Essential for UI Render)
* **`ttf-jetbrains-mono-nerd`**: Primary font providing JetBrains Mono and all Nerd Font icons (``, `󰈀`, `󰖪`, ``, `󰂱`, `󰂲`, ``, ``, ``, ``, ``, `󰝚`, ``, etc.).
* **`ttf-roboto`**: Secondary font fallback.

---

## 🌐 AUR Packages (Optional)

If you use Google Chrome for the launcher button (`custom/chrome` module):

```bash
# Using yay
yay -S google-chrome

# Or using paru
paru -S google-chrome
```

---

## ⚙️ Post-Installation Systemd Services

Enable and start the necessary background services:

```bash
# Enable & start NetworkManager
sudo systemctl enable --now NetworkManager

# Enable & start Bluetooth daemon
sudo systemctl enable --now bluetooth

# Enable & start Power Profiles Daemon
sudo systemctl enable --now power-profiles-daemon
```

---

## 🔍 Verification & Troubleshooting

- **Icons look like missing boxes/squares?**
  Reinstall `ttf-jetbrains-mono-nerd` and refresh the font cache:
  ```bash
  sudo pacman -S ttf-jetbrains-mono-nerd
  fc-cache -fv
  ```

- **Network menu doesn't open?**
  Ensure `rofi-wayland` and `networkmanager` are installed and NetworkManager is running:
  ```bash
  systemctl status NetworkManager
  ```

- **Bluetooth menu doesn't open or scan?**
  Ensure `bluez` and `bluez-utils` are installed, and the Bluetooth service is running:
  ```bash
  systemctl status bluetooth
  ```

- **Waybar reload command**:
  ```bash
  pkill -USR2 waybar
  ```
