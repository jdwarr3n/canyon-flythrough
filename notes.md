# Canyon flythrough: notes

Prep notes for a live demo in the last COMP 665 class meeting (Thursday, 2026-12-03).
Written 2026-12-01 from a planning conversation in the canvas-tools workspace, and
extended the same evening in this folder. The section "How it was built" was added on
2026-12-03, after the demo; the sections before it are the plan as it stood going in.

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

## The data: `dems/grand_canyon/`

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

## How it was built

Built in seven phases. Phase 0 was the prep on 2026-12-01. Phases 1 and 2 were built
live in class on 2026-12-03, in about an hour, one prompt at a time. Phase 3 was built
after class the same day. Phase 4 was built two days later, on a branch, and Phases 5 and 6 on the two days after that. Everything here was run on the laptop; what was only checked
in a screenshot is marked.

### Phase 0: collect the data

- **The elevation data** is the processed Grand Canyon file from Week 5, plus the two
  Project 12 regions and the ridge, copied into `dems/grand_canyon/`. The sections "The data" and
  "Scale and position" above have the details.
- **Godot cannot read a 16-bit TIFF,** so `tools/convert_dem.py` writes each one as a
  `.bin` file: the width and height as two 4-byte numbers, then the heights as 2-byte
  numbers. The `.bin` files are in the repository, so nobody needs Python to run it.

### Phase 1: the terrain and the flight controls

- **Region 1 first,** as one mesh with a fixed camera: 498,002 triangles in about 250 ms.
- **Then the full canyon** at full resolution: 3000 × 2000 samples, 11,990,002
  triangles, in 96 tiles. No fallback to the regions was needed.
- **Build time, measured:** heights loaded in 0.3 s, the plane flying by about 0.3 s,
  all tiles built after about 6 to 7 s. One tile is built per frame, nearest the plane
  first, so you fly while the canyon grows.
- **The flying camera** (`scripts/plane.gd`): W/S pitch, A/D roll, Up/Down throttle, Space to
  level off, R to restart. Banking turns the plane. There is no gravity and no collision
  with the ground.
- **On screen:** a panel at the bottom with speed, altitude and compass heading; a
  minimap in the lower right, the elevation picture in blue to red with a green arrow
  for the plane; and a panel of controls in the top left. Everything scales with the
  window.

Decisions made along the way:

- **Speed.** The first start speed was 900 m/s, about Mach 2.6, and Joe flew off the map
  too quickly. It now starts at 300 m/s, a little faster than an airliner. A real tour
  plane flies at very roughly 70 m/s (from memory, not looked up).
- **Throttle on the arrow keys,** changed from Shift and Ctrl. Joe thought the arrows
  felt reversed; a test with simulated key presses showed they were not. The first
  speed readout was small and hard to read.
- **No rudder.** Q/E steered the nose left and right at first; Joe never used them, so
  they were removed and the keys went to the water.
- **True scale.** `EXAGGERATION` stayed at 1.0. The 2.6 of the plotly page is one
  constant away and was not tried.

### Phase 2: the terrain shader

- **The rock is coloured on the graphics card,** in `shaders/terrain.gdshader`, for every pixel,
  from two things: how high the point is and how steep the ground is there. Nothing is
  stored in the mesh, so the look can change without rebuilding the 12 million
  triangles.
- **Rock layers by height,** from dark rock at the river through red cliffs and rust
  ledges to cream sandstone and grey-tan rim rock. The layer heights are Claude's rough
  guesses, not looked-up geology.
- **Wavy layer edges:** noise nudges the height up and down by about 50 m before the
  layer is chosen, so the bands do not look ruled.
- **Steepness:** cliffs show the bare layer colour, a little darker; flat ground is
  dusty, and high flat ground has patches of forest.
- **Rock layers were chosen over the course colormap** for the terrain, to look more
  realistic. The colormap is on the minimap.

### Phase 3: rain and water flow

The canyon starts under 10 m of rain. Press Q and the water flows downhill, fills the
side canyons, floods the main canyon into a long lake, and drains off the edges of the
map. Q starts and stops it, E resets it, and the Left and Right arrows set the speed,
from 1 to 1,200 steps a second. A clock in the top right shows simulated hours.

