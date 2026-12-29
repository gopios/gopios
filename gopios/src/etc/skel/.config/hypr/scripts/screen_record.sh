#!/usr/bin/env bash

# Directory to save recordings
SAVE_DIR="$HOME/Videos"
mkdir -p "$SAVE_DIR"

# Generate a filename with timestamp
FILENAME="$SAVE_DIR/recording_$(date +%Y-%m-%d_%H-%M-%S).mp4"
LOG_FILE="/tmp/wf-recorder.log"

# Check if wf-recorder is already running
if pgrep -x "wf-recorder" > /dev/null; then
    # Stop recording gracefully by sending SIGINT (2)
    pkill -INT -x wf-recorder
    
    # Notify user
    notify-send -i video-x-generic "Screen Recorder" "Recording stopped and saved to Videos/"
else
    # Notify user that selection is active
    notify-send -i video-x-generic "Screen Recorder" "Select an area to start recording..."
    
    # Select area using slurp
    GEOM=$(slurp -d)
    
    # If selection was cancelled, exit
    if [ -z "$GEOM" ]; then
        notify-send -i video-x-generic "Screen Recorder" "Recording cancelled"
        exit 0
    fi
    
    # Parse GEOM (format: X,Y WxH) and force even dimensions (required by libx264/FFmpeg)
    if [[ $GEOM =~ ^([0-9]+),([0-9]+)\ ([0-9]+)x([0-9]+)$ ]]; then
        X=${BASH_REMATCH[1]}
        Y=${BASH_REMATCH[2]}
        W=${BASH_REMATCH[3]}
        H=${BASH_REMATCH[4]}
        
        # Round down to nearest even number
        W=$(( W - (W % 2) ))
        H=$(( H - (H % 2) ))
        
        GEOM="${X},${Y} ${W}x${H}"
    fi
    
    # Start recording in background and redirect output to log
    wf-recorder -g "$GEOM" -f "$FILENAME" > "$LOG_FILE" 2>&1 &
    
    # Wait a moment to ensure it started
    sleep 0.8
    if pgrep -x "wf-recorder" > /dev/null; then
        notify-send -i video-x-generic "Screen Recorder" "Recording started..."
    else
        # Fetch the last couple of lines from the log for context
        ERROR_MSG=$(tail -n 2 "$LOG_FILE" | tr '\n' ' ')
        notify-send -u critical -i dialog-error "Screen Recorder Failed" "$ERROR_MSG"
    fi
fi
