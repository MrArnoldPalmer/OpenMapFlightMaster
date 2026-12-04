# OpenMap Flight Master: design notes

Goal: at a flight master, show the full OpenMap world map (Questie and every other overlay included) in place of the standard taxi map, with flight points you can click to fly, optionally behind a confirm that shows cost, stops and time.

## Findings

- `OpenMapAPI.HoldWindow(owner, on)` exists from OpenMap API version 6 (v0.8.16). Feature-detected.
- Public API used: `IsStitched`, `WorldFromMap`, `MapFromWorld`, `CanvasFromWorldPos`, `ShowWorld`, callbacks `OpenMap_ViewChanged` / `OpenMap_StitchedChanged`.
- OpenMap's flight icons (`Map/Flights.lua`) are private, but each is a Button with `pin.node` = taxi node ID (FlightData keys are the game's node IDs), plus `pin.ring`, `pin.shadow`, `pin.Icon`. OpenMap dispatches a plain left-click as `pin:OnClick()` (`Map/WorldMap.lua` OnPinMouseUp), looked up at click time.
- Those icons live on OpenMap's pin root on the map view, at levels up to ScrollContainer+9000. In v0.1 our own canvas layer (level ~3083) sat under them, so clicks never reached it.
- OpenMap's flight icons only show from zoom 2.5 (`S.PinSet("flight", 2.5, 2)`), so the map opens at zoom 3.
- OpenMap saves measured leg times at `OpenMapDB.worldmap.flightTimes["From|To"]` (taxi node names).
- WoW Forever has secret values (`issecretvalue`), so values read from the game are checked before comparing.
- Prior art: "OpenMap Flightmap | Forever" draws its own map engine, so no Questie or the rest of OpenMap. That is the gap this addon fills.

## Architecture

- **Core.lua**: settings, events, slash commands. Hooks `TaxiFrame` OnShow to make it invisible immediately (alpha 0, tiny scale, no mouse; never hidden, since hiding it calls `CloseTaxiMap()`). On `TAXIMAP_OPENED` polls each frame for up to ~0.5s until TaxiFrame is shown with nodes, then opens the world map. Records why it did or didn't take over (`/omfm status` "last open"). "Standard flight map" button returns to Blizzard's map for that visit.
- **Nodes.lua**: taxi slots joined with `C_TaxiMap.GetAllTaxiNodes` for node IDs and positions; route legs from `TaxiGetNodeSlot` or `TaxiGetSrcX/DestX`.
- **Hook.lua** (default): walks the map's frames for OpenMap's flight icons, matches each to a taxi slot by node ID (position fallback), and while the flight master is open swaps their `OnClick` / OnEnter / OnLeave for ours. The current flight master's icon is tinted red, flyable ones keep OpenMap's look, the rest are greyed. Re-applied after OpenMap restyles. Everything is put back on close.
- **Pins.lua** (fallback): our own icons on the canvas at ScrollContainer+9200, used if OpenMap's icons can't be found within 1.5s or `/omfm icons off`.
- **UI.lua**: shared tooltip (cost, stops, time, or why a point isn't flyable), confirm/fly, route lines. Each part is run under `pcall`, and the last error shows in `/omfm status`.
- **Times.lua**: time per trip = our own whole-trip measurement, else sum of OpenMap's measured legs, else straight-line x1.2 at 30 yd/s ("about").

## Tooltip states

- Current flight master: "You are here".
- Flyable: cost, stops, time, click hint.
- Taxi type `DISTANT`, or OpenMap shows it as not learned: "Not discovered yet".
- Otherwise: "No flight path from this flight master".

## In-game test checklist

1. `/reload`, `/omfm debug`, talk to a flight master: OpenMap opens with no flash of the standard map, first time and every time.
2. `/omfm status`: mode=openmap icons, icons found and matched > 0, last error "none".
3. Current flight master's icon is red with no pin above it.
4. Hover a flyable icon: cost, stops, time, and gold route lines.
5. Click: confirm dialog; Yes flies. Shift-click flies directly.
6. Undiscovered icons say "Not discovered yet"; learned but unconnected ones say "No flight path".
7. Close via Esc, map close button, M: flight master closes; M afterwards shows OpenMap's icons behaving normally.
8. "Standard flight map" button works; next flight master uses OpenMap again.

## Known risks

- `WorldMapFrame:Show()` directly (not `ShowUIPanel`): watch for taint messages.
- Relying on private pin fields (`node`, `ring`, `shadow`, `Icon`, `OnClick`) means an OpenMap update could change them; the fallback icons cover that.

## Roadmap

- Upstream ask: propose an OpenMap API like `OpenMapAPI.SetFlightClickHandler(owner, fn)` or `ShowFlightRoute(from, to)` so we don't rely on private fields and can show OpenMap's real curved routes.
- Optional "click to select, click again to fly" mode; search box.
- Gamepad support (OpenMap on Gamepad / ConsolePort), localization, CurseForge packaging.
