#!/bin/bash
# ==============================================================================
# GopiOS First Login Setup: Dark Mode & Touchpad Natural Scrolling
# ==============================================================================

# Wait a brief moment for desktop shell and D-Bus session to settle
sleep 2

# ------------------------------------------------------------------------------
# 1. Apply Dark Mode (KDE Breeze Dark)
# ------------------------------------------------------------------------------
if command -v plasma-apply-lookandfeel &>/dev/null; then
    for attempt in {1..5}; do
        if plasma-apply-lookandfeel --apply Kar 2>/dev/null || \
           plasma-apply-lookandfeel --apply org.kde.breezedark.desktop 2>/dev/null || \
           plasma-apply-lookandfeel --apply org.kde.breezedark 2>/dev/null; then
            break
        fi
        sleep 1
    done
fi

if command -v plasma-apply-colorscheme &>/dev/null; then
    plasma-apply-colorscheme CatppuccinMochaFlamingo 2>/dev/null || true
fi

# ------------------------------------------------------------------------------
# 2. Configure Laptop Touchpad: Reverse / Natural Scrolling & Tap-to-Click
# ------------------------------------------------------------------------------

# (A) KDE Plasma (KWin Wayland)
if command -v busctl &>/dev/null; then
    # Poll up to 10 seconds for KWin input devices to appear on D-Bus
    for i in {1..10}; do
        if busctl --user tree org.kde.KWin 2>/dev/null | grep -q 'InputDevice'; then
            break
        fi
        sleep 1
    done

    for dev in $(busctl --user tree org.kde.KWin 2>/dev/null | grep -o '/org/kde/KWin/InputDevice/event[0-9]*'); do
        is_touchpad=$(busctl --user get-property org.kde.KWin "$dev" org.kde.KWin.InputDevice touchpad 2>/dev/null | awk '{print $2}')
        if [ "$is_touchpad" = "true" ]; then
            busctl --user set-property org.kde.KWin "$dev" org.kde.KWin.InputDevice naturalScroll b true 2>/dev/null || true
            busctl --user set-property org.kde.KWin "$dev" org.kde.KWin.InputDevice tapToClick b true 2>/dev/null || true
            busctl --user set-property org.kde.KWin "$dev" org.kde.KWin.InputDevice tapAndDrag b true 2>/dev/null || true
        fi
    done
fi

# (B) Write persistent settings to ~/.config/kcminputrc for KDE Plasma
if command -v kwriteconfig6 &>/dev/null; then
    kwriteconfig6 --file kcminputrc --group "Mouse" --key "XLbInptNaturalScroll" "true" 2>/dev/null || true
    kwriteconfig6 --file kcminputrc --group "Libinput" --group "Defaults" --group "Touchpad" --key "NaturalScroll" "true" 2>/dev/null || true
    kwriteconfig6 --file kcminputrc --group "Libinput" --group "Defaults" --group "Touchpad" --key "TapToClick" "true" 2>/dev/null || true
    kwriteconfig6 --file kcminputrc --group "Libinput" --group "Defaults" --group "Touchpad" --key "TapAndDrag" "true" 2>/dev/null || true
fi

# (C) Hyprland
if [ -n "$HYPRLAND_INSTANCE_SIGNATURE" ] && command -v hyprctl &>/dev/null; then
    hyprctl keyword input:touchpad:natural_scroll true 2>/dev/null || true
    hyprctl keyword input:touchpad:tap-to-click true 2>/dev/null || true
    hyprctl keyword input:touchpad:tap-and-drag true 2>/dev/null || true
fi

# (D) X11 Fallback
if [ -n "$DISPLAY" ] && command -v xinput &>/dev/null; then
    for id in $(xinput list --id-only 2>/dev/null); do
        if xinput list-props "$id" 2>/dev/null | grep -qi "touchpad"; then
            prop_id=$(xinput list-props "$id" 2>/dev/null | grep -i "Natural Scrolling Enabled (" | head -n1 | grep -o '([0-9]*)' | tr -d '()')
            [ -n "$prop_id" ] && xinput set-prop "$id" "$prop_id" 1 2>/dev/null || true
            tap_id=$(xinput list-props "$id" 2>/dev/null | grep -i "Tapping Enabled (" | head -n1 | grep -o '([0-9]*)' | tr -d '()')
            [ -n "$tap_id" ] && xinput set-prop "$id" "$tap_id" 1 2>/dev/null || true
        fi
    done
fi

# ------------------------------------------------------------------------------
# 3. Clean up first-run autostart entries
# ------------------------------------------------------------------------------
mkdir -p "$HOME/.local/state/gopios" 2>/dev/null || true
touch "$HOME/.local/state/gopios/first-setup-done" 2>/dev/null || true
rm -f "$HOME/.config/autostart/gopios-first-setup.desktop" 2>/dev/null || true
rm -f "$HOME/.config/autostart/set-dark-mode.desktop" 2>/dev/null || true
rm -f "$HOME/.config/autostart/touchpad-natural-scroll.desktop" 2>/dev/null || true
