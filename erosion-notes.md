# Erosion notes

**A note from 2026-12-08.** Most of this describes an example that has since been
removed: the Grand Canyon filled back in as a plateau, with a faint print of the real
canyon pressed into it so that the river followed its real course. A river turned out
to find its own way and cut a canyon across plain random ground, with no print to
guide it, and that example, `carve_a_canyon`, took its place. The plateau, its tool
`tools/make_plateau.py` and its files are in the repository's history, at commit
`15aace2`. The rules of the cutting described here are the ones still in use.

How the erosion simulation on the `erosion` branch was designed, and why it ended up
the way it did. Most of this is about that plateau example; "Other landscapes",
near the end, covers the two added later. It was built on 2026-12-05, two days after
the class demo, by trying things, looking at them, and changing the rules that did
not work.

## The short version

The simulation starts with the Grand Canyon filled back in, as a plateau with a river
running across it. The river's water is simulated on the graphics card, and the flowing
water cuts the ground. A notch forms where the river leaves the map, a gorge works its
way upstream from it, and the walls fall back in steps of cliff and slope. You can
switch rain on and off, and the runoff cuts side canyons.

**It is built to look right, not to predict.** The water moves as real water does, in
half-second steps. Everything about the cutting is invented or tuned by eye: how fast
it is, the clock that calls each step 100 years, the size of the river, the rain, and
the plateau it starts from. Where a measurement was available it was used, and those
places are marked below.

## The pieces

| Piece | What it is | Where |
|---|---|---|
| The plateau | The starting ground: the canyon filled in | `tools/make_plateau.py`, `dems/grand_canyon/gc_plateau.bin` |
| The river's course | Where water lies at the start | `tools/make_plateau.py`, `dems/grand_canyon/gc_river.bin` |
| The water | Depth of water on every sample, moved by the virtual pipes model | `shaders/rain.glsl`, passes 0 and 1 |
| The cutting | The ground lowered under flowing water, and walls that fall back | `shaders/rain.glsl`, pass 2 |
| The rock layers | Six layers with different strengths, estimated from the real canyon | `tools/fit_layers.py`, `dems/grand_canyon/gc_layers.bin`; see [layer-notes.md](layer-notes.md) |
| The way out | The open west edge, where leaving water cuts the notch | `shaders/rain.glsl`, pass 1 |

The water model is the one from the class follow-up and is described in
[notes.md](notes.md), Phase 3. These notes cover what was added to it.

## The starting plateau

The plateau is invented. It is not the land as it was before the canyon.

- **A gentle slope,** from 2,000 m where the river enters (the south-east corner) to
  1,750 m where it leaves (the west edge).
- **A faint print of the real canyon,** at most 160 m deep. It is the real canyon's
  depth, scaled down and pressed into the slope. This is why the simulated river and
  its side streams follow the real courses: the simulation deepens the print, it does
  not find the course by itself.
- **Low bumps,** 12 m high and about 3 km across, so rain gathers into streams.
- **Every hollow filled level,** so water anywhere can reach the west edge.

The river is seeded: the simulation starts with water 8 m deep and three samples wide
along the whole course. Without that, the river took more than 50,000 steps to cross
the dry plateau before any cutting began, which read on the clock as five million
years of nothing.

## The river

The river is poured in near the south-east corner at 2,000 m³/s. The real Colorado
carries roughly 570 m³/s, so this is about three and a half times too big.

The flow does not set the river's width. At 20,000 m³/s the river was about a
kilometre wide, because the cutting planed the floor as wide as the water. At 2,000 it
cuts itself a slot one or two samples wide (30–60 m; the real river is about 90 m).
Raising the flow to 5,000 made the river deeper, up to 52 m, and no wider.

## How the water cuts

Each step, every sample of ground under water is lowered by:

    erodibility × rock hardness × (stream power − threshold)

- **Stream power** is how much water passes through the sample times how steeply the
  water surface slopes there. Depth counts only up to 10 m, so a deep, slow lake has
  little power.
