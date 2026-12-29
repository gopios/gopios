#!/usr/bin/env python3
import json
import subprocess
import sys
import os

def run_cmd(cmd):
    try:
        return subprocess.check_output(cmd, text=True, stderr=subprocess.DEVNULL)
    except Exception:
        return ""

def main():
    # 1. Query pactl
    sinks_raw = run_cmd(["pactl", "-f", "json", "list", "sinks"])
    cards_raw = run_cmd(["pactl", "-f", "json", "list", "cards"])
    def_sink = run_cmd(["pactl", "get-default-sink"]).strip()

    try:
        sinks = json.loads(sinks_raw) if sinks_raw else []
    except Exception:
        sinks = []

    try:
        cards = json.loads(cards_raw) if cards_raw else []
    except Exception:
        cards = []

    # Map card ports and availability
    card_ports = {}
    sof_card = None
    for c in cards:
        c_name = c.get("name", "")
        if "sof-essx8336" in c_name or "platform-sof" in c_name:
            sof_card = c_name
        for p_name, p_info in c.get("ports", {}).items():
            card_ports[p_name] = {
                "desc": p_info.get("description", ""),
                "avail": p_info.get("availability", ""),
                "prod": p_info.get("properties", {}).get("device.product.name"),
                "card": c_name
            }

    # Prepare menu items: label -> action_dict
    menu_items = {}

    # Check for SOF ES8336 special architecture
    if sof_card:
        base_sink = sof_card.replace("alsa_card.", "alsa_output.")

        # HDMI 1 (connected monitor)
        p1 = card_ports.get("[Out] HDMI1", {})
        h_name = p1.get("prod") or "External Display"
        is_h_avail = p1.get("avail") == "available"
        h_label = f"󰍹 HDMI Audio ({h_name})"
        if not is_h_avail:
            h_label += " [Disconnected]"
        
        h_sink = f"{base_sink}.HiFi__HDMI1__sink"
        is_h_active = (def_sink == h_sink)
        h_disp = f"⭐ {h_label}" if is_h_active else f"  {h_label}"
        menu_items[h_disp] = {
            "type": "sof_hdmi",
            "card": sof_card,
            "sink": h_sink,
            "name": f"HDMI Audio ({h_name})"
        }

        # Built-in Speakers
        spk_sink = f"{base_sink}.HiFi__Speaker__sink"
        is_spk_active = (def_sink == spk_sink)
        spk_label = "󰓃 Built-in Speakers (Laptop)"
        spk_disp = f"⭐ {spk_label}" if is_spk_active else f"  {spk_label}"
        menu_items[spk_disp] = {
            "type": "sof_speaker",
            "card": sof_card,
            "profile": "HiFi (HDMI1, HDMI2, HDMI3, Mic, Speaker)",
            "sink": spk_sink,
            "name": "Built-in Speakers"
        }

        # Headphones
        hp_sink = f"{base_sink}.HiFi__Headphones__sink"
        is_hp_active = (def_sink == hp_sink)
        hp_p = card_ports.get("[Out] Headphones", {})
        hp_avail = hp_p.get("avail") == "available"
        hp_label = "󰋋 Headphones (3.5mm)"
        if hp_avail:
            hp_label += " [Plugged In]"
        hp_disp = f"⭐ {hp_label}" if is_hp_active else f"  {hp_label}"
        menu_items[hp_disp] = {
            "type": "sof_headphones",
            "card": sof_card,
            "profile": "HiFi (HDMI1, HDMI2, HDMI3, Headphones, Mic)",
            "sink": hp_sink,
            "name": "Headphones (3.5mm)"
        }

    # Add other sinks (e.g. Bluetooth, USB DACs)
    for s in sinks:
        s_name = s.get("name", "")
        if "sof-essx8336" in s_name:
            continue  # Handled above
        
        props = s.get("properties", {})
        nick = props.get("node.nick") or props.get("device.description") or s.get("description") or s_name
        is_active = (def_sink == s_name)
        
        if "bluez" in s_name:
            icon = "󰂯"
            label = f"{icon} Bluetooth ({nick})"
        elif "usb" in s_name.lower():
            icon = "󰓃"
            label = f"{icon} USB Audio ({nick})"
        else:
            icon = "󰕾"
            label = f"{icon} {nick}"
            
        disp = f"⭐ {label}" if is_active else f"  {label}"
        menu_items[disp] = {
            "type": "generic",
            "sink": s_name,
            "name": nick
        }

    if not menu_items:
        sys.exit(0)

    # Display in Rofi
    options_text = "\n".join(menu_items.keys())
    try:
        rofi_proc = subprocess.Popen(
            ["rofi", "-dmenu", "-p", "Select Audio Output:", "-i"],
            stdin=subprocess.PIPE,
            stdout=subprocess.PIPE,
            text=True
        )
        selected, _ = rofi_proc.communicate(input=options_text)
        selected = selected.strip() if selected else ""
    except Exception:
        sys.exit(1)

    if not selected or selected not in menu_items:
        sys.exit(0)

    action = menu_items[selected]
    a_type = action.get("type")

    if a_type == "sof_speaker":
        subprocess.run(["pactl", "set-card-profile", action["card"], action["profile"]], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        subprocess.run(["pactl", "set-default-sink", action["sink"]], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    elif a_type == "sof_headphones":
        subprocess.run(["pactl", "set-card-profile", action["card"], action["profile"]], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        subprocess.run(["pactl", "set-default-sink", action["sink"]], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    elif a_type == "sof_hdmi":
        subprocess.run(["pactl", "set-default-sink", action["sink"]], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    elif a_type == "generic":
        subprocess.run(["pactl", "set-default-sink", action["sink"]], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)

    # Notify
    name = action.get("name", "Audio Device")
    subprocess.run(["notify-send", "-i", "audio-volume-high", "Audio Output Changed", f"Switched to {name}"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)

if __name__ == "__main__":
    main()
