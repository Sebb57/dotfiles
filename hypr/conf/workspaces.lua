-- Workspaces stay numbered 1..N: when 5 closes, 6 becomes 5 and SUPER + 5 goes there

local function compact()
    local ids = {}
    for _, ws in ipairs(hl.get_workspaces()) do
        if ws.id > 0 then -- skips special and named workspaces
            ids[#ids + 1] = ws.id
        end
    end
    table.sort(ids)
    for i, id in ipairs(ids) do
        if id ~= i then
            hl.dispatch(hl.dsp.workspace.change_id({ workspace = id, id = i }))
        end
    end
end

-- deferred so the workspace list is up to date when compact() reads it
local function schedule()
    hl.timer(compact, { timeout = 1, type = "oneshot" })
end

hl.on("workspace.removed", schedule)
hl.on("workspace.created", schedule) -- SUPER + 9 with 3 workspaces lands on 4