**The water is a second height map.** Every sample has a depth of water as well as a
ground height. The water's surface is the ground plus the water, and it is drawn as a
second, see-through copy of the terrain mesh, raised by the depth.

**How the water moves: virtual pipes.** Picture a pipe from every sample to each of its
four neighbours (west, east, north and south). Each pipe remembers how fast water is
flowing through it. Every step, half a second of simulated time:

1. **The pipes speed up or slow down.** Where the water surface is higher here than at
   a neighbour, gravity pushes the flow in that pipe faster. A little is lost to
   friction each step, so waves die down. A sample never sends out more water than it
   has: if the four pipes would, they are all scaled down together.
2. **The depths change.** Each sample's depth goes up by what flows in from its
   neighbours' pipes and down by what flows out of its own.

Because the flow carries over from one step to the next, the water has momentum. It
builds up speed down a slope, overshoots, and sloshes, the way real water does. Water
that reaches the edge of the map runs off it, and a little evaporates everywhere each
step, so thin films and shallow puddles dry up.

**It runs on the graphics card.** The two steps above are a compute shader, `shaders/rain.glsl`,
with one thread for each of the 6 million samples. Each thread writes only its own
sample, so the threads never get in each other's way and no water is lost or made up.
The water never leaves the graphics card: the shader that draws it reads the same
memory the simulation writes.

**How it behaves, measured:**

- **Fast:** 50,000 steps, about 7 simulated hours, ran in 15 seconds.
- **Water is conserved:** the total only falls, as water runs off the edges and
  evaporates. No depth goes negative and none becomes NaN.
- **The canyon floods.** 10 m of rain over 5,400 km² is about 54 km³ of water. It pours
  off the plateaus in the first half hour and fills the inner canyon into a lake up to
  about 480 m deep at about 1.4 hours.
- **It drains slowly.** Once flooded, most of the lake moves at under 1 m/s, and it
  halves only about every 30 simulated hours. In the first surge the water runs at
  1 to 5 m/s. The friction is crude: it takes the same share of the flow at any depth,
  where real deep water flows faster than shallow water.
- **Evaporation** is 2 m an hour, far faster than the real few millimetres a day. It
  clears most plateau puddles within 4 simulated hours; the deepest, around 40 m, last
  much longer.

**Drawing the water:**

- **Water under 1 m is not drawn.** A square of four samples gets a water surface only
  if at least one corner has 1 m or more.
- **At the shore the water stays flat.** A dry corner of a shoreline square is put at
  its wet neighbours' water level, not on the ground. The sheet runs into the bank, the
  terrain hides the part inside it, and the shoreline is where the water meets the
  ground. The first version put dry corners on the ground, which drew blue spikes up
  the cliffs.
- **The slope of the water surface** comes from the water heights of the neighbours,
  for the lighting.

**How it got here.** Two water models came before the virtual pipes:

- **In class, a river found from the data.** Imaginary water rose from the lowest point
  on the map's edge, always spreading to the lowest ground it touched, until it reached
  a far edge; walking back gave the river's course, 4,450 samples long. It was drawn as
  a flat ribbon in a dug channel. It was removed when the rain came, since the rain
  finds the river by itself.
- **A first rain model without momentum.** Each sample passed a share of its water to
  its lower neighbours, in proportion to the drop. The water seeped rather than flowed:
  after 50,000 steps 86% of it was still on the map, against 56% with the virtual pipes.

The constants to experiment with are at the top of the rain section in `scripts/main.gd`:
`RAIN_METRES`, `TIME_STEP`, `FRICTION`, `EVAPORATION_METRES_PER_HOUR` and
`SURFACE_METRES`.

### Phase 4: erosion and rock layers (the `erosion` branch, experimental)

Built on 2026-12-05, two days after class, and kept on its own branch. `main` is
unchanged.

The canyon starts filled in, as an invented plateau with the river already lying along
its course. The Phase 3 water is unchanged, but now the flowing water cuts the ground,
in a third pass of the compute shader. The west edge of the map is open, and the water
pouring off it cuts a notch; a gorge works upstream from there, and the walls fall back
at the angle their rock can stand at. The X key switches rain on and off, and the
runoff cuts branching side canyons. It is for looking at, not for predicting.

