# Novrin Floor Plan for Mac: first version

Draws rooms, walls, doors, windows and furniture to scale, for people who are not experts.

**It is for planning only.** Measures must be checked on site. Load-bearing walls, building permits and electrical work need qualified people. The app says so in its window, on every printed page and in the README.

## Measures

- Everything is kept in **millimetres**, x to the right, y down, rounded to a grid of 0.001 mm. So two walls either meet exactly or they do not. A plan reaches at most 500 m from its origin.
- Shown and typed in metres, centimetres, millimetres, or feet and inches. A bare number has the unit of the plan (in feet and inches: feet). `3.5 m`, `350 cm`, `12' 6 1/2"`, `6"` work everywhere.
- Lengths are shown to the millimetre, or to 1/16 inch; areas to 0.01 m² or 0.1 ft². Shown values are rounded to the nearest; sums are made from the full numbers.
- A comma or a point followed by exactly three digits has two readings (`1,500`). It is taken as a decimal sign only when it is the decimal sign of this Mac; otherwise it is refused.

## Walls

A wall is a straight line from `a` to `b`, its middle line, with a thickness and, if it is not the one of the floor, a height.

**What touches is joined.** There are no separate joints in the file: two ends at the same point are a corner; an end on the middle line of another wall (0.5 mm tolerance) is a T-piece.

**Corners.** At each point the walls are sorted by direction. Between two neighbours the facing sides are cut where they meet (mitre). When that point is further than three times the thicker wall, or more than half a wall's length back, or the walls are nearly parallel (under about 1°) with different thickness, both walls end square and the outer gap is filled with a triangle. A wall that ends on another one runs to that one's middle line, so nothing can leak between them. The outline of a wall is always a simple shape: its two long sides each keep their direction and the ends never pass the middle.

**The body of the walls** is the union of all wall outlines, corner triangles and columns.

**Moving.**
- A wall whose ends touch others moves only across itself. Walls that go on in a straight line move with it. The walls at its ends keep their direction and get longer or shorter; walls that end on it follow. When three or more directions meet, the corner simply moves along.
- A change that would turn a wall around, make it shorter than 10 mm, or reach the place of a door is refused; while dragging, the wall stops there. A door is never pushed along silently.
- The length of a side is what one can measure there, from corner to corner, also when the side goes on in the next wall of the same line.
- The Room tool gives exactly the typed inside. Where a side goes on from an existing wall, the new piece is as thick as that wall. An existing face less than 1 mm from the typed line is used as it is.
- Typing a length moves the wall at the chosen end, with its neighbours, so a rectangle stays one.
- Doors and windows keep their place in the room when an end of their wall moves; when the wall turns around one end, they keep their distance from that end. Electrical points on a face of the wall go along. Furniture stays.

## Rooms

**What is a room:** each closed area between walls and columns. Not a room, but reported by the checks: gaps under 0.05 m², or narrower than about 50 mm (2 × area ÷ outline, the width of a long slit).

**What is measured:**
- **Floor area:** everything between the faces of the walls, as they are drawn. Free columns, walls that stand in the room, and rooms inside the room are taken off. A round column counts as a shape with 48 corners, at most 0.3 % smaller than the circle. The floor inside door openings and window niches is not counted. Furniture, stairs and sloping ceilings are not taken off.
- **Outline length:** along all faces that bound the room, also around columns and walls that stand in it. Doors are not taken off.
- An opening without a door does not join two rooms. To have one room, leave the wall out.
- These are not the rules of any country for living space.

**How:** exact whole numbers in units of 0.001 mm.
1. All outlines become directed edges. Edges that cross, touch or lie on each other are split there; a crossing is rounded to the grid, and an edge that passes through the grid cell of such a point is bent through it. This is repeated until nothing crosses any more. Directions are compared with exact 64-bit whole numbers.
2. Faces are traced around their edges; each knows how many outlines cover it. Covered by none and closed: a room or a gap. Islands are matched to the face around them.
3. Edges between two solid faces are dropped, so the walls are drawn as one body.

Rounding moves a line by at most 0.001 mm for each repetition: for a 10 m wall that is about 10 mm², a ten-thousandth of what is shown. More than 60,000 crossings, more than 100 million comparisons, or no end after 40 repetitions, gives no rooms and says so; it never gives wrong ones.

**Names.** A name, colour and pattern belong to a point inside the room. When a whole plan is taken over (go back to how it was opened, read the file again), these points alone decide. After each change the rooms before and after are compared by how much they cover each other, and the names follow. When two rooms become one, the larger keeps its name; the other name sleeps in the file and comes back when its room does. A new room is called “Room 1” and so on.

