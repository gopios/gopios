#!/usr/bin/env bash

# Toggle: if rofi is already open, clicking closes it
if pgrep -x "rofi" >/dev/null; then
    pkill -x "rofi"
    exit 0
fi

# Prevent overlapping menu/connection instances from queueing duplicate nmcli calls
lock_file="${XDG_RUNTIME_DIR:-/tmp}/wifi_menu.lock"
exec 9>"$lock_file"
if ! flock -n 9; then
    exit 0
fi

# Unified Network Menu Script for Waybar (Wired Ethernet & Wi-Fi)

CONNECT_TIMEOUT=30
SCAN_TIMEOUT=10
scan_option="󰑐 Rescan Wi-Fi Networks"

MENU_THEME='
mainbox { spacing: 10px; children: [ inputbar, message, listview ]; }
inputbar { border: 1px solid; border-color: @accent; }
message { padding: 2px 6px; background-color: transparent; }
textbox { text-color: @fg-dim; font: "JetBrainsMono Nerd Font 9"; background-color: transparent; }
entry { placeholder: "Search Wi-Fi networks..."; cursor: text; }
'

PASSWORD_THEME='
window { width: 480px; height: 145px; }
mainbox { spacing: 10px; children: [ message, inputbar ]; }
message { padding: 2px 4px; background-color: transparent; }
textbox { text-color: @fg; background-color: transparent; }
inputbar { border: 1px solid; border-color: @accent; }
entry { placeholder: "Enter Wi-Fi password..."; cursor: text; }
'

SCAN_THEME='
window { width: 400px; height: 110px; }
mainbox { children: [ message ]; }
message { padding: 14px 10px; background-color: transparent; }
textbox { horizontal-align: 0.5; vertical-align: 0.5; text-color: @fg; background-color: transparent; }
'

CONFIRM_THEME='
window { width: 420px; height: 220px; }
mainbox { spacing: 10px; children: [ message, inputbar, listview ]; }
message { padding: 2px 4px; background-color: transparent; }
textbox { text-color: @fg; background-color: transparent; }
inputbar { border: 1px solid; border-color: @accent; }
listview { lines: 2; }
entry { placeholder: "Type Yes or No..."; cursor: text; }
'

escape_pango() {
    printf '%s' "$1" | sed -e 's/&/\&amp;/g' -e 's/</\&lt;/g' -e 's/>/\&gt;/g'
}

confirm_dialog() {
    local prompt_text="$1"
    local message_markup="$2"
    printf 'Yes\nNo\n' | rofi -dmenu -i -no-custom \
        -p "$prompt_text" \
        -mesg "$message_markup" \
        -theme-str "$CONFIRM_THEME"
}

fresh_raw_wifi=""
has_fresh_scan=0
last_scan_note=""

run_rescan() {
    local wifi_dev="$1"
    local scan_tmp rofi_pid scan_pid cancelled=0
    scan_tmp=$(mktemp "${XDG_RUNTIME_DIR:-/tmp}/wifi_scan.XXXXXX")

    rofi -markup -e $'󰑐  Scanning for Wi-Fi networks...\n<span size=\'small\' foreground=\'#a6adc8\'>Please wait (Esc to cancel)</span>' \
        -theme-str "$SCAN_THEME" >/dev/null 2>&1 9>&- &
    rofi_pid=$!

    # --rescan yes blocks until NetworkManager completes the hardware scan and returns fresh APs
    timeout "$SCAN_TIMEOUT" nmcli -t -f ACTIVE,BARS,SIGNAL,SECURITY,SSID device wifi list ifname "$wifi_dev" --rescan yes >"$scan_tmp" 2>/dev/null 9>&- &
    scan_pid=$!

    # Wait until scan completes or user cancels the popup (Esc / Waybar click)
    while kill -0 "$scan_pid" 2>/dev/null; do
        if ! kill -0 "$rofi_pid" 2>/dev/null; then
            cancelled=1
            kill "$scan_pid" >/dev/null 2>&1
            break
        fi
        sleep 0.1
    done

    wait "$scan_pid" 2>/dev/null
    if kill -0 "$rofi_pid" 2>/dev/null; then
        kill "$rofi_pid" >/dev/null 2>&1
        wait "$rofi_pid" 2>/dev/null
    fi

    if [ "$cancelled" -eq 1 ]; then
        rm -f "$scan_tmp"
        return 1
    fi

    fresh_raw_wifi=$(cat "$scan_tmp")
    rm -f "$scan_tmp"
    has_fresh_scan=1
    last_scan_note="Rescanned $(date +%H:%M:%S)"
    return 0
}

