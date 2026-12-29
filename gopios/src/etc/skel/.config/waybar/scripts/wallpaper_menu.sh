#!/usr/bin/env bash

# Directory containing wallpapers
WALLPAPER_DIR="${WALLPAPER_DIR:-$HOME/Pictures/wallpaper}"
if [ ! -d "$WALLPAPER_DIR" ] || [ -z "$(ls -A "$WALLPAPER_DIR" 2>/dev/null)" ]; then
    if [ -d "/usr/share/wallpapers/walls" ]; then
        WALLPAPER_DIR="/usr/share/wallpapers/walls"
    fi
fi

# Find all image files
mapfile -t wallpapers < <(find "$WALLPAPER_DIR" -maxdepth 1 -type f \( -name "*.jpg" -o -name "*.png" -o -name "*.jpeg" -o -name "*.gif" \) 2>/dev/null | sort)

if [ ${#wallpapers[@]} -eq 0 ]; then
    notify-send "Wallpaper Switcher" "No wallpapers found in $WALLPAPER_DIR"
    exit 1
fi

# Format list for Rofi (show basenames)
options=()
for path in "${wallpapers[@]}"; do
    options+=("$(basename "$path")")
done

# Select wallpaper using Rofi
selected_name=$(printf "%s\n" "${options[@]}" | rofi -dmenu -p "Select Wallpaper" -i)

if [ -z "$selected_name" ]; then
    exit 0
fi

# Find the full path of the selected wallpaper
selected_path=""
for path in "${wallpapers[@]}"; do
    if [ "$(basename "$path")" = "$selected_name" ]; then
        selected_path="$path"
        break
    fi
done

if [ -z "$selected_path" ]; then
    exit 1
fi

# Ensure swww-daemon is running
if ! pgrep -x swww-daemon >/dev/null 2>&1; then
    swww-daemon >/dev/null 2>&1 &
    sleep 0.5
fi

# Dynamically detect connected monitors from Hyprland
mapfile -t monitors < <(hyprctl monitors -j 2>/dev/null | jq -r '.[].name' 2>/dev/null)

if [ ${#monitors[@]} -le 1 ]; then
    swww img "$selected_path"
    notify-send "Wallpaper Switcher" "Set wallpaper to $selected_name"
    exit 0
fi

# Let user choose All Displays or a specific connected monitor
output=$(printf "All Displays\n%s\n" "$(printf "%s\n" "${monitors[@]}")" | rofi -dmenu -p "Select Display" -i)

if [ -z "$output" ]; then
    exit 0
elif [ "$output" = "All Displays" ]; then
    swww img "$selected_path"
    notify-send "Wallpaper Switcher" "Set wallpaper to $selected_name on all displays"
else
    swww img -o "$output" "$selected_path"
    notify-send "Wallpaper Switcher" "Set wallpaper to $selected_name on $output"
fi
