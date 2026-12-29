#!/usr/bin/env bash

# Toggle: if rofi is already open, clicking closes it
if pgrep -x "rofi" >/dev/null; then
    pkill -x "rofi"
    exit 0
fi

# Get list of sinks with descriptions and names
# Format: "Description|Name"
sinks=$(pactl list sinks | awk '/Name:/ {name=$2} /Description:/ {gsub(/^[ \t]+Description:[ \t]+/, ""); desc=$0; print desc "|" name}')

# If no sinks found, exit
if [ -z "$sinks" ]; then
    exit 1
fi

# Show rofi menu with descriptions
selected=$(echo "$sinks" | cut -d'|' -f1 | rofi -dmenu -p "Select Audio Output:" -i)

# If user cancelled, exit
if [ -z "$selected" ]; then
    exit 0
fi

# Find the name corresponding to the selected description
sink_name=$(echo "$sinks" | grep -F "$selected|" | cut -d'|' -f2)

# Set default sink
if [ -n "$sink_name" ]; then
    pactl set-default-sink "$sink_name"
    notify-send "Audio Output" "Switched to:\n$selected" --icon=audio-volume-high -t 2000
fi
