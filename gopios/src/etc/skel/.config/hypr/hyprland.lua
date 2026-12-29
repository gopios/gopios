-- Hyprland Lua Configuration
-- Migrated from hyprland.conf

local mainMod = "SUPER"

-- --- Monitor Setup ---
-- Load ~/.config/hypr/monitors.lua; fall back to auto-detection if missing/invalid
local monitors_ok = pcall(require, "monitors")
if not monitors_ok then
    hl.monitor({
        output = "",
        mode = "preferred",
        position = "auto",
        scale = "auto",
    })
end

-- --- Environment Variables ---
hl.env("XDG_MENU_PREFIX", "arch-")
hl.env("AQ_NO_MODIFIERS", "1")
hl.env("WLR_NO_HARDWARE_CURSORS", "1")
hl.env("WLR_RENDERER_ALLOW_SOFTWARE", "1")

-- --- General Settings & Window Decorations ---
hl.config({
    general = {
        gaps_in = 6,
        gaps_out = 12,
    },
    decoration = {
        rounding = 10,
        blur = {
            enabled = true,
            size = 8,
            passes = 2,
            new_optimizations = true,
        },
    },
    cursor = {
        no_hardware_cursors = true,
    },
    binds = {
        scroll_event_delay = 0,
    },
    input = {
        touchpad = {
            natural_scroll = true,
            tap_to_click = true,
            tap_and_drag = true,
        },
    },
})

-- --- Autostart Daemons ---
hl.on("hyprland.start", function()
    hl.exec_cmd("dbus-update-activation-environment --systemd WAYLAND_DISPLAY XDG_CURRENT_DESKTOP XDG_MENU_PREFIX XDG_DATA_DIRS PATH")
    hl.exec_cmd("kbuildsycoca6 --noincremental")
    hl.exec_cmd("hypridle")
    hl.exec_cmd("mako")
    hl.exec_cmd("waybar")
    hl.exec_cmd("swww-daemon")
    hl.exec_cmd("wl-paste --type text --watch cliphist store")
    hl.exec_cmd("wl-paste --type image --watch cliphist store")
    hl.exec_cmd("/usr/lib/polkit-kde-authentication-agent-1")
    hl.exec_cmd("sh -c '[ -x /usr/local/bin/gopios-autorun-installer ] && exec /usr/local/bin/gopios-autorun-installer'")
end)

-- --- Keybindings ---

-- Zoom controls (Per-Monitor Zoom with Shift + Scroll, Super + Shift + Z to reset)
local monitor_zooms = {}
local last_cursor_mon = nil
local zoom_timer = nil

local function get_current_monitor_name()
    local m = hl.get_monitor_at_cursor() or hl.get_active_monitor()
    if m and m.name then
        return m.name
    end
    return "default"
end

local function has_active_zoom()
    for _, z in pairs(monitor_zooms) do
        if z > 1.001 then
            return true
        end
    end
    return false
end

local function update_zoom_for_monitor(mon_name)
    local target_zoom = monitor_zooms[mon_name] or 1.0
    local cur = hl.get_config("cursor:zoom_factor") or 1.0
    if math.abs(cur - target_zoom) > 0.001 then
        hl.config({ cursor = { zoom_factor = target_zoom } })
    end
end

local function check_monitor_transition()
    local mon_name = get_current_monitor_name()
    if mon_name ~= last_cursor_mon then
        last_cursor_mon = mon_name
        update_zoom_for_monitor(mon_name)
    end
end

local function get_zoom_timer()
    if not zoom_timer and hl.timer then
        zoom_timer = hl.timer(function()
            check_monitor_transition()
        end, { timeout = 50, type = "repeat" })
        zoom_timer:set_enabled(false)
    end
    return zoom_timer
end

local function zoom(delta)
    local mon = get_current_monitor_name()
    last_cursor_mon = mon
    local cur = monitor_zooms[mon] or hl.get_config("cursor:zoom_factor") or 1.0
    local next_zoom = math.max(1.0, math.min(10.0, math.floor((cur + delta) * 100 + 0.5) / 100))
    monitor_zooms[mon] = next_zoom
    hl.config({ cursor = { zoom_factor = next_zoom } })

    local t = get_zoom_timer()
    if t then
        if has_active_zoom() then
            t:set_enabled(true)
        else
            t:set_enabled(false)
        end
    end
end

local function reset_zoom()
    local current_mon = get_current_monitor_name()
    monitor_zooms = {}
    last_cursor_mon = current_mon
    hl.config({ cursor = { zoom_factor = 1.0 } })
    local t = get_zoom_timer()
    if t then
        t:set_enabled(false)
    end
