# Auto-run GopiOS installer strictly on primary console TTY1 in headless/server live media
# Never run inside a desktop/display-manager session or graphical environment
if [ -n "$DISPLAY" ] || [ -n "$WAYLAND_DISPLAY" ] || [ -n "$DESKTOP_SESSION" ] || [ -n "$XDG_CURRENT_DESKTOP" ] || [ "$XDG_SESSION_TYPE" = "wayland" ] || [ "$XDG_SESSION_TYPE" = "x11" ]; then
    return 0 2>/dev/null || exit 0
fi

# Only run for root on text virtual terminal tty1
if [ "$(id -u)" -eq 0 ] && [ "$(tty 2>/dev/null)" = "/dev/tty1" ] && [ ! -f /tmp/.gopios_installer_autorun_done ]; then
    touch /tmp/.gopios_installer_autorun_done
    echo "=========================================="
    echo " Starting GopiOS Server Installer..."
    echo "=========================================="
    sleep 1
    exec /usr/bin/install-gopios
fi
