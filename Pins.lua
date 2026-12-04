-- OpenMap Flight Master: our own flight icons, used only when OpenMap's can't be borrowed
-- (OpenMap's flight layer turned off, or /omfm icons off).
local ADDON, ns = ...

local P = { pins = {}, byNode = {} }
ns.Pins = P

local TEX = {
    CURRENT = "Interface\\TaxiFrame\\UI-Taxi-Icon-Yellow",
    REACHABLE = "Interface\\TaxiFrame\\UI-Taxi-Icon-Green",
    DISTANT = "Interface\\TaxiFrame\\UI-Taxi-Icon-Gray",
}
local HIGHLIGHT = "Interface\\TaxiFrame\\UI-Taxi-Icon-Highlight"
local PIN_SIZE = 22   -- on-screen pixels
local LINE_WIDTH = 3

local layer
local route = { lines = {} }

local function CanvasScale()
    local sc = WorldMapFrame.ScrollContainer
    local s = sc and sc.GetCanvasScale and sc:GetCanvasScale() or 1
    if not s or s <= 0 then s = 1 end
    return s
end

local function PinFor(node) return P.byNode[node] end

local function OnEnter(pin)
    if not pin.node then return end
    P.hoverNode = pin.node
    ns.UI.DrawRoute(route, pin.node, PinFor, LINE_WIDTH / CanvasScale())
    ns.UI.Tooltip(pin, pin.node)
end

local function OnLeave(pin)
    P.hoverNode = nil
    ns.UI.ClearRoute(route)
    if GameTooltip:IsOwned(pin) then GameTooltip:Hide() end
end

local function OnClick(pin)
    ns.UI.Fly(pin.node, IsShiftKeyDown())
end

local function NewPin(i)
    local b = CreateFrame("Button", nil, layer)
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetAllPoints()
    b:SetHighlightTexture(HIGHLIGHT, "ADD")
    b:RegisterForClicks("LeftButtonUp")
    b:SetScript("OnEnter", OnEnter)
    b:SetScript("OnLeave", OnLeave)
    b:SetScript("OnClick", OnClick)
    P.pins[i] = b
    return b
end

function P.Layout()
    if not layer then return end
    local canvas = layer:GetParent()
    local w, h = canvas:GetWidth(), canvas:GetHeight()
    local cs = CanvasScale()
    P.lastScale, P.lastMap = cs, WorldMapFrame:GetMapID()
    local size = PIN_SIZE / cs
    wipe(P.byNode)

    local i = 0
    for _, node in ipairs(ns.Nodes.list) do
        if node.kind ~= "DISTANT" or ns.db.showDistant then
            i = i + 1
            local pin = P.pins[i] or NewPin(i)
            pin.node = node
            local x, y = ns.Nodes.CanvasXY(node)
            if x then
                pin:ClearAllPoints()
                pin:SetPoint("CENTER", canvas, "TOPLEFT", x * w, -y * h)
                local s = (node.kind == "DISTANT") and size * 0.7 or size
                pin:SetSize(s, s)
                pin.icon:SetTexture(TEX[node.kind] or TEX.DISTANT)
                pin:Show()
                P.byNode[node] = pin
            else
                pin:Hide()
            end
        end
    end
    for j = i + 1, #P.pins do
        P.pins[j]:Hide()
        P.pins[j].node = nil
    end
    if P.hoverNode then ns.UI.DrawRoute(route, P.hoverNode, PinFor, LINE_WIDTH / cs) end
end

local function OnUpdate()
    if CanvasScale() ~= P.lastScale or WorldMapFrame:GetMapID() ~= P.lastMap then P.Layout() end
end

function P:OnMapEvent()
    if layer and layer:IsShown() then P.Layout() end
end

local function EnsureLayer()
    if layer then return end
    local canvas = WorldMapFrame:GetCanvas()
    layer = CreateFrame("Frame", "OpenMapFlightMasterLayer", canvas)
    layer:SetAllPoints(canvas)
    layer:Hide()
    layer:SetScript("OnUpdate", OnUpdate)
    route.layer = layer
end

local function ApplyLevel()
    -- OpenMap's icons sit up to ~9000 levels over the scroll container; go above them.
    local base = (WorldMapFrame.ScrollContainer or WorldMapFrame):GetFrameLevel()
    layer:SetFrameStrata(WorldMapFrame:GetFrameStrata())
    layer:SetFrameLevel(math.min(base + 9200, 9800))
end

local function RegisterCallbacks()
    if P.registered then return end
    local OM = ns.OM()
    if not (OM and OM.RegisterCallback) then return end
    P.registered = true
    OM.RegisterCallback(P, "OpenMap_ViewChanged", "OnMapEvent")
    OM.RegisterCallback(P, "OpenMap_StitchedChanged", "OnMapEvent")
end

function P.Show()
    EnsureLayer()
    ApplyLevel()
    RegisterCallbacks()
    P.lastScale = nil
    layer:Show()
    P.Layout()
end

function P.Hide()
    P.hoverNode = nil
    ns.UI.ClearRoute(route)
    if layer then layer:Hide() end
end

function P.Status()
    if not layer then return "own icons: not used yet" end
    local shown = 0
    for _, p in ipairs(P.pins) do if p:IsShown() then shown = shown + 1 end end
    return format("own icons: %d shown, layer level %d, canvas scale %.3f", shown, layer:GetFrameLevel(), CanvasScale())
end