end

hl.on("monitor.focused", function(m)
    local mon_name = (m and m.name) or get_current_monitor_name()
    last_cursor_mon = mon_name
    update_zoom_for_monitor(mon_name)
end)

hl.bind("SHIFT + mouse_up", function() zoom(0.1) end)
hl.bind("SHIFT + mouse_down", function() zoom(-0.1) end)
hl.bind(mainMod .. " + SHIFT + Z", reset_zoom)

-- Terminals & Launchers
hl.bind(mainMod .. " + Q", hl.dsp.exec_cmd("kitty"))
hl.bind(mainMod .. " + R", hl.dsp.exec_cmd("pkill rofi || rofi -show drun"))
hl.bind(mainMod .. " + SUPER_L", hl.dsp.exec_cmd("pkill rofi || rofi -show drun"), { release = true })
hl.bind(mainMod .. " + B", hl.dsp.exec_cmd("pkill waybar || waybar"))

-- Screenshot Tool (grimblast)
hl.bind("Print", hl.dsp.exec_cmd("grimblast --notify copy area"))
hl.bind(mainMod .. " + Print", hl.dsp.exec_cmd("mkdir -p ~/Pictures/Screenshots && grimblast --notify save output ~/Pictures/Screenshots/screenshot_$(date +%Y-%m-%d_%H-%M-%S).png"))
hl.bind("CONTROL + SHIFT + Print", hl.dsp.exec_cmd("mkdir -p ~/Pictures/Screenshots && grimblast --notify copysave active ~/Pictures/Screenshots/screenshot_$(date +%Y-%m-%d_%H-%M-%S).png"))
hl.bind("CONTROL + SHIFT + " .. mainMod .. " + Print", hl.dsp.exec_cmd("mkdir -p ~/Pictures/Screenshots && grimblast --notify copysave screen ~/Pictures/Screenshots/screenshot_$(date +%Y-%m-%d_%H-%M-%S).png"))

-- Screen Recorder (wf-recorder)
hl.bind(mainMod .. " + ALT + R", hl.dsp.exec_cmd("~/.config/hypr/scripts/screen_record.sh"))

-- Switch workspaces on the current monitor with Super + Ctrl + Left/Right Arrow
hl.bind(mainMod .. " + CONTROL + left", hl.dsp.focus({ workspace = "r-1" }))
hl.bind(mainMod .. " + CONTROL + right", hl.dsp.focus({ workspace = "r+1" }))

-- Move active window to a relative workspace with Super + Ctrl + Shift + Left/Right Arrow
hl.bind(mainMod .. " + CONTROL + SHIFT + left", hl.dsp.window.move({ workspace = "r-1" }))
hl.bind(mainMod .. " + CONTROL + SHIFT + right", hl.dsp.window.move({ workspace = "r+1" }))

-- Wallpaper switcher with Super + W
hl.bind(mainMod .. " + W", hl.dsp.exec_cmd("~/.config/waybar/scripts/wallpaper_menu.sh"))

-- Switch window focus with Super + Arrow keys
hl.bind(mainMod .. " + left", hl.dsp.focus({ direction = "left" }))
hl.bind(mainMod .. " + right", hl.dsp.focus({ direction = "right" }))
hl.bind(mainMod .. " + up", hl.dsp.focus({ direction = "up" }))
hl.bind(mainMod .. " + down", hl.dsp.focus({ direction = "down" }))

-- Hardware Volume & Brightness Keys
hl.bind("XF86AudioRaiseVolume", hl.dsp.exec_cmd("wpctl set-volume -l 1.5 @DEFAULT_AUDIO_SINK@ 5%+"), { repeatable = true, locked = true })
hl.bind("XF86AudioLowerVolume", hl.dsp.exec_cmd("wpctl set-volume @DEFAULT_AUDIO_SINK@ 5%-"), { repeatable = true, locked = true })
hl.bind("XF86AudioMute", hl.dsp.exec_cmd("wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle"), { locked = true })
hl.bind("XF86AudioMicMute", hl.dsp.exec_cmd("wpctl set-mute @DEFAULT_AUDIO_SOURCE@ toggle"), { locked = true })
hl.bind("XF86MonBrightnessUp", hl.dsp.exec_cmd("brightnessctl set +5%"), { repeatable = true, locked = true })
hl.bind("XF86MonBrightnessDown", hl.dsp.exec_cmd("brightnessctl set 5%-"), { repeatable = true, locked = true })

