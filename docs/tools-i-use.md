os
  wayland hyprland
  waybar
  sudo pacman -S hypridle hyprlock
  sudo pacman -S archlinux-xdg-menu
  XDG_MENU_PREFIX=arch- kbuildsycoca6	# Enabled: autostart in hyprland.conf, archlinux-xdg-menu included, and menu symlinks configured.
  sudo pacman -S ark archlinux-xdg-menu
	sudo systemctl enable --now NetworkManager
  sudo pacman -S bluefish unzip zstd
  browsers
  docker / podman
  Distrobox / BoxBuddy
    curl -s https://raw.githubusercontent.com/89luca89/distrobox/main/install | sudo sh
  flatpack & flathub integration
  appimage & integration
  vlc
    pacman -Ss vlc-plugin
    pacman -S vlc vlc-plugins-all
  screenshot app
    sudo pacman -S grim slurp wl-clipboard jq git base-devel
    
  sudo pacman -Syu obs-studio
  sudo pacman -S v4l-utils  
  v4l2-ctl --list-formats-ext -d /dev/video0
  v4l2-ctl -d /dev/video0 --set-ctrl=focus_auto=0
  v4l2-ctl -d /dev/video0 --set-ctrl=focus_absolute=100