- **The threshold** means a thin sheet of water on flat ground cuts nothing.
- **At most 3 cm is cut in one step.**

Three limits were added because the first versions went wrong without them:

| Rule | What it prevents |
|---|---|
| The ground is never cut lower than a small step above its lowest neighbour | Sloshing lakes dug pits up to 545 m deep. With the rule, a river bed always slopes toward the way out. |
| That step is 4.5 cm a sample: a slope of 1.5 m per km | Floods planed the lower canyon dead flat, and the river spread into a lake. 1.5 m per km is the real Colorado's gradient. |
| Nothing is cut below sea level | The canyon needs somewhere to stop. |

The second rule builds the real river's gradient in as a limit. So a simulated bed
that matches the real profile is partly something put in, not something found.

## The walls

Each rock layer has a steepest slope it can stand at. Ground steeper than that drops
by a quarter of the excess each step. So when the river cuts down, the walls above it
fall back until they stand at their angle again.

This rule sets an angle and nothing more. A wall that has reached its angle stops
moving unless the river cuts deeper. There is no slow retreat of cliffs over time, and
that is the model's biggest gap: see "What it gets wrong".

The rock that is cut or falls is removed. Nothing is carried downstream, laid down, or
piled up as scree.

## The rock layers

The first version used bands by height above sea level, with strengths that were
guesses. Its canyon had the wrong shape: gentle at the bottom and steepest in the
middle, close to the reverse of the real one.

The simulation now uses six layers estimated from the real canyon, described in
[layer-notes.md](layer-notes.md). The layers follow the real land, rising to the east.

| Layer | Steepest slope it stands at | Hardness |
|---|---|---|
| A, rim cap | 35° | fairly hard |
| B, upper cliff | 56° | hard |
| C, the bench | 35° | soft |
| D, main cliff | 58° | hard |
| E, ledge | 45° | in between |
| F, inner gorge | 65° | very hard |

The slopes are measured: they are the steep slopes found in the real canyon at each
layer's depth. The hardnesses are guesses.

With these layers the inner gorge came out right. Over the first 400 m above the
river, the simulated walls stand at 51–55°, against 53–57° in the real canyon.

The terrain's rock colours use the same six layers, so a change of colour on a wall is
a change of rock. The C key shows the plain layer colours of layer-viz instead.

One mismatch remains: the layers hang from the real canyon's rim surface, but the
simulation starts from the invented plateau, which is 400–700 m lower than the real
rim in the east. So the plateau there starts out in the deeper layers.

## The way out

This part changed the most.

1. **A notch cut in advance.** The first design cut a gap in the west edge down to
   492 m, the real river's height there, and fixed every edge sample for good. The
   gorge cut back from the notch. But the notch could not widen, so floods backed up
   behind it into a lake that drained like a spillway.
2. **A west edge that could fall back.** The walls beside the notch then widened, but
   the gap that water could leave through stayed 270 m wide.
3. **An open edge, cut by the water leaving.** This is the design that worked, and it
   was Joe's idea. The west edge is open: water reaching it anywhere flows off the map.
   Each step, an edge sample is lowered in proportion to the volume of water that left
   over it. There is no notch at the start. The river pours off the edge where the
   valley meets it, that stretch is cut down, and the notch forms there and sizes
   itself to the flow. The other three edges are walls.

The shader can measure how much water leaves, but not how steeply the land falls
beyond the map. That slope is assumed to be 1 in 2. In practice the notch deepens at
the 3 cm limit, and given enough time it reaches sea level.

## Rain

The X key switches rain on and off.

- **Rain on:** 0.25 mm of depth falls on every sample each step, and nothing dries.
- **Rain off:** still water dries at the same rate. So rain on flat ground is gone
  after as many dry steps as it fell.
- **Moving water never dries.** Water slower than 0.1 m/s dries at the full rate, and
  water faster than 0.3 m/s not at all. Without this the river dried up on the flat
  stretches.

