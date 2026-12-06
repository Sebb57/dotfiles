-- HUD panels: small floating kitty windows driven by hypr/hud/hud
--   SUPER + M   now playing (album art, cava bars, controls)
--   SUPER + U   utilities menu (sys, top, wifi, bluetooth, volume/brightness, calendar, power)
-- Same shortcut again closes the panel. Everything inside works from the keyboard.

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

-- Look: square, neon border, pinned on every workspace
local function panel(name, size, placement)
    local rule = {
        name = name,
        match = { class = "^" .. name .. "$" },
        float = true,
        pin = true,
        size = size,
        rounding = 0,
        border_size = 2,
        border_color = "rgba(00e5ffee) rgba(ff2e88ee) 45deg",
        animation = "popin 90%",
    }
    for k, v in pairs(placement) do
        rule[k] = v
    end
    hl.window_rule(rule)
end

panel("hud-music", "820 400", { move = "monitor_w-window_w-20 52" })
panel("hud-utils", "940 500", { center = true })
