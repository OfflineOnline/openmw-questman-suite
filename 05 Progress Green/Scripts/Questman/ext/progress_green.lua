-- Questman add-on "Progress Green": add-ons / categories / factions you have finished completely turn green
-- on the Progress tab (e.g. "AFFresh: 29 / 29").
local M = {}
function M.ui(U)
    local util = require('openmw.util')
    local GREEN = util.color.rgb(0.45, 0.85, 0.45)
    U.addStatRowHook(function(_, x, opts)
        if x and x.total and x.total > 0 and x.done and x.done >= x.total then
            opts.labelColor = GREEN
            opts.valueColor = GREEN
        end
    end)
end
return M
