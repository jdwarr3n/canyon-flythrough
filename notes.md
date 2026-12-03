# Canyon flythrough: notes

Prep notes for a live demo in the last COMP 665 class meeting (Thursday, 2026-12-03).
Written 2026-12-01 from a planning conversation in the canvas-tools workspace, and
extended the same evening in this folder. The section "What was built in class" was
added on 2026-12-03, after the demo; the sections before it are the plan as it stood
going in.

## The idea

A student asked about using Claude and Godot to build a visualization demo in class. The
demo: Claude builds the Grand Canyon as 3D terrain in Godot, from the elevation data the
students have already used, and a camera flies through it.

- **Why this one:** the students built digital elevation maps as triangle meshes in
  plotly (Projects 12 and 13) and processed this same data in Practice 5. They see their
  own final project become something that looks like a game, built by prompting.
- **It grows one prompt at a time:** the bare mesh, color by elevation, a sun that moves,
  a river that floods the canyon as a slider rises.
- **Joe wants to do most of the design and build live,** in about one hour, so little is
  planned ahead. These notes hold only what was settled in prep.

Two other ideas were raised and not chosen: orbits in 3D (Project 4) and animated
k-means clustering (Projects 10 and 11).

## The data: `dem/`

All four files are 16-bit TIFFs (whole numbers, one height per sample) that matplotlib
reads with `plt.imread`. Each was read back and checked after it was written.

| File | Size | Heights | What it is |
|---|---|---|---|
| `gc_dem.tiff` | 3000 wide × 2000 tall | 4890 to 27700 | The full canyon: the processed file from Week 5, the same samples Projects 12 and 13 use |
| `gc_dem_region1.tiff` | 500 × 500 | 8370 to 18390 | Region 1 of Project 12: rows 1400 to 1900, columns 1200 to 1700 |
| `gc_dem_region2.tiff` | 500 × 500 | 6200 to 21060 | Region 2 of Project 12: rows 1250 to 1750, columns 1750 to 2250 |
| `ridge.tiff` | 9 × 9 | 0 to 1000 | The ridge function from Project 12, scaled from its -1 to 0 range |

- **Source:** the `comp665-f26` repo, `week5/data/gc_dem_processed.tiff`. Its samples are
  identical to `week12/data/gc_dem.tiff` and `week13/data/gc_dem.tiff`.
- **Test on the small files first.** The ridge is 128 triangles; a region is about half
  a million; the full canyon is about 12 million at full size.
- **The ridge looks the same flipped or rotated,** so it cannot show a terrain drawn
  upside down or mirrored. The regions can.
- **Units, spacing and scale** are in the next section.
- **Left out:** the original 6102 × 3949 file (`week5/data/gc_dem.tiff`, 48 MB). It is in
  a very old TIFF format; the processed file is the one to build from.
- **Also in the course, not copied:** Project 13's close-up, rows 1500 to 1800, columns
  1300 to 1600 of the full file, flipped top to bottom.

## Scale and position: what to build from

Worked out on 2026-12-01 from the USGS original, the Week 5 notebook and the Week 12
plotly page. Joe confirmed the decimetres and the deliberate exaggeration; the rest was
read from the files.

### Where the data comes from

- **The original** is the USGS file `gc_dem` from
  <https://pubs.usgs.gov/ds/121/grand/grand.html> (`geophys/gc_dem.zip`, 23 MB): a
  GeoTIFF of 6102 × 3949 samples, in UTM zone 12N, WGS 84, with heights in metres.
- **The processed file is a crop, not a downsample:** rows 1500 to 3500 and columns 2500
  to 5500 of the original, with every height multiplied by 10
  (`comp665-f26/week5/examples/gc_dem_solution.ipynb`).

### The numbers for `gc_dem.tiff` (3000 × 2000)

| Quantity | Value |
|---|---|
| Ground distance between samples | 30 m, in both directions |
| Height unit | decimetres: divide by 10 for metres |
| Lowest and highest | 4890 and 27700: 489 m and 2770 m |
| Relief | 2281 m |
| Ground covered | 90 km east to west, 60 km north to south |
| UTM eastings (zone 12N) | 304,520 to 394,520 |
| UTM northings | 3,995,630 to 4,055,630 |
| Rough latitude and longitude | 36.1° to 36.6° N, 112.2° to 113.2° W (estimated, not computed exactly) |

