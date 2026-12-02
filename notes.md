# Canyon flythrough: notes

Prep notes for a live demo in the last COMP 665 class meeting (Thursday, 2026-12-03).
Written 2026-12-01 from a planning conversation in the canvas-tools workspace, and
extended the same evening in this folder.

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
  holds these notes and the `dem/` files; the Godot project is added in class.
- **These notes are in the repository on purpose.** They are the roughly 30 minutes of
  prep Joe did with Claude before the class, and the students can read them.

## Open

- A README, written after the build: how to open the project, the controls, the
  choice of the full canyon or a region.