-- OpenMap Flight Master: reads the open flight master's nodes and places them on OpenMap.
local ADDON, ns = ...

local N = { list = {}, bySlot = {} }
ns.Nodes = N

-- The continent uiMapID the taxi nodes are given on.
local function ContinentMapID()
    if type(GetTaxiMapID) == "function" then
        local id = GetTaxiMapID()
        if id and id > 0 then return id end
    end
    local m = C_Map.GetBestMapForUnit("player")
    while m do
        local info = C_Map.GetMapInfo(m)
        if not info then break end
        if info.mapType == Enum.UIMapType.Continent then return m end
        m = info.parentMapID
    end
end

-- Map position -> continent + world yards (used for distance estimates and as a placement fallback).
local function WorldYards(mapID, x, y)
    if not (C_Map.GetWorldPosFromMapPos and CreateVector2D) then return end
    local ok, cont, pos = pcall(C_Map.GetWorldPosFromMapPos, mapID, CreateVector2D(x, y))
    if ok and cont and pos then return cont, pos.x, pos.y end
end

function N.Scan()
    wipe(N.list)
    wipe(N.bySlot)
    N.current, N.currentKey = nil, nil

    local mapID = ContinentMapID()
    N.mapID = mapID

    -- Prefer C_TaxiMap: it gives real node IDs and positions on a uiMap.
    local info = {}
    if mapID and C_TaxiMap and C_TaxiMap.GetAllTaxiNodes then
        local ok, nodes = pcall(C_TaxiMap.GetAllTaxiNodes, mapID)
        if ok and type(nodes) == "table" then
            for _, n in ipairs(nodes) do
                if n.slotIndex then info[n.slotIndex] = n end
            end
        end
    end

    for slot = 1, NumTaxiNodes() do
        local kind = TaxiNodeGetType(slot)
        if kind and kind ~= "NONE" then
            local ci = info[slot]
            local tx, ty = TaxiNodePosition(slot)
            local x, y
            if ci and ci.position then
                x, y = ci.position.x, ci.position.y
            else
                x, y = tx, ty -- fallback: taxi map texture coords, close to the continent map
            end
            if x and y and mapID then
                local node = {
                    slot = slot,
                    name = TaxiNodeName(slot),
                    kind = kind,
                    mapID = mapID,
                    x = x, y = y,
                    tx = tx, ty = ty,
                    id = ci and ci.nodeID,
                }
                node.key = node.id and tostring(node.id) or node.name
                node.continent, node.wx, node.wy = WorldYards(mapID, x, y)
                N.list[#N.list + 1] = node
                N.bySlot[slot] = node
                if kind == "CURRENT" then
                    N.current, N.currentKey = node, node.key
                end
            end
        end
    end
    ns.Debug(format("scanned %d flight points on map %s", #N.list, tostring(mapID)))
end

-- Where a node sits on the world map canvas, as fractions of the canvas (may be outside 0..1).
function N.CanvasXY(node)
    local OM = ns.OM()
    local host = WorldMapFrame:GetMapID()
    if OM and OM.IsStitched and OM.IsStitched() then
        if OM.WorldFromMap and OM.MapFromWorld and host then
            local u, v = OM.WorldFromMap(node.mapID, node.x, node.y)
            if u then
                local x, y = OM.MapFromWorld(host, u, v)
                if x then return x, y end
            end
        end
        if OM.CanvasFromWorldPos and node.wx then
            local x, y = OM.CanvasFromWorldPos(node.continent, node.wx, node.wy)
            if x then return x, y end
        end
    elseif host == node.mapID then
        return node.x, node.y
    end
end

-- Closest node to a point in taxi map texture coords (for clients without TaxiGetNodeSlot).
function N.Nearest(x, y)
    if not x then return end
    local best, bestD
    for _, n in ipairs(N.list) do
        if n.tx then
            local d = (n.tx - x) ^ 2 + (n.ty - y) ^ 2
            if not bestD or d < bestD then best, bestD = n, d end
        end
    end
    return best
end

-- The legs of the route the game would fly to this slot: { {fromNode, toNode}, ... }
function N.Hops(slot)
    local hops = {}
    local count = GetNumRoutes(slot) or 0
    for h = 1, count do
        local a, b
        if type(TaxiGetNodeSlot) == "function" then
            local sa, sb = TaxiGetNodeSlot(slot, h, true), TaxiGetNodeSlot(slot, h, false)
            a, b = sa and N.bySlot[sa], sb and N.bySlot[sb]
        end
        if not (a and b) and TaxiGetSrcX then
            a = N.Nearest(TaxiGetSrcX(slot, h), TaxiGetSrcY(slot, h))
            b = N.Nearest(TaxiGetDestX(slot, h), TaxiGetDestY(slot, h))
        end
        if a and b then hops[#hops + 1] = { a, b } end
    end
    return hops
end
