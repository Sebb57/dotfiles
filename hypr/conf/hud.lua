-- HUD panels: small floating kitty windows driven by hypr/hud/hud
--   SUPER + M   now playing (album art, controls) + cava
--   SUPER + U   utilities (sys, top, wifi, bluetooth, volume/brightness, calendar, power)
-- Same shortcut again closes the panel. Everything inside works from the keyboard.

-- window sizes in pixels ("width height"); text size is in hud/kitty.conf
local SIZES = {
    music = "860 520",
    utils = "940 500",
}

-- distance from the screen edge for the music panel (x) and below the bar (y)
local MUSIC_POS = "monitor_w-window_w-20 80"

local hud = "~/.config/hypr/hud/hud"

local function key(k)
    return "SUPER + " .. k
end

hl.bind(key("M"), hl.dsp.exec_cmd(hud .. " music"))
hl.bind(key("U"), hl.dsp.exec_cmd(hud .. " utils"))

-- Music: media keys + SUPER + CTRL + arrows (spotify first, any player otherwise)
local player = "playerctl -p spotify,%any "
local locked = { locked = true }
hl.bind("XF86AudioPlay", hl.dsp.exec_cmd(player .. "play-pause"), locked)
hl.bind("XF86AudioPause", hl.dsp.exec_cmd(player .. "play-pause"), locked)
hl.bind("XF86AudioNext", hl.dsp.exec_cmd(player .. "next"), locked)
hl.bind("XF86AudioPrev", hl.dsp.exec_cmd(player .. "previous"), locked)
hl.bind("XF86AudioStop", hl.dsp.exec_cmd(player .. "stop"), locked)
hl.bind(key("CTRL + SPACE"), hl.dsp.exec_cmd(player .. "play-pause"))
hl.bind(key("CTRL + right"), hl.dsp.exec_cmd(player .. "next"))
hl.bind(key("CTRL + left"), hl.dsp.exec_cmd(player .. "previous"))
hl.bind(key("CTRL + up"), hl.dsp.exec_cmd(player .. "volume 0.05+"), { repeating = true })
hl.bind(key("CTRL + down"), hl.dsp.exec_cmd(player .. "volume 0.05-"), { repeating = true })

-- Colors from palette.css (shared with waybar and the panels)
local function palette()
    local colors = { case = "d8cbae", case_dark = "b2a487" }
    local f = io.open(os.getenv("HOME") .. "/.config/hypr/palette.css")
    if f then
        for name, hex in f:read("a"):gmatch("@define%-color%s+([%w_]+)%s+#(%x%x%x%x%x%x)") do
            colors[name] = hex
        end
        f:close()
    end
    return colors
end

local colors = palette()

-- Look: square, beige border, pinned on every workspace
local function panel(name, size, placement)
    local rule = {
        name = name,
        match = { class = "^" .. name .. "$" },
        float = true,
        pin = true,
        size = size,
        rounding = 0,
        border_size = 3,
        border_color = "rgb(" .. colors.case .. ") rgb(" .. colors.case_dark .. ")", -- active, inactive
        animation = "popin 90%",
    }
    for k, v in pairs(placement) do
        rule[k] = v
    end
    hl.window_rule(rule)
end

panel("hud-music", SIZES.music, { move = MUSIC_POS })
panel("hud-utils", SIZES.utils, { center = true })