The first design had wet periods on a timer. A manual switch suits how the simulation
is used: you watch, and choose when to disturb it. None of the rain numbers come from
physics.

What rain does: lakes fill in the flat places, the rivers run fat, and the runoff cuts
branching side canyons, each one cutting back from where it meets a deeper channel.
The branching appears without being put in, though the print of the real side streams
in the plateau helps decide where the branches start.

## The clock

The clock calls each step 100 years, so a million years is 10,000 steps. That is a
label. The water really moves in half-second steps, and a million years on the clock
is about an hour and a half of flow. The cutting rate was never tuned to make the
label true.

## What matched, and what did not

Measured against the real canyon, with the river at 2,000 m³/s and no rain:

| | Real | Simulated |
|---|---|---|
| River width | about 90 m | 30–60 m |
| River depth | about 12 m | 5–13 m |
| Inner gorge walls, first 400 m | 53–57° | 51–55° |
| Walls 400–800 m above the river | 4–16°, a broad bench | 43–46°, no bench |
| Canyon width at the rim | about 10 km | about 2 km |

The river figures are from a run before the layer model and the seeded river; the wall
slopes are from a run with both.

## What it gets wrong

- **No bench, and a canyon that is too narrow.** The real canyon is about 10 km wide
  because its cliffs have retreated for millions of years. The simulation has no rule
  for that. A rule that wears every slope back at a rate set by its rock was proposed
  and not built.
- **It cuts all the way to sea level.** The real canyon floor is at about 500 m here.
- **The cut rock vanishes.** There is no sediment and no scree. That was a decision,
  not an oversight.
- **Only the west edge is open.** Whether the cutting runs from west to east is set by
  that choice. Geologists still argue about how the real canyon formed; a step working
  upstream from the west is one published idea, not the agreed history.
- **The plateau and the river's course are put in by hand.**
- **Not measured since the last changes.** The open edge, the minimum slope and the
  rain were judged by eye. The table above predates them.

## Other landscapes

Added on 2026-12-07. The settings moved out of `scripts/main.gd` into one file per
example in `examples/`, and two landscapes were added to the canyon.

### The noise plateau

Random noise, at most 30 m high, on a plain that falls 250 m from east to west. No
print of a real canyon, no hollows filled in, and no water at the start.

- **A river from the middle of the east edge** found its own way across and cut a
  canyon, in about 4 to 10 million years on the clock over two runs. So the river's
  course in the plateau example did not have to be put in by hand for a river to form.
- **With rain as well,** four main rivers ran west side by side, and the first had one
  good-sized side stream.
- **Rain alone, with no river,** cut badlands.

A first version had the river's course traced in advance and water laid along it.
That decided where the river ran, which was the thing the run was meant to find out.
It was taken out.

### The Mediterranean

The whole basin at 1.37 km a sample, from today's heights (ETOPO1), to watch the
Atlantic flood it through Gibraltar.

What had to change, since everything had assumed 30 m samples:

- **The size of a sample is a setting,** and so are the units of the height file.
  Gravity, the river's inflow, the slopes in the cutting rules and the plane's speed
  readout all use it.
- **The time step is 3 seconds,** not half a second. Waves cross a bigger sample more
  slowly, so a step can be longer.
- **All four edges are walls.** The west edge can still be opened, per example.
- **An ocean.** At first every sample below sea level in the 255 columns nearest the
  west edge was held full to sea level, whatever ran out of it. That was replaced the
  next day by a line of source samples: see "Sources and starting water".
- **A land bridge with a notch.** A ridge across the strait with its crest at +20 m,
  and a notch 3 samples wide down to -30 m where the strait is deepest today.
- **One kind of rock,** standing at up to 45 degrees. The six layers are level bands
  2 km thick with a boundary at sea level, and only colour the ground.
- **Heights drawn 10 times too tall.** At 30 times the mountains were needles. The
  water and the cutting work in true metres, so this changes only the picture.

