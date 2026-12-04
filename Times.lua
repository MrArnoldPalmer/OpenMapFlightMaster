-- OpenMap Flight Master: flight time estimates and measurements.
local ADDON, ns = ...

local T = {}
ns.Times = T

local SPEED = 30     -- yards per second, same figure OpenMap uses
local FUDGE = 1.2    -- straight lines are shorter than the real curved paths

function T.Clock(secs)
    secs = math.floor(secs + 0.5)
    return format("%d:%02d", math.floor(secs / 60), secs % 60)
end

-- A leg OpenMap has already timed: OpenMapDB.worldmap.flightTimes["From|To"] (taxi node names).
local function OpenMapLeg(a, b)
    local db = _G.OpenMapDB
    local wm = type(db) == "table" and db.worldmap
    local times = type(wm) == "table" and wm.flightTimes
    if type(times) ~= "table" or not (a.name and b.name) then return end
    local t = times[a.name .. "|" .. b.name]
    if type(t) == "number" then return t end
end

-- Seconds to fly from the current master to node, and whether it was measured.
function T.For(node)
    local N = ns.Nodes
    if N.currentKey and node.key then
        local m = ns.db.times[N.currentKey .. ">" .. node.key]
        if m then return m, true end
    end
    local hops = N.Hops(node.slot)
    if #hops == 0 then return nil end
    local total, measured = 0, true
    for _, hop in ipairs(hops) do
        local a, b = hop[1], hop[2]
        local t = OpenMapLeg(a, b)
        if t then
            total = total + t
        elseif a.wx and b.wx then
            local dx, dy = a.wx - b.wx, a.wy - b.wy
            total = total + math.sqrt(dx * dx + dy * dy) * FUDGE / SPEED
            measured = false
        else
            return nil
        end
    end
    return total, measured
end

-- Measure every flight taken (whole trip, stops included), whichever map it was started from.
local ticker
hooksecurefunc("TakeTaxiNode", function(slot)
    local N = ns.Nodes
    if not ns.state.active then N.Scan() end
    local to = N.bySlot[slot]
    if not (N.currentKey and to and to.key) then return end

    local pending = { key = N.currentKey .. ">" .. to.key, t0 = GetTime() }
    if ticker then ticker:Cancel() end
    ticker = C_Timer.NewTicker(0.5, function(self)
        local onTaxi = UnitOnTaxi("player")
        if not pending.started then
            if onTaxi then
                pending.started = GetTime()
            elseif GetTime() - pending.t0 > 10 then
                self:Cancel()
            end
        elseif not onTaxi then
            local secs = GetTime() - pending.started
            if secs > 5 and ns.db then ns.db.times[pending.key] = math.floor(secs + 0.5) end
            self:Cancel()
        end
    end)
end)
