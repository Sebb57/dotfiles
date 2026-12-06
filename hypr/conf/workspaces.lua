-- When a workspace closes, the ones above slide down: 5 closes, 6 becomes 5.
-- New workspaces keep their number: SUPER + 9 opens 9, even from 2.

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
