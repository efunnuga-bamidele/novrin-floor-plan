# Novrin Floor Plan

Draw rooms, walls and furniture to scale on the Mac.

> **It is for planning only.** Check all measures on site. Load-bearing walls, building permits and electrical work need qualified people.

- **Walls** by clicking or by typing a length, in metres, centimetres, millimetres, or feet and inches. They join cleanly at corners and T-pieces, and a wall that is moved takes its neighbours along.
- **Rooms** are found by themselves, with name, floor area and outline length, measured between the faces of the walls.
- **Doors, windows and openings** sit in walls and move with them. **Stairs and columns** too.
- **Furniture, kitchen and bathroom** in usual sizes, which you can change. **Sockets, switches and lights** are a layer of their own.
- **Dimensions** that follow, texts, colours and floor patterns, up to 20 floors with the one below shown faintly.
- **An old plan** as a picture or PDF underneath, set to scale by a length you know.
- **3D** to look at and walk around, made from the plan. For a feeling of space, not a photo.
- **Checks in plain words:** a door that hits something, furniture in a wall, a room without a door, walls that do not quite meet.
- **Print and PDF true to scale**, with title block and a check line; picture, DXF, and the room list as CSV.
- **Examples:** one room, small flat, family house, small office. All invented.

## What is measured

- The floor area is what lies between the faces of the walls, as drawn. Free columns are taken off. Furniture, stairs and sloping ceilings are not, and the floor inside door openings is not counted.
- It is **not** the living space by the rules of any country.
- Areas are worked out exactly and rounded only when they are shown. How, and examples worked by hand, are in [docs/design.md](docs/design.md).
- The checks look at the drawing only. An empty list does not mean that a plan is good or allowed.

## Printing

Print at 100 %, without “fit to page”, and measure the check line on the paper: 100 mm, or 4 inches on US paper.

## Your files

- A plan with a file is saved by itself, a few seconds after each change. *Go Back to How It Was Opened* takes that back.
- A plan without a file is kept in the app's own folder and comes back after a crash. A crash loses at most a few seconds.
- A new file is written completely before it takes the place of the old one.
- A file that is damaged, or from a newer version, is not opened and not touched. The app says what is wrong.
- When something else has changed the file, the app asks before it saves over it.

The files end in `.nfloor` and are readable text. The format is in [docs/design.md](docs/design.md).

## Keys

| Key | Does |
|---|---|
| ⌘1 ⌘2 ⌘3 ⌘4 | plan, 3D, rooms, print |
| V R W | select, room, wall |
| D F O | door, window, opening |
| M T | measure, text |
| 3.5 ↩ | while drawing a wall: this long |
| 4 x 3 ↩ | while drawing a room: this size inside |
| Space | turn a thing; open a door the other way |
| ⇧ click | place several |
| ⌥ | do not catch on walls and lines |
| Arrows, with ⇧ | move by 10 mm, by 100 mm |
| ⌘D and ⌫ | duplicate, delete |
| ⌘+ ⌘− ⌘0 | zoom in, zoom out, whole plan |
| ⌘Z and ⇧⌘Z | undo, redo |

## Limits

- Straight walls only. No roofs or slopes. A line that divides an open room is not possible yet.
- With the Wall tool you draw the middle of a wall. For inside measures use the Room tool, or select a wall and type its inside length.
- Undo is forgotten when you close the plan.
- DXF has lines, layers and texts; colours and patterns are left out.
- It has been tried on one Mac with Apple silicon. It has not been tried on Intel, on other Macs, or with a real printer yet, and the download is for Apple silicon only.

## Privacy

It never uses the internet and needs no password. Plans that are not in a file yet stay in `~/Library/Application Support/Novrin Floor Plan`.

## Install

Needs macOS 14 or later and Apple silicon. The app is not signed with a paid Apple account, so macOS blocks it the first time. Try to open it once, then choose **Open Anyway** in System Settings, Privacy & Security.

## Build

- `macos/Sources/FloorCore`: walls, rooms, checks, files and pages, without the window.
- `macos/Sources/NovrinFloorPlan`: the app. It uses `novrin-kit`, which must be in the folder next to this one.

```bash
cd macos && swift test
```

```bash
macos/package.sh
```

The app and the disk image are then in `macos/dist`. The tests work only with invented plans in temporary folders.

For trying things out, in a debug build only:

| Setting | Does |
|---|---|
| `NOVRIN_DATA=<folder>` | keeps unsaved plans there |
| `NOVRIN_DEMO=1` | shows an invented plan in a folder of its own |
| `NOVRIN_SNAPSHOT=<file.png>` | draws the window into a file and quits; the scenes are listed in `Demo.swift`, `NOVRIN_SIZE` is `1400x900` or `smallest`, `NOVRIN_LOOK` is `light` or `dark` |
| `NOVRIN_SELFTEST=<empty folder>` | drives the app with invented plans through its canvas, keys, menu, fields and buttons, and ends with code 0 when all was right. Real mouse clicks are not in it |