notify() {
    # Only call notify-send if a notification daemon actively owns the D-Bus name.
    # Prevents 25-60s hangs when D-Bus falls back to plasma_waitforname on Hyprland.
    if [ "$(busctl --user call org.freedesktop.DBus /org/freedesktop/DBus org.freedesktop.DBus NameHasOwner s org.freedesktop.Notifications 2>/dev/null)" = "b true" ]; then
        timeout 2 notify-send "$@" >/dev/null 2>&1 9>&- &
    fi
}

refresh_waybar_net() {
    pkill -USR1 -f network_status.py >/dev/null 2>&1 || true
}

is_connected_to_ssid() {
    local target_ssid="$1"
    local active
    active=$(nmcli -t -f ACTIVE,SSID device wifi list --rescan no 2>/dev/null | awk -F: '$1 == "yes" {
        s = $2
        for (i = 3; i <= NF; i++) s = s ":" $i
        gsub(/\\:/, ":", s)
        print s
        exit
    }')
    [ "$active" = "$target_ssid" ]
}

find_saved_wifi_profile() {
    local target_ssid="$1"
    local uuid type p_ssid
    while IFS=: read -r uuid type; do
        [ "$type" = "802-11-wireless" ] || continue
        p_ssid=$(nmcli -g 802-11-wireless.ssid connection show uuid "$uuid" 2>/dev/null)
        if [ "$p_ssid" = "$target_ssid" ]; then
            printf '%s\n' "$uuid"
            return 0
        fi
    done < <(nmcli -t -f UUID,TYPE connection show 2>/dev/null)
    return 1
}

delete_saved_wifi_profiles() {
    local target_ssid="$1"
    local uuid type p_ssid
    while IFS=: read -r uuid type; do
        [ "$type" = "802-11-wireless" ] || continue
        p_ssid=$(nmcli -g 802-11-wireless.ssid connection show uuid "$uuid" 2>/dev/null)
        if [ "$p_ssid" = "$target_ssid" ]; then
            nmcli connection delete uuid "$uuid" >/dev/null 2>&1
        fi
    done < <(nmcli -t -f UUID,TYPE connection show 2>/dev/null)
}

prompt_and_connect_wifi() {
    local ssid="$1"
    local wifi_dev="$2"
    local password escaped_ssid

    escaped_ssid=$(escape_pango "$ssid")
    password=$(rofi -dmenu -password -lines 0 \
        -p "󰌋 Password" \
        -mesg "Network: <span foreground='#89b4fa'><b>$escaped_ssid</b></span>  <span size='small' foreground='#a6adc8'>(Enter: Connect • Esc: Cancel)</span>" \
        -theme-str "$PASSWORD_THEME" </dev/null)
    [ -n "$password" ] || return 0

    notify "Wi-Fi" "Connecting to $ssid..." --icon=network-wireless-symbolic -t 3000
    # Remove any existing profiles for this SSID right before connecting so nmcli
    # creates a clean profile instead of failing with missing key-mgmt on update.
    delete_saved_wifi_profiles "$ssid"

    if nmcli -w "$CONNECT_TIMEOUT" device wifi connect "$ssid" password "$password" ifname "$wifi_dev" >/dev/null 2>&1 || is_connected_to_ssid "$ssid"; then
        refresh_waybar_net
        notify "Wi-Fi" "Connected to: $ssid" --icon=network-wireless-symbolic
    else
        refresh_waybar_net
        notify "Wi-Fi" "Failed to connect to: $ssid" --icon=network-wireless-offline-symbolic
    fi
}

