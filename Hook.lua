-- OpenMap Flight Master: borrow OpenMap's own flight master icons while a flight master is open.
--
-- OpenMap's flight pins (Map/Flights.lua) are buttons carrying pin.node (the taxi node ID), pin.ring,
-- pin.shadow and pin.Icon, and OpenMap calls pin:OnClick() on a plain left-click (WorldMap.lua,
-- OnPinMouseUp). So we swap OnClick/OnEnter/OnLeave on those pins while the taxi map is open, and
-- put OpenMap's own back when it closes. Nothing of OpenMap's code is replaced.
local ADDON, ns = ...

local H = { pins = {}, byNode = {} }
ns.Hook = H

local route = { lines = {} }
local CURRENT_COLOR = { 1, 0.22, 0.18 }

local function IsFlightPin(f)
    return type(f.node) == "number" and f.ring and f.shadow and f.Icon and f.OnClick ~= nil
end

local function Walk(frame, out, depth)
    if depth > 8 then return end
    for _, child in ipairs({ frame:GetChildren() }) do
        if IsFlightPin(child) then
            out[#out + 1] = child
        else
            Walk(child, out, depth + 1)
        end
    end
end

local function Find()
    local first = H.pins[1]
    if first and type(first.node) == "number" and first.ring then return H.pins end
    wipe(H.pins)
    local root = WorldMapFrame.ScrollContainer or WorldMapFrame
    Walk(root, H.pins, 0)
    return H.pins
end

-- Names for every flight master on both continents, for pins this flight master doesn't list.
local names
local function NameOf(id)
    if not names then
        names = {}
        if C_TaxiMap and C_TaxiMap.GetTaxiNodesForMap then
            for _, mapID in ipairs({ 1414, 1415 }) do
                local ok, list = pcall(C_TaxiMap.GetTaxiNodesForMap, mapID)
                if ok and type(list) == "table" then
                    for _, info in ipairs(list) do
                        if type(info) == "table" and info.nodeID and type(info.name) == "string" then
                            names[info.nodeID] = info.name
                        end
                    end
                end
            end
        end
    end
    return names[id]
end

-- Our scanned taxi node for each OpenMap pin: by node ID, else the closest one by position.
local function Match(pins)
    local OM = ns.OM()
    local byId = {}
    for _, n in ipairs(ns.Nodes.list) do
        if n.id then byId[n.id] = n end
        if not n.u and OM and OM.WorldFromMap then n.u, n.v = OM.WorldFromMap(n.mapID, n.x, n.y) end
    end
    wipe(H.byNode)
    local matched = 0
    for _, pin in ipairs(pins) do
        local node = byId[pin.node]
        if not node and pin.u then
            local best, bd
            for _, n in ipairs(ns.Nodes.list) do
                if n.u then
                    local d = (n.u - pin.u) ^ 2 + (n.v - pin.v) ^ 2
                    if not bd or d < bd then best, bd = n, d end
                end
            end
            if bd and bd < 0.0001 then node = best end
        end
        pin.omfmNode = node
        if node then
            H.byNode[node] = pin
            matched = matched + 1
        end
    end
    return matched
end

local function PinFor(node) return H.byNode[node] end

-- OpenMap greys out flight masters this character hasn't learned; read before we restyle them.
local function Learned(pin)
    return not (pin.omfm and pin.omfm.desat)
end

local function OnClick(pin)
    if pin.omfmNode then ns.UI.Fly(pin.omfmNode, IsShiftKeyDown()) end
end

local function Enter(pin)
    local node = pin.omfmNode
    if node then
        ns.UI.DrawRoute(route, node, PinFor, 3)
        ns.UI.Tooltip(pin, node, Learned(pin))
    else
        GameTooltip:SetOwner(pin, "ANCHOR_RIGHT")
        GameTooltip:AddLine(NameOf(pin.node) or "Flight master", 1, 0.82, 0)
        GameTooltip:AddLine(ns.UI.WhyNot(nil, Learned(pin)))
        GameTooltip:Show()
    end
end

local function OnEnter(pin)
    ns.UI.Try("tooltip", Enter, pin)
end

local function OnLeave(pin)
    ns.UI.ClearRoute(route)
    if GameTooltip:IsOwned(pin) then GameTooltip:Hide() end
end

-- current: OpenMap's icon in red; flyable: as OpenMap draws it; the rest greyed
local function ApplyLook(pin)
    local node = pin.omfmNode
    pin.ring:Hide()
    if node and node.kind == "CURRENT" then
        pin.Icon:SetDesaturated(true)
        pin.Icon:SetVertexColor(unpack(CURRENT_COLOR))
        pin.Icon:SetAlpha(1)
    elseif node and node.kind == "REACHABLE" then
        pin.Icon:SetDesaturated(false)
        pin.Icon:SetVertexColor(1, 1, 1)
        pin.Icon:SetAlpha(1)
    else
        pin.Icon:SetDesaturated(true)
        pin.Icon:SetVertexColor(1, 1, 1)
        pin.Icon:SetAlpha(0.6)
    end
end

local function Override(pin)
    if not pin.omfm then
        pin.omfm = {
            OnClick = pin.OnClick,
            OnEnter = pin:GetScript("OnEnter"),
            OnLeave = pin:GetScript("OnLeave"),
            desat = pin.Icon:IsDesaturated(),
            alpha = pin.Icon:GetAlpha(),
            color = { pin.Icon:GetVertexColor() },
            ring = pin.ring:IsShown(),
        }
    end
    pin.OnClick = OnClick
    pin:SetScript("OnEnter", OnEnter)
    pin:SetScript("OnLeave", OnLeave)
    ApplyLook(pin)
end

local function Restore(pin)
    local o = pin.omfm
    if not o then return end
    pin.OnClick = o.OnClick
    pin:SetScript("OnEnter", o.OnEnter)
    pin:SetScript("OnLeave", o.OnLeave)
    pin.Icon:SetDesaturated(o.desat)
    pin.Icon:SetAlpha(o.alpha)
    pin.Icon:SetVertexColor(unpack(o.color))
    pin.ring:SetShown(o.ring)
    pin.omfm, pin.omfmNode = nil, nil
end

-- OpenMap restyles its icons when the map shows and when flight points change; style ours again after.
function H.Reapply()
    if not H.attached then return end
    for _, pin in ipairs(H.pins) do
        if pin.omfm then ApplyLook(pin) end
    end
end

local function EnsureRouteLayer()
    local pin = H.pins[1]
    -- pin -> cell -> flight set frame -> OpenMap's pin root (on the map view, clipped to it)
    local setFrame = pin and pin:GetParent() and pin:GetParent():GetParent()
    local pinRoot = setFrame and setFrame:GetParent()
    if not pinRoot then return end
    if not route.layer then
        route.layer = CreateFrame("Frame", nil, pinRoot)
    elseif route.layer:GetParent() ~= pinRoot then
        route.layer:SetParent(pinRoot)
    end
    route.layer:SetAllPoints(pinRoot)
    route.layer:SetFrameLevel(pinRoot:GetFrameLevel() + 1) -- under the flight icons
    route.layer:Show()
end

-- Calls done(true) once OpenMap's icons are taken over, or done(false) to fall back to our own.
-- OpenMap builds its icons when the map first opens, so give it a moment.
function H.Attach(done, tries)
    tries = tries or 0
    if not ns.state.active then return end
    if not ns.db.useOpenMapIcons then return done(false) end
    local pins = Find()
    if #pins == 0 then
        if tries < 15 then
            C_Timer.After(0.1, function() H.Attach(done, tries + 1) end)
        else
            H.lastMatched = 0
            done(false)
        end
        return
    end
    H.lastMatched = Match(pins)
    if H.lastMatched == 0 then return done(false) end
    for _, pin in ipairs(pins) do Override(pin) end
    EnsureRouteLayer()
    H.attached = true
    C_Timer.After(0.2, H.Reapply)
    done(true)
end

function H.Detach()
    ns.UI.ClearRoute(route)
    if route.layer then route.layer:Hide() end
    for _, pin in ipairs(H.pins) do Restore(pin) end
    wipe(H.byNode)
    H.attached = false
end

function H.Status()
    return format("openmap icons: %d found, %d matched to this flight master, attached=%s",
        #H.pins, H.lastMatched or 0, tostring(H.attached or false))
end
