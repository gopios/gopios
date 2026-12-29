#!/usr/bin/env python3
import subprocess
import json
import re
import sys

def get_dbus_players():
    try:
        out = subprocess.check_output(["busctl", "--user", "list"], text=True)
        players = []
        for line in out.splitlines():
            parts = line.split()
            if parts and parts[0].startswith("org.mpris.MediaPlayer2."):
                players.append(parts[0])
        return players
    except Exception:
        return []

def get_property(player, prop):
    try:
        out = subprocess.check_output([
            "busctl", "--user", "get-property", player,
            "/org/mpris/MediaPlayer2", "org.mpris.MediaPlayer2.Player", prop
        ], text=True).strip()
        return out
    except Exception:
        return None

def parse_metadata(metadata_str):
    metadata = {}
    if not metadata_str:
        return metadata
    
    # Extract title
    title_match = re.search(r'"xesam:title"\s+s\s+"(.*?)"(?=\s+"[a-zA-Z:]+"|\s*$)', metadata_str)
    if title_match:
        try:
            val = title_match.group(1)
            metadata['title'] = val.encode().decode('unicode-escape').encode('latin1').decode('utf-8', errors='ignore').replace('\\"', '"')
        except Exception:
            metadata['title'] = title_match.group(1)
            
    # Extract artist
    artist_match = re.search(r'"xesam:artist"\s+as\s+\d+\s+"(.*?)"(?=\s+"[a-zA-Z:]+"|\s*$)', metadata_str)
    if artist_match:
        try:
            val = artist_match.group(1)
            metadata['artist'] = val.encode().decode('unicode-escape').encode('latin1').decode('utf-8', errors='ignore').replace('\\"', '"')
        except Exception:
            metadata['artist'] = artist_match.group(1)
    else:
        artist_match = re.search(r'"xesam:artist"\s+s\s+"(.*?)"(?=\s+"[a-zA-Z:]+"|\s*$)', metadata_str)
        if artist_match:
            try:
                val = artist_match.group(1)
                metadata['artist'] = val.encode().decode('unicode-escape').encode('latin1').decode('utf-8', errors='ignore').replace('\\"', '"')
            except Exception:
                metadata['artist'] = artist_match.group(1)
                
    return metadata

def control_player(action):
    players = get_dbus_players()
    if not players:
        return
        
    active_player = None
    for player in players:
        status_raw = get_property(player, "PlaybackStatus")
        if status_raw:
            status = status_raw.split()[-1].strip('"')
            if status == "Playing":
                active_player = player
                break
            elif not active_player:
                active_player = player

    if not active_player:
        return

    methods = {
        "play-pause": "PlayPause",
        "next": "Next",
        "prev": "Previous"
    }
    
    method = methods.get(action)
    if method:
        try:
            subprocess.run([
                "busctl", "--user", "call", active_player,
                "/org/mpris/MediaPlayer2", "org.mpris.MediaPlayer2.Player", method
            ], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        except Exception:
            pass

def main():
    # Handle control arguments if passed
    if len(sys.argv) > 1:
        action = sys.argv[1]
        control_player(action)
        return

    players = get_dbus_players()
    if not players:
        print(json.dumps({"text": "", "alt": "", "tooltip": "No media players running", "class": "empty"}))
        return

    # Find active playing player, or default to the first one
    active_player = None
    active_status = "Paused"
    
    for player in players:
        status_raw = get_property(player, "PlaybackStatus")
        if status_raw:
            status = status_raw.split()[-1].strip('"')
            if status == "Playing":
                active_player = player
                active_status = "Playing"
                break
            elif not active_player:
                active_player = player
                active_status = status

    if not active_player:
        print(json.dumps({"text": "", "alt": "", "tooltip": "No active media players", "class": "empty"}))
        return

    metadata_raw = get_property(active_player, "Metadata")
    metadata = parse_metadata(metadata_raw)
    
    title = metadata.get('title', 'Unknown Title')
    artist = metadata.get('artist', '')
    
    icon = "󰝚" if active_status == "Playing" else "󰏤"
    display_text = title
    if artist:
        display_text = f"{title} - {artist}"
        
    # Truncate if too long
    if len(display_text) > 35:
        display_text = display_text[:32] + "..."

    status_class = active_status.lower()

    # Determine player icon/name
    if 'chromium' in active_player or 'chrome' in active_player:
        player_icon = ""
        player_name = "Chrome"
    elif 'firefox' in active_player:
        player_icon = ""
        player_name = "Firefox"
    elif 'spotify' in active_player:
        player_icon = ""
        player_name = "Spotify"
    else:
        player_icon = "󰝚"
        player_name = active_player.split('.')[-1].capitalize()

    tooltip = f"Media Player: {player_icon} {player_name}\nStatus: {active_status}\n\nTitle: {title}\nArtist: {artist}"

    out = {
        "text": f"{icon} {display_text}",
        "class": status_class,
        "tooltip": tooltip,
        "alt": active_player
    }
    print(json.dumps(out))

if __name__ == "__main__":
    main()
