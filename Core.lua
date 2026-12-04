-- OpenMap Flight Master: core, settings, open/close of the flight map takeover.
local ADDON, ns = ...

ns.defaults = {
    enabled = true,
    confirm = true,           -- ask before flying (Shift-click always skips)
    useOpenMapIcons = true,   -- take over OpenMap's own flight icons; off = draw our own
    layout = "openmap",       -- "openmap": map stays where OpenMap puts it; "dock": we place it (OpenMapAPI.HoldWindow)
    dockWidth = 1100,
    dockHeight = 760,
    showDistant = true,       -- own icons only: show flight points you can't fly to from here
    center = true,            -- center the map on the current flight master when it opens
    zoom = 3,                 -- OpenMap zoom used when centering (1 = whole world; its flight icons show from 2.5)
    debug = false,
}

ns.state = { active = false, closing = false, shownByUs = false, held = false, taxiOpen = false, mode = "none" }

function ns.Print(...)
    print("|cff4fc3f7OpenMap Flight Master|r:", ...)
end

function ns.Debug(...)
    if ns.db and ns.db.debug then ns.Print("|cff999999[debug]|r", ...) end
end

-- A short trace of what happened at the last few flight masters (/omfm log).
local trace = {}
function ns.Log(msg)
    trace[#trace + 1] = format("%.2f %s", GetTime(), msg)
    if #trace > 40 then table.remove(trace, 1) end
    ns.Debug(msg)
end

-- OpenMap's public API, or nil if it's missing or a major version we don't know.
function ns.OM()
    local OM = _G.OpenMapAPI
    if type(OM) == "table" and OM.major == 1 then return OM end
end

---------------------------------------------------------------------------
-- Hiding the standard taxi window without closing the taxi interaction.
-- TaxiFrame's OnHide calls CloseTaxiMap(), so it must stay "shown".
---------------------------------------------------------------------------
local saved = {}

local function HideTaxiFrame()
    if not TaxiFrame or saved.taxi then return end
    saved.taxi = {
        alpha = TaxiFrame:GetAlpha(),
        scale = TaxiFrame:GetScale(),
        mouse = TaxiFrame:IsMouseEnabled(),
    }
    TaxiFrame:SetAlpha(0)
    TaxiFrame:SetScale(0.01)
    TaxiFrame:EnableMouse(false)
end

local function RestoreTaxiFrame()
    local t = saved.taxi
    if not t or not TaxiFrame then return end
    TaxiFrame:SetScale(t.scale)
    TaxiFrame:SetAlpha(t.alpha)
    TaxiFrame:EnableMouse(t.mouse)
    saved.taxi = nil
end

local function WantTakeover()
    return ns.db and ns.db.enabled and not InCombatLockdown() and ns.OM() ~= nil
        and not ns.state.suppressed
end

-- Hide the standard flight map the moment it shows, so it never flashes up.
local taxiHooked = false
local function HookTaxiFrame()
    if taxiHooked or not TaxiFrame then return end
    taxiHooked = true
    TaxiFrame:HookScript("OnShow", function()
        local want = WantTakeover()
        ns.Log("taxi window shown, takeover=" .. tostring(want))
        if want then HideTaxiFrame() end
    end)
end

---------------------------------------------------------------------------
-- Optional docking (layout = "dock")
---------------------------------------------------------------------------
local function ApplyDock()
    local pts = {}
    for i = 1, WorldMapFrame:GetNumPoints() do pts[i] = { WorldMapFrame:GetPoint(i) } end
    saved.dock = { points = pts, w = WorldMapFrame:GetWidth(), h = WorldMapFrame:GetHeight() }
    WorldMapFrame:ClearAllPoints()
    WorldMapFrame:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
    WorldMapFrame:SetSize(ns.db.dockWidth, ns.db.dockHeight)
end

local function RestoreDock()
    local d = saved.dock
    saved.dock = nil
    if not d or #d.points == 0 then return end
    WorldMapFrame:ClearAllPoints()
    for _, p in ipairs(d.points) do WorldMapFrame:SetPoint(unpack(p)) end
    WorldMapFrame:SetSize(d.w, d.h)
end

---------------------------------------------------------------------------
-- Centering on the current flight master once the stitched map is ready
---------------------------------------------------------------------------
function ns.CenterOnCurrent(tries)
    tries = tries or 0
    local OM, cur = ns.OM(), ns.Nodes.current
    if not (ns.state.active and OM and cur and OM.ShowWorld and OM.WorldFromMap) then return end
    if not (OM.IsStitched and OM.IsStitched()) then
        if tries < 10 then C_Timer.After(0.1, function() ns.CenterOnCurrent(tries + 1) end) end
        return
    end
    local u, v = OM.WorldFromMap(cur.mapID, cur.x, cur.y)
    if u then OM.ShowWorld(u, v, ns.db.zoom) end
end

---------------------------------------------------------------------------
-- "Standard flight map" button
---------------------------------------------------------------------------
local switchButton
local function SwitchButton()
    if switchButton then return switchButton end
    local b = CreateFrame("Button", nil, WorldMapFrame, "UIPanelButtonTemplate")
    b:SetText("Standard flight map")
    b:SetSize(150, 22)
    b:SetPoint("BOTTOMLEFT", WorldMapFrame.ScrollContainer or WorldMapFrame, "BOTTOMLEFT", 8, 8)
    local base = (WorldMapFrame.ScrollContainer or WorldMapFrame):GetFrameLevel()
    b:SetFrameLevel(math.min(base + 9500, 9900))
    b:SetScript("OnClick", function()
        ns.state.suppressed = true      -- stay on the standard map until the next flight master
        ns.Close()
    end)
    b:Hide()
    switchButton = b
    return b
end

---------------------------------------------------------------------------
-- Open / close
---------------------------------------------------------------------------
-- Shows the world map ourselves (ShowUIPanel would close the flight master's window). The first
-- time in a session the game's window manager hasn't placed the map yet, so it has no size, and
-- Blizzard's zoom code then tries a scale of 0 ("Scale must be > 0"). So anchor it first if it has
-- no place. Returns false (and the error) if showing it failed, with the map hidden again.
local function ShowMap()
    local points, left, width = WorldMapFrame:GetNumPoints(), WorldMapFrame:GetLeft(), WorldMapFrame:GetWidth() or 0
    ns.Log(format("showing map: points=%d left=%s width=%.0f", points, tostring(left and math.floor(left)), width))
    if points == 0 or not left then
        ns.Log("map had no place on screen yet; anchoring it to the middle first")
        WorldMapFrame:ClearAllPoints()
        WorldMapFrame:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
    end
    local ok, err = pcall(WorldMapFrame.Show, WorldMapFrame)
    if ok then return true end
    ns.Log("showing the map failed: " .. tostring(err))
    local st = ns.state
    st.closing = true                -- (not the player closing it)
    pcall(WorldMapFrame.Hide, WorldMapFrame)
    st.closing = false
    return false, err
end

local mapHooked = false
local function HookWorldMap()
    if mapHooked or not WorldMapFrame then return end
    mapHooked = true
    -- Closing the world map while it's acting as the flight map closes the flight master too.
    -- Except right after we opened it: the map can be hidden by its own layout code the first
    -- time it shows in a session, so then it's shown again instead (once).
    WorldMapFrame:HookScript("OnHide", function()
        local st = ns.state
        if not st.active or st.closing then return end
        if st.openedAt and GetTime() - st.openedAt < 1.5 and not st.reshown and st.taxiOpen then
            st.reshown = true
            ns.Log("map hid itself right after opening; showing it again")
            C_Timer.After(0, function()
                if st.active and st.taxiOpen and not WorldMapFrame:IsShown() and not InCombatLockdown() then
                    ShowMap()
                end
            end)
            return
        end
        ns.Log("map closed by the player; closing the flight master")
        ns.Close()
        CloseTaxiMap()
    end)
end

local function Bail(reason)
    ns.state.lastOpen = reason
    ns.Log("not taking over: " .. reason)
    RestoreTaxiFrame()
end

-- Something went wrong: put the standard flight map back so the player is never left with nothing.
local function GiveUp(reason)
    ns.Log("giving up: " .. reason)
    ns.state.lastOpen = "gave up: " .. reason
    if ns.UI then ns.UI.lastError = reason end
    ns.state.suppressed = true
    ns.Close()
    RestoreTaxiFrame()
    ns.Print("couldn't open OpenMap here, so the standard flight map is shown. /omfm log has the details.")
end

-- If the map still isn't up a moment after opening, try once more, then fall back.
local function Watchdog(attempt)
    local st = ns.state
    if not (st.active and st.taxiOpen) then return end
    if WorldMapFrame:IsShown() then return end
    if attempt == 1 and not InCombatLockdown() then
        ns.Log("map not showing after opening; trying again")
        ShowMap()
        C_Timer.After(0.5, function() Watchdog(2) end)
    else
        GiveUp("the world map wouldn't stay open")
    end
end

local function Open()
    local st, db = ns.state, ns.db
    if not db.enabled then return Bail("turned off (/omfm on)") end
    if st.suppressed then return Bail("standard map chosen for this visit") end
    if InCombatLockdown() then return Bail("in combat") end
    local OM = ns.OM()
    if not OM then return Bail("OpenMapAPI not found") end
    if not WorldMapFrame then return Bail("WorldMapFrame not loaded") end

    st.step = "reading flight points"
    ns.Nodes.Scan()
    if #ns.Nodes.list == 0 then return Bail("no flight points found") end

    st.step = "hiding the standard flight map"
    HookWorldMap()
    HideTaxiFrame()
    st.active = true
    st.openedAt, st.reshown = GetTime(), false
    st.shownByUs = not WorldMapFrame:IsShown()
    ns.Log(format("opening: %d flight points, map already shown=%s", #ns.Nodes.list, tostring(not st.shownByUs)))

    st.step = "showing the world map"
    if db.layout == "dock" and type(OM.HoldWindow) == "function" then
        OM.HoldWindow(ADDON, true)
        st.held = true
    end

    if st.shownByUs then
        -- (no SetMapID first: on a map not yet laid out, setting its map resets its zoom while its
        -- size is still 0, the "Scale must be > 0" error. Blizzard's map shows your own zone itself)
        if not ShowMap() then
            -- (one more go next frame, once whatever the failed show set up has settled)
            C_Timer.After(0, function()
                if not (st.active and st.taxiOpen) or WorldMapFrame:IsShown() then return end
                local ok, err = ShowMap()
                if not ok then GiveUp("error while showing the map: " .. tostring(err)) end
            end)
        end
    end
    if st.held then ApplyDock() end

    st.step = "adding the standard map button"
    SwitchButton():Show()
    st.step = "taking over the flight icons"
    st.mode = "waiting"
    ns.Hook.Attach(function(ok)
        if not st.active then return end
        if ok then
            st.mode = "openmap icons"
        else
            st.mode = "own icons"
            ns.Pins.Show()
        end
        st.lastOpen = "opened with " .. st.mode
        ns.Log(st.lastOpen)
    end)
    if db.center then C_Timer.After(0.05, function() ns.CenterOnCurrent() end) end
    C_Timer.After(1, function() Watchdog(1) end)
end

-- Wait (up to ~half a second) for the taxi window and its nodes to be ready, then take over.
function ns.TryOpen(frames)
    frames = frames or 0
    local st = ns.state
    if st.active or not st.taxiOpen then return end
    HookTaxiFrame()
    local ready = TaxiFrame and TaxiFrame:IsShown() and (NumTaxiNodes() or 0) > 0
    if not ready then
        if WantTakeover() and TaxiFrame and TaxiFrame:IsShown() then HideTaxiFrame() end
        if frames < 30 then
            C_Timer.After(0, function() ns.TryOpen(frames + 1) end)
        else
            Bail(TaxiFrame and TaxiFrame:IsShown() and "taxi window had no flight points" or "taxi window never showed")
        end
        return
    end
    ns.Log(format("taxi window ready after %d frames", frames))
    ns.state.step = "starting"
    local ok, err = pcall(Open)
    if not ok then GiveUp("error while " .. tostring(ns.state.step) .. ": " .. tostring(err)) end
end

-- Puts everything back. Does not end the taxi interaction by itself, so it also
-- serves the "Standard flight map" button.
function ns.Close()
    local st = ns.state
    if not st.active then RestoreTaxiFrame() return end
    st.active = false
    st.closing = true

    ns.Hook.Detach()
    ns.Pins.Hide()
    if switchButton then switchButton:Hide() end
    StaticPopup_Hide("OMFM_CONFIRM_FLY")

    if st.shownByUs and WorldMapFrame:IsShown() and not InCombatLockdown() then
        WorldMapFrame:Hide()
    end
    if st.held then
        RestoreDock()
        local OM = ns.OM()
        if OM and type(OM.HoldWindow) == "function" then OM.HoldWindow(ADDON, false) end
        st.held = false
    end
    RestoreTaxiFrame()

    st.shownByUs = false
    st.mode = "none"
    st.closing = false
end

---------------------------------------------------------------------------
-- Confirm dialog
---------------------------------------------------------------------------
StaticPopupDialogs["OMFM_CONFIRM_FLY"] = {
    text = "Fly to %s?\n\n%s",
    button1 = YES,
    button2 = NO,
    OnAccept = function(_, data)
        if data and ns.state.active and TaxiNodeName(data.slot) == data.name then
            TakeTaxiNode(data.slot)
        end
    end,
    timeout = 0,
    whileDead = false,
    hideOnEscape = true,
    preferredIndex = 3,
}

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------
local function Init()
    OpenMapFlightMasterDB = OpenMapFlightMasterDB or {}
    local db = OpenMapFlightMasterDB
    for k, v in pairs(ns.defaults) do
        if db[k] == nil then db[k] = v end
    end
    db.times = db.times or {}
    if db.zoom == 2.5 then db.zoom = 3 end   -- (0.1's default: OpenMap only shows flight icons from 2.5 in)
    ns.db = db
end

local events = CreateFrame("Frame")
events:RegisterEvent("ADDON_LOADED")
events:RegisterEvent("PLAYER_LOGIN")
events:RegisterEvent("TAXIMAP_OPENED")
events:RegisterEvent("TAXIMAP_CLOSED")
events:RegisterEvent("TAXI_NODE_STATUS_CHANGED")
events:SetScript("OnEvent", function(_, event, arg1)
    if event == "TAXI_NODE_STATUS_CHANGED" then
        C_Timer.After(0, ns.Hook.Reapply)   -- (after OpenMap restyles its icons)
        return
    end
    if event == "ADDON_LOADED" then
        if arg1 == ADDON then Init() end
        HookTaxiFrame()   -- (in case the taxi UI is a load-on-demand addon on this client)
    elseif event == "PLAYER_LOGIN" then
        HookTaxiFrame()
    elseif event == "TAXIMAP_OPENED" then
        ns.Log("TAXIMAP_OPENED")
        ns.state.taxiOpen = true
        ns.TryOpen()
    elseif event == "TAXIMAP_CLOSED" then
        ns.Log("TAXIMAP_CLOSED")
        ns.state.taxiOpen = false
        ns.state.suppressed = false
        ns.Close()
    end
end)

---------------------------------------------------------------------------
-- Slash commands
---------------------------------------------------------------------------
local function OnOff(v, current)
    if v == "on" then return true elseif v == "off" then return false end
    return not current
end

local function Status()
    local OM = ns.OM()
    local api = _G.OpenMapAPI
    local db = ns.db
    ns.Print(format("enabled=%s confirm=%s icons=%s layout=%s zoom=%s",
        tostring(db.enabled), tostring(db.confirm), db.useOpenMapIcons and "openmap" or "own", db.layout, tostring(db.zoom)))
    if not api then ns.Print("OpenMapAPI: missing") return end
    ns.Print(format("OpenMapAPI: major=%s version=%s HoldWindow=%s stitched=%s",
        tostring(api.major), tostring(api.version), tostring(type(api.HoldWindow) == "function"),
        tostring(OM and OM.IsStitched and OM.IsStitched())))
    local N = ns.Nodes
    local withId = 0
    for _, n in ipairs(N.list) do if n.id then withId = withId + 1 end end
    ns.Print(format("active=%s mode=%s taxiMap=%s nodes=%d (%d with ids) current=%s",
        tostring(ns.state.active), ns.state.mode, tostring(N.mapID), #N.list, withId, N.current and N.current.name or "none"))
    ns.Print("last open: " .. (ns.state.lastOpen or "not tried yet"))
    ns.Print(ns.Hook.Status())
    ns.Print(ns.Pins.Status())
    ns.Print("last error: " .. (ns.UI.lastError or "none"))
end

SLASH_OPENMAPFLIGHTMASTER1 = "/omfm"
SlashCmdList.OPENMAPFLIGHTMASTER = function(msg)
    local cmd, arg = strsplit(" ", strlower(strtrim(msg or "")), 2)
    local db = ns.db
    if cmd == "on" or cmd == "off" then
        db.enabled = (cmd == "on")
        ns.Print("flight map takeover", db.enabled and "on" or "off")
    elseif cmd == "confirm" then
        db.confirm = OnOff(arg, db.confirm)
        ns.Print("confirm before flying", db.confirm and "on" or "off")
    elseif cmd == "icons" then
        db.useOpenMapIcons = OnOff(arg, db.useOpenMapIcons)
        ns.Print(db.useOpenMapIcons and "using OpenMap's own flight icons" or "using our own flight icons")
    elseif cmd == "distant" then
        db.showDistant = OnOff(arg, db.showDistant)
        ns.Print("show unreachable flight points (own icons)", db.showDistant and "on" or "off")
    elseif cmd == "center" then
        db.center = OnOff(arg, db.center)
        ns.Print("center on flight master", db.center and "on" or "off")
    elseif cmd == "zoom" and tonumber(arg) then
        db.zoom = tonumber(arg)
        ns.Print("zoom set to", db.zoom)
    elseif cmd == "layout" and (arg == "openmap" or arg == "dock") then
        db.layout = arg
        if arg == "dock" and not (_G.OpenMapAPI and _G.OpenMapAPI.HoldWindow) then
            ns.Print("note: your OpenMap has no HoldWindow, so dock behaves like openmap. Update OpenMap to 0.8.16 or later.")
        else
            ns.Print("layout set to", arg)
        end
    elseif cmd == "size" and arg then
        local w, h = strsplit(" ", arg)
        w, h = tonumber(w), tonumber(h)
        if w and h then db.dockWidth, db.dockHeight = w, h ns.Print("dock size", w, h) end
    elseif cmd == "debug" then
        db.debug = OnOff(arg, db.debug)
        ns.Print("debug", db.debug and "on" or "off")
    elseif cmd == "status" then
        Status()
    elseif cmd == "log" then
        ns.Print(#trace == 0 and "log is empty" or "recent steps:")
        for _, line in ipairs(trace) do print("  " .. line) end
    elseif cmd == "forget" then
        wipe(db.times)
        ns.Print("measured flight times cleared")
    else
        ns.Print("commands:")
        print("  /omfm on | off  - use OpenMap at flight masters")
        print("  /omfm confirm [on|off]  - ask before flying (Shift-click skips)")
        print("  /omfm icons [on|off]  - use OpenMap's own flight icons (off: our own)")
        print("  /omfm center [on|off], /omfm zoom <n>  - where the map opens")
        print("  /omfm layout openmap | dock, /omfm size <w> <h>")
        print("  /omfm status, /omfm log, /omfm debug, /omfm forget")
    end
end
