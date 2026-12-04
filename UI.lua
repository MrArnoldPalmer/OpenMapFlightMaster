-- OpenMap Flight Master: tooltip, confirm/fly and route lines, shared by both icon modes.
local ADDON, ns = ...

local U = {}
ns.UI = U

-- Runs fn, and on an error remembers it (/omfm status) instead of breaking the tooltip.
local function Try(label, fn, ...)
    local ok, a, b = pcall(fn, ...)
    if ok then return a, b end
    U.lastError = label .. ": " .. tostring(a)
    ns.Debug(U.lastError)
end
U.Try = Try

local function Plain(v)
    if issecretvalue and issecretvalue(v) then return nil end
    return v
end

local function Money(copper)
    if GetMoneyString then return GetMoneyString(copper, true) end
    if GetCoinTextureString then return GetCoinTextureString(copper) end
    local g, s, c = math.floor(copper / 10000), math.floor(copper / 100) % 100, copper % 100
    return format("%dg %ds %dc", g, s, c)
end

function U.Details(node)
    local parts = {}
    local cost = Try("cost", function()
        local c = Plain(TaxiNodeCost(node.slot))
        if type(c) == "number" and c > 0 then return Money(c) end
    end)
    if cost then parts[#parts + 1] = cost end
    local stops = Try("stops", function()
        local legs = Plain(GetNumRoutes(node.slot))
        if type(legs) == "number" and legs > 1 then
            return format("%d stop%s", legs - 1, legs > 2 and "s" or "")
        end
    end)
    if stops then parts[#parts + 1] = stops end
    local time = Try("time", function()
        local secs, measured = ns.Times.For(node)
        if secs then return (measured and "" or "about ") .. ns.Times.Clock(secs) end
    end)
    if time then parts[#parts + 1] = time end
    return parts
end

-- why a flight point that isn't flyable from here isn't: never learned, or no path
function U.WhyNot(kind, learned)
    if kind == "DISTANT" or learned == false then
        return "Not discovered yet", 1, 0.5, 0.3
    end
    return "No flight path from this flight master", 0.6, 0.6, 0.6
end

function U.Tooltip(owner, node, learned)
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    GameTooltip:AddLine(node.name, 1, 0.82, 0)
    if node.kind == "CURRENT" then
        GameTooltip:AddLine("You are here", 1, 0.3, 0.25)
    elseif node.kind == "REACHABLE" then
        for _, line in ipairs(U.Details(node)) do GameTooltip:AddLine(line, 1, 1, 1) end
        if ns.db.confirm then
            GameTooltip:AddLine("Click to fly, Shift-click to skip the check", 0.2, 1, 0.2)
        else
            GameTooltip:AddLine("Click to fly", 0.2, 1, 0.2)
        end
    else
        GameTooltip:AddLine(U.WhyNot(node.kind, learned))
    end
    GameTooltip:Show()
end

function U.Fly(node, skipConfirm)
    if not (node and node.kind == "REACHABLE" and ns.state.active) then return end
    if ns.db.confirm and not skipConfirm then
        local detail = table.concat(U.Details(node), "   ")
        local shown = StaticPopup_Show("OMFM_CONFIRM_FLY", node.name, detail, { slot = node.slot, name = node.name })
        if not shown then
            U.lastError = "confirm dialog didn't show"
            ns.Debug(U.lastError)
        end
    else
        TakeTaxiNode(node.slot)
    end
end

-- Route legs as lines between icon frames. `route` = { layer = frame, lines = {} },
-- `pinFor(node)` returns the frame drawn for a node (or nil).
function U.ClearRoute(route)
    if not route then return end
    for _, l in ipairs(route.lines) do l:Hide() end
end

local function Draw(route, node, pinFor, thickness)
    for i, hop in ipairs(ns.Nodes.Hops(node.slot)) do
        local a, b = pinFor(hop[1]), pinFor(hop[2])
        if a and b then
            local edge = route.lines[2 * i - 1]
            if not edge then
                edge = route.layer:CreateLine(nil, "ARTWORK")
                edge:SetColorTexture(0.25, 0.16, 0.05, 0.8)
                route.lines[2 * i - 1] = edge
            end
            local core = route.lines[2 * i]
            if not core then
                core = route.layer:CreateLine(nil, "OVERLAY")
                core:SetColorTexture(1, 0.82, 0.3, 0.95)
                route.lines[2 * i] = core
            end
            edge:SetStartPoint("CENTER", a)
            edge:SetEndPoint("CENTER", b)
            edge:SetThickness(thickness * 1.9)
            edge:Show()
            core:SetStartPoint("CENTER", a)
            core:SetEndPoint("CENTER", b)
            core:SetThickness(thickness)
            core:Show()
        end
    end
end

function U.DrawRoute(route, node, pinFor, thickness)
    U.ClearRoute(route)
    if not (route and route.layer and node and node.kind == "REACHABLE") then return end
    Try("route", Draw, route, node, pinFor, thickness)
end