- **The 30 m is certain:** the original's world file and its GeoTIFF tags both give it,
  and the crop keeps it.
- **Direction:** row 0 is the north edge and column 0 is the west edge. Rows run south,
  columns run east.
- **The two regions** are crops of this file, so they are also 30 m: each is 15 km × 15 km.

### Vertical exaggeration

| | Width : depth : height |
|---|---|
| True scale | 1.5 : 1.0 : 0.038 |
| Week 12 plotly page | 1.5 : 1.0 : 0.1 |

- **The plotly page stretches the heights about 2.6 times.** Joe exaggerated them on
  purpose to make the canyon more visible.
- **That page** is the 1500 × 1000 canyon: every second sample, so 60 m apart. It is at
  <https://storage.googleapis.com/codeskulptor-viz/week12/3D%20elevaton%20plot%20of%20downsampled%20Grand%20Canyon.html>.
  It is 14.7 MB: 2.8 MB of plotly.js and 11.9 MB of heights written as text, in one
  plotly `surface` trace. The browser builds the triangles.

## The core visualization

What the class hour is for: the full canyon on the desktop, at full resolution, with a
camera that flies like a plane. Decided on 2026-12-01. The scale, axes and shading
method are Claude's proposals that Joe accepted in outline ("I'll trust you"); the
details can change live.

### The terrain

- **Full resolution:** all 3000 × 2000 samples, about 12 million triangles.
- **One Godot unit is one sample, 30 m.** The terrain is 3000 × 2000 units, and a height
  from the file is `value / 300` units at true scale.
- **Axes:** column to +X (east), row to +Z (south), height to +Y. North is then -Z,
  which is Godot's forward direction.
- **Godot cannot read a 16-bit TIFF.** A small Python script turns each TIFF into a
  plain binary file of 16-bit numbers. It can be written and run before class.
- **Built in tiles** of about 250 samples on a side: 12 across and 8 down, 96 tiles of
  about 125,000 triangles, each 7.5 km square. Neighbours share their edge samples so
  there are no gaps.
- **Why tiles:** the canyon appears piece by piece instead of after one long freeze,
  Godot skips tiles that are off screen, and a tile of under 65,536 vertices stores its
  triangle list in half the space.
- **The risk is build time, not drawing.** Making 6 million vertices in GDScript could
  take from several seconds to most of a minute. Not yet measured.
- **Fallback: Region 1 and Region 2.** Each is 500 × 500 samples, 15 km square and about
  half a million triangles, and the students know both from Project 12. If the full
  canyon is too slow to build live, the flythrough runs over the regions instead.

### The camera

- **Flies like a plane:** throttle, pitch, roll and yaw, from the keyboard.

### Shading

- **Colour comes from a shader,** computed on the GPU from each point's height. It is
  not stored in the mesh, so the look can change without rebuilding the triangles.
- **Colour by elevation** through a colormap the students know, such as the `RdBu_r` of
  the Week 5 notebook.
- **One sun, with shadows.** A low sun throws long shadows across the side canyons,
  which is what makes the depth readable. Normals are per vertex.
- **The sun moves** with a slider.

### The flood

- **A water plane that rises with a slider,** starting at the river, near 490 m.

### Order in class

1. One region (500 × 500, 15 km square). It builds in a second or two and shows at once
   if the terrain is mirrored or upside down.
2. The flying camera, over that region.
3. The full canyon in tiles.
4. One prompt at a time: the sun and its shadows, colour by elevation, the moving sun,
   the flood.

- **No dry run.** Joe chose to do the whole build live, including the full canyon: the
  students will probably learn more if it flops. The build time is found out in class,
  and the two regions are the fallback.

## What was built in class

Built live on 2026-12-03 in about an hour, one prompt at a time. Everything here was
run on the laptop; what was only checked in a screenshot is marked.

### The result

- **The full canyon works at full resolution.** 3000 × 2000 samples, 11,990,002
  triangles, in 96 tiles. No fallback to the regions was needed.
- **Build time, measured:** heights loaded in 0.3 s, the river found by 0.9 s, the plane
  flying by 0.9 s, all tiles built after about 7 s. One tile is built per frame, nearest
  the plane first, so you fly while the canyon grows.
- **One region builds in a quarter of a second** (498,002 triangles in about 250 ms).

### What was built, in order

