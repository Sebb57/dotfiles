-- https://wiki.hypr.land/configuring/core/autostart/
-- Runs once, when Hyprland starts (old exec-once).
hl.on("hyprland.start", function()
    hl.exec_cmd("waybar")
    hl.exec_cmd("hyprpaper")
    hl.exec_cmd("dunst")
end)