What was seen: with the first guess at the cutting rate, the notch was cut 0.5 m in a
day, far too little to see. With the rate raised 20 times, the western basin was
filling after about 12 days and most of the Mediterranean had filled by 130 days.

What is wrong with it:

- **Shallow water runs too fast.** The pipes model does not limit the flow by the
  depth of the water, so water crosses the sill at about one sample a step, many
  times faster than a real channel would carry it. The fill times are too short.
- **The cutting rate is a guess,** and at most 1 mm is cut in a step, 29 m a day.
- **The ground is today's,** with the sediment and salt laid down since.
- **The map is a plain latitude-longitude grid.** Every sample is treated as 1.37 km
  square, which is right at 38 degrees north. East-west distances are 10% short at
  the south edge and 12% long at the north edge.
- **No rain and no drying.**

### Sources and starting water

Added on 2026-12-08. Water used to come in three special ways: a river poured in over
a disc of samples, an ocean held full, and a strip of water laid along the river's
course at the start. All three are gone. There are now two general things.

- **Starting water.** An example names a file of water depths, one for every sample,
  saved from an earlier run. The real canyon's river was made by running its source
  on a dry map until it stopped changing much, and saving that.
- **Held samples.** A held sample keeps one depth of water for good, and the flow out
  of it to each of its four neighbours is fixed. Water flowing into it is gone. So it
  is a source that sends a stated flow in a stated direction, and it takes back
  whatever the ground beyond cannot carry away. A held sample with no flow out is a
  sink. Held samples are never cut.

What was learned from them:

- **A source states the most it sends, not what the river carries.** The real
  canyon's source says 4,000 cubic metres a second. What gets through depends on how
  deep it is held and on the channel.
- **Water gets round a source that does not span the valley.** In the real canyon the
  source was two samples wide, and water spilled over the low banks beside it and ran
  back up the river and off the edge of the map. With erosion on, that cut a canyon
  the wrong way. Holding the two bank samples dry closed it off.
- **In the Mediterranean the source line caps the flood.** A line of held samples
  across the approach to the strait sends at most 340 million cubic metres a second.
  The flood starts at about 55 million and grows as the notch is cut.

### Rock left standing in a river

Seen on the real canyon with erosion on: single samples standing up out of the river
as pyramids. Dry ground is never cut, and water goes round a high sample instead of
over it, so a sample that falls a little behind is left for good. On the plateau the
river cuts a slot too narrow for this to show.

Two fixes were tried. Letting a stream wear the samples beside it made the cutting
run away: twice as deep, with a pit round the source. What was kept: rock with at
least 1 m of water beside it stands no steeper than 35 degrees, whatever its layer.
The pyramids are smaller, not gone.

## Settings worth trying

In an example's file in `examples/`:

| To change | Setting |
|---|---|
| How much water the river brings | the flows in the file named by `held_file` |
| The water the map starts with | the file named by `water_file` |
| How thin water can be and still be drawn | `surface_metres` |
| How hard it rains, and how fast still water dries | `rain_mm_per_step` |
| How fast water cuts, and the weakest flow that cuts | `erodibility`, `cut_threshold` |
| The most cut in one step | `most_cut_metres` |
| How low the ground can be cut | `base_level_metres` |
| Whether the rock is one kind or the six layers | `one_rock_slope` |

In the code:

| To change | File | Setting |
|---|---|---|
| Each layer's hardness and steepest slope | `shaders/rain.glsl` | `rock_at` |
| The gentlest slope a river bed can be cut to | `shaders/rain.glsl` | `LEAST_SLOPE` |
| How steeply the land falls beyond the west edge | `shaders/rain.glsl` | `EDGE_SLOPE` |
| The shape of the starting ground | `tools/make_noise_plateau.py` | the constants at the top |

After changing `rain.glsl`, Godot recompiles it when the editor next opens the project.
After changing `make_noise_plateau.py`, run it again with
`python tools/make_noise_plateau.py`.