The rock is in six layers, estimated from how steep the real canyon's walls are at
each depth. A second flythrough, layer-viz, shows those layers on the real canyon and
peels them off one at a time.

The detail is in two documents, so it is not repeated here:

- [erosion-notes.md](erosion-notes.md): how the erosion was designed, the rules that
  were tried and replaced, what matched the real canyon and what did not.
- [layer-notes.md](layer-notes.md): how the layers were estimated and how far to trust
  them.

### Phase 5: other landscapes (2026-12-07)

Still on the `erosion` branch. The settings of a run moved out of `scripts/main.gd`
into one file per example, in `examples/`, and the data moved to `dems/`, with a
folder for each landscape. There are three examples: the Grand Canyon as in Phase 4;
a plateau of random noise, where a river finds its own way; and the whole
Mediterranean, flooded from the Atlantic through a notch at Gibraltar. The rain key
moved to X and the layer colours to C, Tab hides the list of keys, and the clock moved
to the lower left. The detail is in [erosion-notes.md](erosion-notes.md), under
"Other landscapes".

### Phase 6: three examples, sources and starting water (2026-12-08)

Still on the `erosion` branch. There are now three examples, each with one job:

- **`grand_canyon`, the one that runs first:** the real canyon to fly over, with the
  river running and the erosion off. X is rain, and Z switches erosion on.
- **`carve_a_canyon`, the erosion example:** the plateau of random noise from Phase 5.
  A river finds its own way across and cuts a canyon.
- **`mediterranean_flood`, the flow example:** the Atlantic floods the dry
  Mediterranean through a notch at Gibraltar.

The Phase 4 example, the Grand Canyon filled back in as a plateau, was removed. A faint
print of the real canyon in it guided the river along its real course, and the noise
example showed a river needs no such guiding. It is in the history at commit `15aace2`.

Water now comes into an example in two general ways, in place of three special ones.
An example can start from a file of water depths saved from an earlier run. And it
can name held samples: each keeps a fixed depth of water and sends a fixed flow to
each neighbour, so a few of them make a river's source, and one with no flow is a
sink. The water is marked yellow at a source. Z switches erosion on and off, the
simulation's keys and their states are in one panel in the lower left, and how deep
water must be to be drawn is a setting in each example. The detail is in
[erosion-notes.md](erosion-notes.md), under "Sources and starting water" and "Rock
left standing in a river".

### Planned but not done

- **Checking for a mirrored terrain.** Nobody compared the 3D view with the Project 12
  plot. The minimap, the heading and the way the water drains all agree with each other.
- **The sun with shadows and the sun slider.** The light is one fixed sun with no
  shadows.
- **The flood with a slider.** The rain in phase 3 floods the canyon instead.
- **Haze,** which was the next suggestion for realism.
- **Most stretch goals below.** Done: the minimap, the instruments (without height
  above the ground) and the rock layers. Not done: the rest, including the key to switch
  looks.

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
- **A compute shader file must be imported before it runs.** `shaders/rain.glsl` is a resource
  Godot imports; the editor does it on opening the project, and
  `godot --headless --import --path .` does it from the command line.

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
  holds these notes, the `dems/grand_canyon/` files and the Godot project.
- **Pushed during class** (commit `c3c8d49`): the full canyon in tiles with the flying
  camera, the HUD and the minimap, so the students could pull it and work on their own
  copies. The rock colours, the river and the README came after that push and were
  pushed after class (commit `bb952c1`). Phase 3, the rain, came after that and was
  pushed on 2026-12-03, together with a tidier layout: the scripts, shaders and scene
  moved into `scripts/`, `shaders/` and `scenes/`.
- **The `erosion` branch,** pushed on 2026-12-05, holds Phase 4. It is experimental
  and is not merged into `main`.
- **Phase 5,** the examples and the two new landscapes, was pushed to `erosion` on
  2026-12-07.
- **These notes are in the repository on purpose.** They are the roughly 30 minutes of
  prep Joe did with Claude before the class, and the students can read them.

## Open

- The items under "Planned but not done" are still open.