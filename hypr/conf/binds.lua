-- https://wiki.hypr.land/configuring/core/binds/
-- https://wiki.hypr.land/configuring/core/dispatchers/

local mainMod = "SUPER"

local function key(k)
    return mainMod .. " + " .. k
end

local scripts = "~/.config/hypr/Scripts/"
local rofi    = "~/.config/rofi/scripts/"

-- Lock
hl.bind(key("L"), hl.dsp.exec_cmd("hyprlock"))
hl.bind("switch:Lid Switch", hl.dsp.exec_cmd("hyprlock"), { locked = true })

-- Apps
hl.bind(key("Z"), hl.dsp.exec_cmd("alacritty"))
hl.bind(key("F"), hl.dsp.exec_cmd("thunar"))
hl.bind(key("B"), hl.dsp.exec_cmd("firefox"))
hl.bind(key("S"), hl.dsp.exec_cmd("spotify"))
hl.bind(key("A"), hl.dsp.exec_cmd("rofi -show drun"))

-- Windows
hl.bind(key("R"),     hl.dsp.window.close())
hl.bind(key("SPACE"), hl.dsp.window.float({ action = "toggle" }))
hl.bind(key("E"),     hl.dsp.window.fullscreen({ mode = "fullscreen", action = "toggle" }))
hl.bind(key("P"),     hl.dsp.window.pseudo())

-- Desktop
hl.bind(key("SHIFT + B"), hl.dsp.exec_cmd(scripts .. "reload-waybar.sh"))
hl.bind(key("Return"),    hl.dsp.exec_cmd(scripts .. "wallpaper.sh"))
hl.bind(key("SHIFT + S"), hl.dsp.exec_cmd(rofi .. "screenshot-wl.sh"))
hl.bind(key("Escape"),    hl.dsp.exec_cmd(rofi .. "power"))

-- Volume (wpctl) and brightness (brightnessctl): work on the lock screen and repeat when held
local media = { locked = true, repeating = true }
hl.bind("XF86AudioRaiseVolume",  hl.dsp.exec_cmd("wpctl set-volume -l 1.5 @DEFAULT_AUDIO_SINK@ 5%+"), media)
hl.bind("XF86AudioLowerVolume",  hl.dsp.exec_cmd("wpctl set-volume @DEFAULT_AUDIO_SINK@ 5%-"),        media)
hl.bind("XF86AudioMute",         hl.dsp.exec_cmd("wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle"),       { locked = true })
hl.bind("XF86MonBrightnessUp",   hl.dsp.exec_cmd("brightnessctl set +5%"),                            media)
hl.bind("XF86MonBrightnessDown", hl.dsp.exec_cmd("brightnessctl set 5%-"),                            media)

-- Move focus with mainMod + arrow keys
hl.bind(key("left"),  hl.dsp.focus({ direction = "left" }))
hl.bind(key("right"), hl.dsp.focus({ direction = "right" }))
hl.bind(key("up"),    hl.dsp.focus({ direction = "up" }))
hl.bind(key("down"),  hl.dsp.focus({ direction = "down" }))

-- Resize the active window with mainMod + ALT + arrow keys
local resize = { repeating = true }
hl.bind(key("ALT + left"),  hl.dsp.window.resize({ x = -60, y = 0,   relative = true }), resize)
hl.bind(key("ALT + right"), hl.dsp.window.resize({ x = 60,  y = 0,   relative = true }), resize)
hl.bind(key("ALT + up"),    hl.dsp.window.resize({ x = 0,   y = -60, relative = true }), resize)
hl.bind(key("ALT + down"),  hl.dsp.window.resize({ x = 0,   y = 60,  relative = true }), resize)

-- Workspaces 1-10 on the number row.
-- Bound by keycode (code:10 = key "1/&" ... code:19 = key "0/à") so it works in AZERTY
-- without SHIFT and does not depend on the keyboard layout.
--   mainMod + key         -> go to workspace
--   mainMod + SHIFT + key -> move the active window to workspace
for i = 1, 10 do
    local code = "code:" .. (9 + i)
    hl.bind(key(code),             hl.dsp.focus({ workspace = i }))
    hl.bind(key("SHIFT + " .. code), hl.dsp.window.move({ workspace = i }))
end

-- Scroll through existing workspaces with mainMod + scroll
hl.bind(key("mouse_down"), hl.dsp.focus({ workspace = "e+1" }))
hl.bind(key("mouse_up"),   hl.dsp.focus({ workspace = "e-1" }))

-- Move/resize windows with mainMod + LMB/RMB and dragging
hl.bind(key("mouse:272"), hl.dsp.window.drag(),   { mouse = true })
hl.bind(key("mouse:273"), hl.dsp.window.resize(), { mouse = true })
