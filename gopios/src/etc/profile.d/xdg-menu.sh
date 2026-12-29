#!/bin/sh
# Ensure XDG_MENU_PREFIX defaults to arch- for Dolphin and KDE applications
if [ -z "$XDG_MENU_PREFIX" ]; then
    export XDG_MENU_PREFIX=arch-
fi