1. **The height files.** `tools/convert_dem.py` writes each TIFF as a `.bin` file: the
   width and height as two 4-byte numbers, then the heights as 2-byte numbers.
2. **Region 1 as one mesh,** plain tan, with a fixed camera.
3. **The flying camera** (`plane.gd`). W/S pitch, A/D roll, Q/E rudder, Up/Down arrows
   throttle, Space to level off, R to restart, Esc to quit. Banking turns the plane.
   There is no gravity and no collision with the ground.
4. **A HUD:** speed, altitude above sea level and compass heading in a panel at the
   bottom. It scales with the window.
5. **A minimap** in the lower right: the elevation picture in blue to red, north up,
   with a green arrow for the plane.
6. **The full canyon in tiles.**
7. **Rock colours from a shader** (`terrain.gdshader`): layers by height, with wavy
   edges, darker on cliffs, dusty on flat ground, and forest on high flat ground.
8. **The river** (`add_river` in `main.gd`, `water.gdshader`): found from the data, then
   drawn as a flat ribbon of water in a channel. The plane now starts over it.

### Decisions made live

- **Speed.** The first start speed was 900 m/s, about Mach 2.6, so a region could be
  crossed in 17 seconds. Joe flew off the map too quickly. It now starts at 300 m/s, a
  little faster than an airliner, with a top speed of 3,000 m/s. A real tour plane flies
  at very roughly 70 m/s (from memory, not looked up), which would take over three
  minutes to cross a region.
- **Throttle on the arrow keys,** changed from Shift and Ctrl. Joe thought the arrows
  felt reversed; a test with simulated key presses showed Up speeds up and Down slows
  down. The likely cause was that the first speed readout was small and hard to read.
- **True scale.** `EXAGGERATION` stayed at 1.0 all hour. The 2.6 of the plotly page is
  one constant away and was not tried.
- **Rock layers were chosen over the course colormap** for the terrain, to look more
  realistic. The colormap is on the minimap. The layer heights in the shader are
  Claude's rough guesses, not looked-up geology.

### How the river is found

The notes above call computing the river's course "a project of its own". It took
three tries.

- **What works:** start at the lowest sample on the edge of the map, where the river
  leaves. Let imaginary water rise from there, always spreading next to the lowest
  ground it touches. It creeps up the river bed before anything else. The first time it
  reaches a far edge of the map, that is where the river comes in. Each sample remembers
  which neighbour the water came from, so walking back gives the course.
- **What it found:** a course 4,450 samples long, from 714 m near the south-east corner
  down to 489 m at the west edge. The search touched 62,370 of the 6 million samples.
- **What failed:** two versions that spread upstream one ring of neighbours at a time,
  keeping only samples within 2 m of the lowest in the ring. One stopped at a dip in
  the data and the other followed a side canyon and died there.
- **The water level** at each step is the river's height in the data, never rising as
  it flows downstream.
- **The water was first painted on the terrain** by the shader. It looked like a texture
  on the canyon walls, so it was replaced by a real surface: a ribbon about 210 m wide,
  level from bank to bank.
- **The bed is dug.** Within about 80 m of the middle of the river the ground is cut to
  6 m below the water, so the terrain along the river is no longer exactly the data.
  An earlier version lowered the ground by a fixed 8 m and left the western river
  buried, because a dip in the data pulls the water level down from there on.
- **Limits:** only the main river has water, and the search runs only on the full
  canyon. The view along the whole river was checked from above in two places, not
  end to end.

### Planned but not done

- **Checking for a mirrored terrain.** Nobody compared the 3D view with the Project 12
  plot. The minimap, the heading and the river's course all agree with each other.
- **The sun with shadows, the sun slider, and the flood.** The light is one fixed sun
  with no shadows.
- **Haze,** which was the next suggestion for realism.
- **Every stretch goal below except the minimap and the instruments (which lack
  height above the ground).** Rock layers were
  done; the key to switch looks was not.

### What the students did

- **The students pulled the version pushed during class** and worked on their own copies
  while the demo went on.
- **One student built a more realistic HUD with a terrain avoidance alarm** that went
  "WHOOP WHOOP ... PULL UP!". This is the "ground awareness" stretch goal below, taken
  further. It is the student's own work and is not in this repository.

### For the next time

- **Checking from the command line:** `godot --path . -- --shot` runs the project, saves
  a screenshot to Godot's user folder once the terrain is built, and quits. Claude used
  it to look at each change before Joe flew it.