**Worked by hand (used by the tests):**
1. Middle lines 4,200 × 3,200, walls 200: inside 4,000 × 3,000, area 12.00 m², outline 14.00 m.
2. The same with a wall of 100 from the middle of the long side to the other: two rooms of 1,950 × 3,000 = 5.85 m².
3. L-shape, middle lines 6,200 × 5,200 without a corner of 3,000 × 2,000, walls 200: inside 6,000 × 5,000 − 3,000 × 2,000 = 24 m², outline 22 m.
4. Right-angled triangle with middle lines 3 : 4 : 5 metres and walls 200. The radius of its inner circle is 1,000; each wall moves inwards by 100, so the inside is the same triangle × 0.9: 6 m² × 0.81 = 4.86 m², outline 10.8 m.
5. A free column 300 × 300 in room 1: 11.91 m², outline 15.20 m.

**Second method in the tests:** the plan is cut into strips between all heights where anything begins, ends or crosses; in each strip the free lengths are added up. It shares no code with the first. For random plans in a closed outer wall, all rooms and gaps together must be exactly the inside less the walls. A third, rough one floods a fine raster and compares each room.

## Doors, windows, openings

Each belongs to a wall, with the distance of its middle from `a`, width, height, and for windows the height of the sill. The width is that of the hole in the wall. Doors: one leaf, two leaves, sliding; hinge at the start or the end; side of the swing. They lie inside the length of the wall; two on each other are found by the checks.

## Things

Furniture, kitchen, bathroom, stairs, columns, plants: kind, middle, angle, width, depth, height, height above the floor, mirrored or not, name, colour. The drawings are the app's own; the sizes are usual ones and can all be changed. Columns are part of the body of the walls. **Things shaped like an L (corner sofa, L-stairs) count with that shape in the checks, not with the box around them. **Electrical points** are a layer of their own that can be hidden; they are symbols of a fixed size, not circuits.

**Texts** have their letter height in millimetres of the building.

**Dimensions** hold on to corners of walls (the visible ones, or the middle), edges of doors and windows, corners of things, or free points, and always show the real distance. They go when what they hold on to is deleted, and the app says so.

## Floors, underlay

Each floor has a name and a wall height. The floor below can be shown faintly. The slab between floors is taken as 250 mm in the 3D view only.

**Underlay:** one picture (or the first page of a PDF) for each floor. It is drawn anew into a JPEG of at most 4,096 pixels and kept in the plan, without place or camera data. Click two points and type the real distance: the scale follows from it.

## Checks

Only of the drawing, and an empty list says “Nothing found by these checks”, never “all right”.

| Finding | Kind |
|---|---|
| A door hits a thing (the space it swings through, 5 mm tolerance in all; not things under 20 mm high or above the door) | mistake |
| A door hits another door, or a wall | mistake |
| A thing is in a wall (more than 5 mm) | mistake |
| A room has no door or opening | mistake |
| Two doors or windows on each other; one lies across a wall that ends there | mistake |
| A wall ends less than 100 mm before another wall, also in the same line | mistake |
| Two walls lie on each other | look |
| A small gap between walls | look |
| Rooms could not be found | mistake |

## Paper and export

- **Print and PDF:** true to scale, 1:20 to 1:500 and ¼″ or ⅛″ to a foot, on A4, A3, US Letter or US Tabloid, at most 60 pages. A plan that is larger than the paper goes over several pages that overlap by 10 mm, with their place in the grid; nothing is cut silently. Every page has the title block, the caution, and a **check line** of 100 mm (4 inches on US paper). Printing never scales.
- **Picture:** PNG of the floor with the caution on it. **DXF:** the floor in millimetres, y up, text format R12, with layers for walls, doors, windows, things, electric, rooms, dimensions, texts. Dimensions are lines and texts there. Colours and patterns are left out.
- **Room list:** CSV with floor, name, area, outline length, in fixed units named in the heading. UTF-8 with mark; semicolon and decimal comma where the Mac uses a comma; a text that begins like a formula gets an apostrophe in front.

## 3D view

Made from the plan with SceneKit: walls with their real holes, floors, simple shapes for the things. Turn around it, or walk at eye height (1.6 m). One can walk through walls. Rooms have a flat ceiling while walking and none from outside. For a feeling of space only.

## File

`.nfloor`, UTF-8 JSON, one line for each object.

