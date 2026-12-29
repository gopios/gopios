#!/bin/sh
# Ensure XDG_RUNTIME_DIR is exported for all login shells if active systemd user runtime directory exists
if [ -z "$XDG_RUNTIME_DIR" ] && [ -d "/run/user/$(id -u)" ]; then
    export XDG_RUNTIME_DIR="/run/user/$(id -u)"
fi
