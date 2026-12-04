# OpenMap Flight Master

A World of Warcraft: Forever addon that uses your full [OpenMap](https://github.com/openmap-world/openmap) world map at flight masters, in place of the standard flight map. Everything OpenMap shows stays on the map, including Questie quest markers and other overlays. Click a flight point to fly there.

## Features

- Opens OpenMap when you talk to a flight master, centered on where you are.
- Uses OpenMap's own flight master icons. The one you're standing at turns red, ones you can fly to stay in color, and the rest are greyed out.
- Hovering a destination shows the cost, the number of stops and the flight time, and draws the route's legs on the map.
- Clicking asks you to confirm before flying. Shift-click flies straight away.
- Tooltips tell apart flight points you haven't discovered yet from ones with no flight path from here.
- Flight times come from your own measured flights, then from OpenMap's measured legs, and otherwise from an estimate marked "about".
- A "Standard flight map" button switches back to Blizzard's flight map for that visit.
- Closing the map (Esc, its close button or M) closes the flight master too, and the map goes back to normal afterwards.

## Requirements

- WoW Forever (interface 16001)
- OpenMap (0.8.16 or later recommended, for the optional docked layout)
- Questie is optional. To see quest markers in every zone, turn on OpenMap's "Quests from every zone" setting.

## Install

Copy this folder into `_forever_/Interface/AddOns/` so the path is `_forever_/Interface/AddOns/OpenMapFlightMaster/OpenMapFlightMaster.toc`, then restart the game. For development you can clone the repository straight into that spot:

```
cd "<WoW folder>/_forever_/Interface/AddOns"
git clone https://github.com/MrArnoldPalmer/OpenMapFlightMaster.git
```

After that, `/reload` picks up code changes.

## Commands

| Command | What it does |
| --- | --- |
| `/omfm on` or `off` | Use OpenMap at flight masters |
| `/omfm confirm [on\|off]` | Ask before flying (Shift-click always skips) |
| `/omfm icons [on\|off]` | Use OpenMap's own flight icons, or draw our own |
| `/omfm center [on\|off]` | Center the map on your flight master when it opens |
| `/omfm zoom <n>` | Zoom used when centering (1 is the whole world) |
| `/omfm layout openmap\|dock` | Leave the map where OpenMap puts it, or dock it with OpenMap's `HoldWindow` |
| `/omfm size <w> <h>` | Size of the docked map |
| `/omfm status` | Diagnostics, including the last error |
| `/omfm log` | The recent steps at flight masters, for troubleshooting |
| `/omfm debug` | Print debug messages |
| `/omfm forget` | Clear measured flight times |

## How it works

The standard flight window is made invisible but kept open, because closing it ends the conversation with the flight master. The world map is shown with OpenMap on it. OpenMap's flight icons are ordinary buttons that carry the game's taxi node ID, and OpenMap calls each icon's `OnClick` field on a left click. While the flight master is open, the addon swaps that handler (and the hover handlers) on those icons for its own, and puts OpenMap's back when you leave. If OpenMap's icons can't be found, the addon draws its own icons instead.

Because this relies on details inside OpenMap rather than its public API, a future OpenMap update could change them. The fallback icons cover that case. See [docs/plan.md](docs/plan.md) for the design notes and roadmap.

## Contributing and releases

Changes go through pull requests into `main`, which is protected: a pull request needs the Lua checks to pass and a title that follows [Conventional Commits](https://www.conventionalcommits.org/), because pull requests are squash merged and the title becomes the commit on `main`. For example:

- `feat: add a search box for flight points` (a new feature, bumps the minor version)
- `fix: keep the current flight master red after a refresh` (a bug fix, bumps the patch version)
- `docs:`, `chore:`, `ci:`, `refactor:` and the like don't trigger a release on their own

Releases are automated with [release-please](https://github.com/googleapis/release-please). After each merge it opens or updates a release pull request that bumps the version in `OpenMapFlightMaster.toc` and adds the new entries to `CHANGELOG.md`. Merging that pull request tags `vX.Y.Z`, publishes a GitHub release with the packaged zip, and CurseForge's packager publishes the same version there from the tag.

Don't edit the `## Version:` line by hand. release-please owns it.

## License

MIT, see [LICENSE](LICENSE).