- **A stray `.to_int16_array()`** was the only script error of the hour: Godot's byte
  arrays have no such function, and the loader uses `decode_u16` in its place.

## Stretch goals

Each is one prompt or a few. None is needed for the demo to work. Roughly cheapest
first within each group.

### Ties to the course

- **Wireframe toggle:** one key shows the triangles, the direct link to the meshes the
  students built in plotly. Not yet tried in Godot 4.7.
- **Exaggeration slider:** 2.6 is the plotly look, 1.0 is the real canyon. Start at 2.6
  and drag down.
- **Contour lines:** thin dark lines every 100 m, drawn in the shader over any colouring.
- **Minimap:** the elevation image from Practice 5 in a corner, with a dot and a heading
  arrow for the plane.

### More looks

- **Rock layers:** bands of red, tan and cream by elevation, darker on steep faces. The
  canyon's rock really is in horizontal layers.
- **A key to switch looks** between the course colormap and the rock layers.
- **Haze with distance.** With 90 km views it adds a lot of depth.
- **Time of day:** the sky reddens at dusk as the sun slider moves.

### Flight feel

- **Ground awareness:** the camera cannot pass through the terrain. The height under the
  plane is one array read.
- **Instruments:** altitude above sea level, height above the ground, speed, heading.
- **Chase view or cockpit view,** switched with a key.
- **Gamepad support.**

### Showpieces

- **Tiles that rise from a flat plain** as they are built, instead of popping in.
- **Autopilot along the river,** on a path placed by hand. Computing the river's course
  from the data is a project of its own.

## Dropped: the web version

Decided 2026-12-01. There will be no browser version, on GitHub Pages or itch.io. The
flythrough is a desktop Godot project only.

- **So the renderer is Godot's default, Forward+.** The Compatibility renderer was only
  proposed to match a browser.
- **What was learned, in case it comes back:** a browser version would use every second
  sample, with 3 MB of heights packed in the project and the triangles built in the
  browser. Godot's web engine file is 39.5 MB, 10 MB zipped. Precomputed triangles are
  about 15 times larger than the heights.

## The laptop

- NVIDIA GeForce RTX 4090 Laptop GPU, Intel i9-13950HX, 32 GB of memory. Drawing the
  full canyon is light work for this card.
- The laptop also has Intel integrated graphics. Godot ran on the NVIDIA card when
  checked on 2026-12-01 with no projector. Check again with the projector plugged in.
- **Godot is not on PATH.** It was installed with winget, in
  `C:\Users\jwarr\AppData\Local\Microsoft\WinGet\Packages\GodotEngine.GodotEngine_Microsoft.Winget.Source_8wekyb3d8bbwe\`.
  `Godot_v4.7.2-stable_win64.exe` is the editor; `Godot_v4.7.2-stable_win64_console.exe`
  prints to the terminal and is the one for headless runs.
- Godot 4.7.2 is installed. Joe's COMP 460 example game
  (`D:\repos\comp460-example-game`) is another Godot 4.7 project on this laptop.

## This folder and the GitHub repository

- **This folder,** `D:\repos\canyon-flythrough`: outside Dropbox (Godot writes many cache
  files), outside canvas-tools and the COMP 665 repos (it is a demo, not course
  material).
- **Purpose:** so the student who asked, and any others, can download the project and
  play with it.
- **To run it they need** Godot 4.7 and this repository. The binary height files go in
  the repository (the full canyon is 12 MB), so nobody has to run the Python script.
- **Their laptops are weaker than this one.** The choice of which file to load, the full
  canyon or a region, should be easy to find, and the README should mention it.
- **Created 2026-12-01, public:** <https://github.com/jdwarr3n/canyon-flythrough>. It
  holds these notes, the `dem/` files and the Godot project.
- **Pushed during class** (commit `c3c8d49`): the full canyon in tiles with the flying
  camera, the HUD and the minimap, so the students could pull it and work on their own
  copies. The rock colours, the river and the README came after that push and were
  pushed after class (commit `bb952c1`).
- **These notes are in the repository on purpose.** They are the roughly 30 minutes of
  prep Joe did with Claude before the class, and the students can read them.

## Open

- Nothing from the plan is waiting to be pushed. The README, the rock colours and the
  river went up after class on 2026-12-03 (commit `bb952c1`).
- The items under "Planned but not done" are still open.