```json
{
  "format": "novrin-floor-plan",
  "version": 1,
  "unit": "m",
  "titleBlock": {"title": "Holiday flat", "date": "2026-12-29"},
  "floors": [
    {
      "id": 1, "name": "Ground floor", "height": 2500,
      "walls": [
        {"id": 2, "a": [0, 0], "b": [4200, 0], "thickness": 200}
      ],
      "openings": [
        {"id": 6, "wall": 2, "kind": "door", "at": 1000, "width": 885, "height": 2010, "hinge": "start", "side": 1}
      ],
      "things": [
        {"id": 7, "kind": "bed", "x": 1500, "y": 1300, "angle": 90, "width": 1600, "depth": 2000, "height": 500}
      ],
      "rooms": [
        {"id": 8, "name": "Bedroom", "at": [2100, 1600], "colour": "F2E3C6", "pattern": "planks"}
      ],
      "texts": [], "dimensions": []
    }
  ]
}
```

- Lengths in millimetres, at most three decimals. `angle` in degrees, clockwise as seen. `side`: 1 is on the right when walking from `a` to `b`, −1 on the left.
- `kind` of an opening: `door`, `double`, `sliding`, `opening`, `window`. `sill`: height of the sill. `height` of a wall: only when it is its own.
- `kind` of a thing: the words in `Library.swift`. `z`: height above the floor. `mirrored`: true or absent.
- `rooms`: `at` is a point in the room; `asleep`: the name has no room now.
- `dimensions`: `from`, `to`: `{"at": [x, y]}`, `{"wall": 2, "end": "b", "side": 1}` (side 0: the middle), `{"opening": 6, "end": "a", "side": 1}`, `{"thing": 7, "corner": 0}` (0 to 3 around, 4 the middle); `place`: distance of the line from the points, in the direction to the right; `direction`: `straight`, `horizontal`, `vertical`.
- `underlay`: `image` (JPEG, base64), `pixels` (width, height), `x`, `y` of its upper left corner, `scale` in millimetres for a pixel, `angle`, `opacity`, `hidden`.
- What is left out has its usual value.

**Reading is strict.** A higher version, an unknown word, a wrong value, a reference to nothing: the file is not opened and not touched, and the message says what and where. Limits: 64 MB, 20 floors, 2,000 walls, 4,000 openings, 10,000 things, 2,000 texts and as many dimensions and rooms in all, 300 characters for a name and 2,000 for a text, 40 MB of pictures. The size of a picture is read before the picture itself is opened.

## Keeping work safe

1. Saving writes a new hidden file, flushes it to the disk, reads it back, and swaps the two in one step.
2. The old file is compared with what the app last read or wrote. If something else changed it, nothing is saved over it until the user chooses.
3. Two seconds after a change, at the latest five after the first one, the plan is first kept in the app's own folder and then saved in its file. The two work on separate queues: a server that does not answer cannot hold up the copy. The copy goes when the file is safely written.
4. Closing and quitting save first. When the file does not answer within 10 seconds the app says so and stays open.
5. Undo for every change, 200 steps.
6. A field gives its value with every key press that makes sense, so nothing typed can get lost.

## Parts of the program

`FloorCore` (no window, tested) and `NovrinFloorPlan` (the app, on NovrinKit and NovrinUI).

| In Core | Does |
|---|---|
| `Model`, `Validity` | plain values and the one test that must always hold |
| `Arrange` | exact edges, faces and islands |
| `Shape`, `Rooms` | outlines of walls, their body, rooms and names |
| `Edits`, `Moves`, `Snap` | changes; moving walls; where the pointer catches |
| `Library`, `Symbols`, `Space` | things, their drawings, their 3D shapes |
| `Checks` | the findings |
| `Lengths` | reading and writing lengths |
| `Painter`, `Paper`, `DXF`, `Lists` | screen, pages, exports |
| `FileFormat`, `Store` | the file, safe saving, recovery |

## Limits aimed for

Smooth with 300 walls and 1,000 things: moving a wall (all rooms found again) and the checks each take under 50 ms in the finished app. Measured on an M1 Max: 11 ms, 15 ms, drawing 22 ms. `SpeedTests` prints the times.

## Later

Curved walls; splitting a wall; drawing along the inside of walls (now: the Room tool and typed inside lengths); lines that divide an open room; roofs, slopes and living space by a country's rules; chains of dimensions by themselves; own symbols; several plans on a sheet; circuits with Novrin Panel; textures in 3D; copying between plans; Intel, Windows, Linux, web.
