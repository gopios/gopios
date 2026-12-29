#!/usr/bin/env bash

# Unified Bluetooth Menu Script for Waybar using Rofi & bluetoothctl
# (All feedback, PIN code prompts, and scanning status displayed directly on Rofi)

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
message_banner=""

while true; do
    # -------------------------------------------------------------
    # 1. Check Power Status
    # -------------------------------------------------------------
    power_status=$(bluetoothctl show | grep "Powered:" | awk '{print $2}')

    if [ "$power_status" != "yes" ]; then
        toggle="󰂯 Turn Bluetooth ON"
        menu_content=""
        if [ -n "$message_banner" ]; then
            menu_content+="$message_banner\n"
        fi
        menu_content+="$toggle"
        
        selection=$(echo -e -n "$menu_content" | grep -v '^$' | rofi -dmenu -p "Bluetooth Menu:" -i)
        [ -z "$selection" ] && exit 0
        
        if [ "$selection" = "$toggle" ]; then
            bluetoothctl power on
            message_banner="󰂯 Bluetooth turned ON"
            sleep 0.5
            continue
        fi
        exit 0
    fi

    # -------------------------------------------------------------
    # 2. Gather Connected & Known Devices
    # -------------------------------------------------------------
    connected_macs=$(bluetoothctl devices Connected | awk '{print $2}')
    known_devices=$(bluetoothctl devices)

    device_items=""
    if [ -n "$known_devices" ]; then
        while read -r line; do
            [ -z "$line" ] && continue
            mac=$(echo "$line" | awk '{print $2}')
            name=$(echo "$line" | cut -d' ' -f3-)
            [ -z "$name" ] && name="$mac"

            if echo "$connected_macs" | grep -q "$mac"; then
                device_items+="⭐ 󰂱 $name ($mac)\n"
            else
                device_items+="󰂯 $name ($mac)\n"
            fi
        done <<< "$known_devices"
    else
        device_items="󰂰 (No devices found - click Scan below)\n"
    fi

    # -------------------------------------------------------------
    # 3. Menu Options
    # -------------------------------------------------------------
    scan_option="󰂰 Scan for Nearby Devices (4s)..."
    toggle="󰂲 Turn Bluetooth OFF"
    terminal_option="󰆍 Open Interactive Console (bluetoothctl)..."

    menu_content=""
    if [ -n "$message_banner" ]; then
        menu_content+="$message_banner\n"
    fi
    menu_content+="$scan_option\n$toggle\n$terminal_option\n$device_items"

    # Reset message banner after single view
    message_banner=""

    # -------------------------------------------------------------
    # 4. Display Rofi Menu
    # -------------------------------------------------------------
    selection=$(echo -e -n "$menu_content" | grep -v '^$' | rofi -dmenu -p "Bluetooth Menu:" -i)

    # Exit if user pressed ESC or clicked outside
    [ -z "$selection" ] && exit 0

    # Ignore banner clicks
    if echo "$selection" | grep -q -E "^(󰂰 Scan completed|󰂯 Bluetooth turned|⚠️ Connection failed|󰂲 Disconnected|󰂲 Removed)"; then
        continue
    fi

    # Toggle Bluetooth OFF
    if [ "$selection" = "$toggle" ]; then
        bluetoothctl scan off >/dev/null 2>&1
        bluetoothctl power off
        exit 0
    fi

    # Open Interactive Console in Kitty / Ghostty / Konsole
    if [ "$selection" = "$terminal_option" ]; then
        if command -v kitty >/dev/null 2>&1; then
            kitty -e bluetoothctl &
        elif command -v ghostty >/dev/null 2>&1; then
            ghostty -e bluetoothctl &
        elif command -v konsole >/dev/null 2>&1; then
            konsole -e bluetoothctl &
        fi
        exit 0
    fi

    # Rescan nearby devices (4s)
    if [ "$selection" = "$scan_option" ]; then
        # Launch 4s scan in background
        bluetoothctl --timeout 4 scan on >/dev/null 2>&1 &
        
        # Display scanning indicator directly inside Rofi window
        rofi -dmenu -p "Bluetooth Scanning:" -i <<< "󰂰 Scanning nearby devices... (Please wait 4s)" >/dev/null 2>&1 &
        rofi_pid=$!
        
        # Wait for 4s scan to finish
        sleep 4
        
        # Close scanning window if still open
        kill $rofi_pid >/dev/null 2>&1
        
        message_banner="󰂰 Scan completed - Device list updated"
        continue
    fi

    # Ignore placeholder line
    if echo "$selection" | grep -q "(No devices found"; then
        continue
    fi

    # Device Selected (Connect / Disconnect / Unpair)
    mac=$(echo "$selection" | sed -n 's/.*(\(.*\)).*/\1/p')
    name=$(echo "$selection" | sed -E 's/^(⭐ )?󰂯?󰂱?[ ]*//' | sed -E 's/ \([^)]*\)$//' | xargs)

    if [ -n "$mac" ]; then
        if echo "$selection" | grep -q "⭐ 󰂱"; then
            action=$(echo -e "Disconnect\nForget / Unpair\nBack" | rofi -dmenu -p "Action for $name:" -i)
            if [ "$action" = "Disconnect" ]; then
                bluetoothctl disconnect "$mac"
                message_banner="󰂲 Disconnected from $name"
                continue
            elif [ "$action" = "Forget / Unpair" ]; then
                bluetoothctl remove "$mac"
                message_banner="󰂲 Removed device $name"
                continue
            elif [ "$action" = "Back" ]; then
                continue
            fi
        else
            # Stop background scanning first to prevent org.bluez.Error.InProgress
            bluetoothctl scan off >/dev/null 2>&1

            # Run Python DBus pairing agent for full PIN / Passkey pairing code support
            python3 "$SCRIPT_DIR/pair_device.py" "$mac"

            if bluetoothctl info "$mac" | grep -q "Connected: yes"; then
                message_banner="⭐ Connected to $name!"
                exit 0
            else
                message_banner="⚠️ Connection failed to $name - Ensure device is in Pairing Mode!"
                continue
            fi
        fi
    fi
done
