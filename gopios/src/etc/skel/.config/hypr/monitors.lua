-- Monitor Configuration
-- Auto-detects all connected displays at their preferred resolution and scale.
-- To customize specific displays, run `hyprctl monitors` to see output names
-- and add per-output hl.monitor({ ... }) entries below.

hl.monitor({
    output = "",
    mode = "preferred",
    position = "auto",
    scale = "auto",
})