while true; do
    # -------------------------------------------------------------
    # 1. Gather Device Information (single nmcli query)
    # -------------------------------------------------------------
    all_devices=$(nmcli -t -f DEVICE,TYPE,STATE,CONNECTION device 2>/dev/null)

    wired_items=""
    wifi_device=""

    while IFS=: read -r dev type state conn; do
        if [ "$type" = "ethernet" ]; then
            # Ignore virtual ethernet interfaces (e.g. veth*, docker*, virbr*, etc.)
            if [ -d "/sys/devices/virtual/net/$dev" ] || [ -e "/sys/class/net/$dev/virtual" ]; then
                continue
            fi

            if [ "$state" = "connected" ]; then
                wired_items+="⭐ 󰈀 Wired: ${conn:-Connected} ($dev)\n"
            elif [ "$state" = "connecting" ]; then
                wired_items+="󰈀 Wired: Connecting ($dev)...\n"
            else
                conn_profiles=$(nmcli -t -f NAME,TYPE,DEVICE connection show 2>/dev/null | grep ":802-3-ethernet:$dev" | cut -d':' -f1)
                if [ -n "$conn_profiles" ]; then
                    while IFS= read -r profile; do
                        [ -n "$profile" ] && wired_items+="󰈁 Connect Wired: $profile ($dev)\n"
                    done <<< "$conn_profiles"
                else
                    wired_items+="󰈁 Connect Wired ($dev)\n"
                fi
            fi
        elif [ "$type" = "wifi" ] && [ -z "$wifi_device" ]; then
            wifi_device="$dev"
        fi
    done <<< "$all_devices"

    # -------------------------------------------------------------
    # 2. Gather Wi-Fi Information (use NM cache; avoid background rescan lock)
    # -------------------------------------------------------------
    wifi_status=$(nmcli radio wifi 2>/dev/null)

    if [ "$wifi_status" = "enabled" ]; then
        toggle="󰖪 Turn Wi-Fi OFF"
    else
        toggle="󰖩 Turn Wi-Fi ON"
    fi

    wifi_list=""
    active_ssid=""

    if [ "$wifi_status" = "enabled" ] && [ -n "$wifi_device" ]; then
        if [ "$has_fresh_scan" -eq 1 ]; then
            raw_wifi="$fresh_raw_wifi"
            fresh_raw_wifi=""
            has_fresh_scan=0
        else
            raw_wifi=$(nmcli -t -f ACTIVE,BARS,SIGNAL,SECURITY,SSID device wifi list ifname "$wifi_device" --rescan no 2>/dev/null)

            # Only trigger a synchronous scan automatically if NetworkManager's cache is empty
            if [ -z "$raw_wifi" ]; then
                if run_rescan "$wifi_device"; then
                    raw_wifi="$fresh_raw_wifi"
                    fresh_raw_wifi=""
                    has_fresh_scan=0
                else
                    exit 0
                fi
            fi
        fi

        active_ssid=$(printf '%s\n' "$raw_wifi" | awk -F: '$1 == "yes" {
            s = $5
            for (i = 6; i <= NF; i++) s = s ":" $i
            gsub(/\\:/, ":", s)
            print s
            exit
        }')

        wifi_list=$(printf '%s\n' "$raw_wifi" | awk -F: '{
            active = $1
            bars = $2
            sig = $3 + 0
            sec = $4
            ssid = $5
            for (i = 6; i <= NF; i++) ssid = ssid ":" $i
            gsub(/\\:/, ":", ssid)
            gsub(/[ \t]+/, "", bars)
            if (bars == "") bars = "____"
            if (ssid == "" || ssid == "--") next
            if (sec == "" || sec == "--") sec = "Open"
            if (!(ssid in best_sig) || active == "yes" || (best_active[ssid] != "yes" && sig > best_sig[ssid])) {
                best_sig[ssid] = sig
                best_bars[ssid] = bars
                best_sec[ssid] = sec
                best_active[ssid] = active
            }
        }
        END {
            for (s in best_sig) {
                rank = (best_active[s] == "yes") ? 1000 : best_sig[s]
                prefix = (best_active[s] == "yes") ? "⭐  " : " "
                printf "%04d\t%s%s  %s  [%s]\n", rank, prefix, best_bars[s], s, best_sec[s]
            }
        }' | sort -rn | cut -f2-)
    fi

    # -------------------------------------------------------------
    # 3. Build Full Rofi Menu Options
    # -------------------------------------------------------------
    menu_content=""

    if [ -n "$wired_items" ]; then
        menu_content+="$wired_items"
    fi

    menu_content+="$toggle\n"

    if [ "$wifi_status" = "enabled" ] && [ -n "$wifi_device" ]; then
        menu_content+="$scan_option\n"
    fi

    if [ -n "$wifi_list" ]; then
        menu_content+="$wifi_list\n"
    fi

    # Build subtle status/keybind message
    if [ -n "$active_ssid" ]; then
        menu_mesg="Connected: <span foreground='#a6e3a1'><b>$(escape_pango "$active_ssid")</b></span>"
    elif [ "$wifi_status" = "enabled" ]; then
        menu_mesg="Not connected"
    else
        menu_mesg="Wi-Fi is OFF"
    fi
    if [ -n "$last_scan_note" ]; then
        menu_mesg+="  •  $last_scan_note"
    fi
    if [ "$wifi_status" = "enabled" ] && [ -n "$wifi_device" ]; then
        menu_mesg+="  •  Alt+R: Rescan"
    fi

    # Show Rofi Menu (-no-custom ensures filter text cannot be submitted as a bogus SSID)
    selection=$(printf '%b' "$menu_content" | grep -v '^$' | rofi -dmenu -i -no-custom \
        -p "󰖩 Network" \
        -mesg "$menu_mesg" \
        -kb-custom-1 "Alt+r" \
        -theme-str "$MENU_THEME")
    rofi_exit=$?

    # Alt+R shortcut -> rescan immediately
    if [ "$rofi_exit" -eq 10 ] && [ "$wifi_status" = "enabled" ] && [ -n "$wifi_device" ]; then
        if run_rescan "$wifi_device"; then
            continue
        fi
        exit 0
    fi

    # Exit if user cancelled (Esc) or empty selection
    if [ "$rofi_exit" -ne 0 ] || [ -z "$selection" ]; then
        exit 0
    fi

    # -------------------------------------------------------------
    # 4. Handle Menu Selections
    # -------------------------------------------------------------

    # A. Toggle Wi-Fi ON / OFF
    if [ "$selection" = "$toggle" ]; then
        if [ "$wifi_status" = "enabled" ]; then
            nmcli radio wifi off
            refresh_waybar_net
            notify "Wi-Fi" "Wi-Fi turned OFF" --icon=network-wireless-offline-symbolic
        else
            nmcli radio wifi on
            refresh_waybar_net
            notify "Wi-Fi" "Wi-Fi turned ON" --icon=network-wireless-symbolic
        fi
        exit 0
    fi

    # B. Rescan Wi-Fi Networks (real synchronous scan with cancellable status popup)
    if [ "$selection" = "$scan_option" ]; then
        if run_rescan "$wifi_device"; then
            continue
        fi
        exit 0
    fi

    # C. Wired Ethernet Selection
    if printf '%s\n' "$selection" | grep -q "Wired"; then
        eth_dev=$(printf '%s\n' "$selection" | sed -n 's/.*(\(.*\)).*/\1/p')

        if printf '%s\n' "$selection" | grep -q "⭐ 󰈀 Wired:"; then
            conn_name=$(printf '%s\n' "$selection" | sed -E 's/^⭐ 󰈀 Wired: ([^(]+) .*/\1/' | xargs)
            confirm=$(confirm_dialog "󰈀 Disconnect" "Disconnect wired connection <span foreground='#89b4fa'><b>$(escape_pango "$conn_name")</b></span>?")
            if [ "$confirm" = "Yes" ]; then
                nmcli device disconnect "$eth_dev"
                notify "Wired Network" "Disconnected from $conn_name ($eth_dev)" --icon=network-wired-disconnected-symbolic
            fi
        else
            notify "Wired Network" "Connecting to Wired Network ($eth_dev)..." --icon=network-wired-symbolic -t 3000
            profile_name=$(printf '%s\n' "$selection" | sed -E 's/^󰈁 Connect Wired: ([^(]+) .*/\1/' | xargs)

            if [ -n "$profile_name" ] && [ "$profile_name" != "$selection" ] && nmcli -w "$CONNECT_TIMEOUT" connection up "$profile_name" >/dev/null 2>&1; then
                notify "Wired Network" "Connected to $profile_name" --icon=network-wired-symbolic
            elif [ -n "$eth_dev" ] && nmcli -w "$CONNECT_TIMEOUT" device connect "$eth_dev" >/dev/null 2>&1; then
                notify "Wired Network" "Connected to Wired Network ($eth_dev)" --icon=network-wired-symbolic
            else
                notify "Wired Network" "Failed to connect Wired Network ($eth_dev)" --icon=network-wired-disconnected-symbolic
            fi
        fi
        exit 0
    fi

    # D. Wi-Fi Network Selection
    ssid=$(printf '%s\n' "$selection" | sed -E 's/^(⭐ )? [^ ]+  //; s/  \[[^]]*\]$//')
    is_open=0
    if printf '%s\n' "$selection" | grep -Eq '\[(Open|--)\]$'; then
        is_open=1
    fi

    if [ -n "$ssid" ]; then
        if [ "$ssid" = "$active_ssid" ]; then
            confirm=$(confirm_dialog "󰖪 Disconnect" "Disconnect from <span foreground='#89b4fa'><b>$(escape_pango "$ssid")</b></span>?")
            if [ "$confirm" = "Yes" ]; then
                nmcli device disconnect "$wifi_device"
                refresh_waybar_net
                notify "Wi-Fi" "Disconnected from $ssid" --icon=network-wireless-offline-symbolic
            fi
            exit 0
        fi

        saved_uuid=$(find_saved_wifi_profile "$ssid")

        if [ -n "$saved_uuid" ]; then
            # Fast path: directly activate existing saved profile
            notify "Wi-Fi" "Switching to: $ssid..." --icon=network-wireless-symbolic -t 3000
            if nmcli -w "$CONNECT_TIMEOUT" connection up uuid "$saved_uuid" >/dev/null 2>&1 || is_connected_to_ssid "$ssid"; then
                refresh_waybar_net
                notify "Wi-Fi" "Connected to: $ssid" --icon=network-wireless-symbolic
            elif [ "$is_open" -eq 1 ]; then
                refresh_waybar_net
                notify "Wi-Fi" "Failed to connect to open network: $ssid" --icon=network-wireless-offline-symbolic
            else
                # Saved profile failed (e.g., changed/missing password) -> ask for password
                prompt_and_connect_wifi "$ssid" "$wifi_device"
            fi
        elif [ "$is_open" -eq 1 ]; then
            notify "Wi-Fi" "Connecting to: $ssid..." --icon=network-wireless-symbolic -t 3000
            if nmcli -w "$CONNECT_TIMEOUT" device wifi connect "$ssid" ifname "$wifi_device" >/dev/null 2>&1 || is_connected_to_ssid "$ssid"; then
                refresh_waybar_net
                notify "Wi-Fi" "Connected to: $ssid" --icon=network-wireless-symbolic
            else
                refresh_waybar_net
                notify "Wi-Fi" "Failed to connect to open network: $ssid" --icon=network-wireless-offline-symbolic
            fi
        else
            # Unsaved secured network: ask for password immediately without dropping current Wi-Fi
            prompt_and_connect_wifi "$ssid" "$wifi_device"
        fi
        exit 0
    fi
done
