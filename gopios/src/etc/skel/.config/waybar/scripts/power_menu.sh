#!/usr/bin/env bash

# Toggle behavior: if rofi is already open, clicking again closes it
if pgrep -x "rofi" >/dev/null; then
    pkill -x "rofi"
    exit 0
fi

# Power options with Nerd Font icons
lock="󰌾  Lock"
suspend="󰒲  Suspend"
logout="󰍃  Logout"
restart="󰜉  Restart"
shutdown="󰐥  Shut Down"
cancel="󰅖  Cancel"

# Prefer dedicated drop-down theme if available
theme_file="$HOME/.config/rofi/power.rasi"
theme_arg=()
if [ -f "$theme_file" ]; then
    theme_arg=(-theme "$theme_file")
fi

selected=$(printf "%s\n%s\n%s\n%s\n%s\n%s" "$lock" "$suspend" "$logout" "$restart" "$shutdown" "$cancel" | rofi -dmenu -i -p "Power" "${theme_arg[@]}")

case "$selected" in
    *"Lock"*)
        if command -v hyprlock >/dev/null 2>&1; then
            hyprlock
        elif command -v swaylock >/dev/null 2>&1; then
            swaylock
        else
            loginctl lock-session
        fi
        ;;
    *"Suspend"*)
        systemctl suspend
        ;;
    *"Logout"*)
        hyprctl dispatch exit 2>/dev/null || loginctl terminate-user "$USER"
        ;;
    *"Restart"*)
        systemctl reboot
        ;;
    *"Shut Down"*)
        systemctl poweroff
        ;;
    *"Cancel"*)
        exit 0
        ;;
    *)
        exit 0
        ;;
esac
