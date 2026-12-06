extends Node3D
## Canyon flythrough: builds the Grand Canyon as a triangle mesh from elevation data.
##
## One Godot unit is one sample of the data: 30 m on the ground.
## Column -> +X (east), row -> +Z (south), height -> +Y. North is -Z.

## Which file to load. The plateau is the canyon filled back in, for the erosion to
## cut; tools/make_plateau.py makes it. The others are the real ground: with one of
## those, set ERODE to false. The regions are 500 x 500; the rest are 3000 x 2000.
const DEM_FILE := "res://dem/gc_plateau.bin"
# const DEM_FILE := "res://dem/gc_dem.bin"
# const DEM_FILE := "res://dem/gc_dem_region1.bin"
# const DEM_FILE := "res://dem/gc_dem_region2.bin"
# const DEM_FILE := "res://dem/ridge.bin"

## The terrain is built in square tiles this many samples on a side, one tile per
## frame, so it appears piece by piece. 250 keeps a tile under 65,536 vertices.
const TILE := 250

## Heights in the file are decimetres and a sample is 30 m, so value / 300 is true scale.
const HEIGHT_SCALE := 1.0 / 300.0
## 1.0 is the real canyon. 2.6 is the look of the Week 12 plotly page.
const EXAGGERATION := 1.0

var cols := 0
var rows := 0
var heights := PackedFloat32Array()  # in Godot units, row by row from the north edge
var lowest := INF    # the lowest and highest heights, in Godot units
var highest := -INF
var plane_start := Vector3.ZERO           # where the plane begins
var terrain_material := ShaderMaterial.new()   # the one material of every terrain tile
# The rock layers estimated from the real canyon: six surfaces on a coarse grid, as
# heights in Godot units, packed for two textures. Four surfaces go in the red, green,
# blue and alpha of one; two in the red and green of the other.
var layer_cols := 0
var layer_rows := 0
var layers_upper := PackedByteArray()
var layers_lower := PackedByteArray()
var layer_colouring := false              # B switches the terrain between rock colours and layer colours


func _ready() -> void:
	var start := Time.get_ticks_msec()
	load_heights(DEM_FILE)
	load_layers()
	print("%d x %d samples loaded in %d ms" % [cols, rows, Time.get_ticks_msec() - start])
	RenderingServer.call_on_render_thread(setup_rain)
	add_light()
	add_camera()
	add_rain_hud()
	print("Ready to fly after %d ms" % (Time.get_ticks_msec() - start))
	await build_terrain()
	print("%d triangles, all built after %d ms" % [
		(cols - 1) * (rows - 1) * 2, Time.get_ticks_msec() - start])

	if "--shot" in OS.get_cmdline_user_args():
		save_screenshot()


## Builds the terrain one tile per frame, nearest the plane first.
## Neighbouring tiles share their edge samples, so there are no gaps.
func build_terrain() -> void:
	# One material for every tile: the shader colours the rock by height and steepness.
	var material := terrain_material
	material.shader = preload("res://shaders/terrain.gdshader")
	material.set_shader_parameter("metres_per_unit", 30.0 / EXAGGERATION)
	material.set_shader_parameter("ground", ground_texture)
	give_layers_to(material)
	# The water surface is the same mesh again, raised by the depth of the water.
	var water_material := ShaderMaterial.new()
	water_material.shader = preload("res://shaders/water.gdshader")
	water_material.set_shader_parameter("depth", water_texture)
	water_material.set_shader_parameter("ground", ground_texture)
	water_material.set_shader_parameter("surface_metres", SURFACE_METRES)
	water_material.set_shader_parameter("metres_per_unit", 30.0 / EXAGGERATION)

	var corners: Array[Vector2i] = []
	for row0 in range(0, rows - 1, TILE):
		for col0 in range(0, cols - 1, TILE):
			corners.append(Vector2i(col0, row0))
	var plane_at := Vector2(plane_start.x, plane_start.z)
	corners.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		return (Vector2(a) + Vector2(TILE, TILE) / 2.0).distance_squared_to(plane_at) \
			< (Vector2(b) + Vector2(TILE, TILE) / 2.0).distance_squared_to(plane_at))

	for corner in corners:
		var tile := MeshInstance3D.new()
		tile.mesh = build_mesh(corner.x, corner.y,
			mini(TILE + 1, cols - corner.x), mini(TILE + 1, rows - corner.y))
		tile.material_override = material
		tile.extra_cull_margin = CULL_MARGIN
		add_child(tile)
		var water := MeshInstance3D.new()
		water.mesh = tile.mesh
		water.material_override = water_material
		water.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		water.extra_cull_margin = CULL_MARGIN
		add_child(water)
		await get_tree().process_frame


## Reads the rock layers of dem/gc_layers.bin, which tools/fit_layers.py makes. Both
## the erosion and the layer colouring use them.
func load_layers() -> void:
	var file := FileAccess.open("res://dem/gc_layers.bin", FileAccess.READ)
	layer_cols = file.get_32()
	layer_rows = file.get_32()
	var count := file.get_32()
	assert(count == 6, "six layer surfaces are expected")
	var size := layer_cols * layer_rows
	var surfaces: Array[PackedFloat32Array] = []
	for n in count:
		surfaces.append(file.get_buffer(size * 4).to_float32_array())   # in metres
	var upper := PackedFloat32Array()
	var lower := PackedFloat32Array()
	upper.resize(size * 4)
	lower.resize(size * 2)
	for i in size:
		for n in 4:
			upper[i * 4 + n] = surfaces[n][i] / 30.0 * EXAGGERATION
		lower[i * 2] = surfaces[4][i] / 30.0 * EXAGGERATION
		lower[i * 2 + 1] = surfaces[5][i] / 30.0 * EXAGGERATION
	layers_upper = upper.to_byte_array()
	layers_lower = lower.to_byte_array()


## Gives the terrain shader the rock layers, for its second colouring, and the colour
## of each layer: the same colours layer-viz uses.
func give_layers_to(material: ShaderMaterial) -> void:
	material.set_shader_parameter("layers_upper", ImageTexture.create_from_image(
		Image.create_from_data(layer_cols, layer_rows, false, Image.FORMAT_RGBAF, layers_upper)))
	material.set_shader_parameter("layers_lower", ImageTexture.create_from_image(
		Image.create_from_data(layer_cols, layer_rows, false, Image.FORMAT_RGF, layers_lower)))
	material.set_shader_parameter("map_size", Vector2(cols, rows))
	var colours := PackedColorArray()
	for layer in preload("res://scripts/layer_viz.gd").LAYERS:
		colours.append(layer[3])
	material.set_shader_parameter("layer_colours", colours)


func load_heights(path: String) -> void:
	var file := FileAccess.open(path, FileAccess.READ)
	cols = file.get_32()
	rows = file.get_32()
	var raw := file.get_buffer(cols * rows * 2)
	heights.resize(cols * rows)
	for i in cols * rows:
		heights[i] = raw.decode_u16(i * 2) * HEIGHT_SCALE * EXAGGERATION
		lowest = minf(lowest, heights[i])
		highest = maxf(highest, heights[i])


## The water: a second height map holding the depth of water on every sample. It lives
## on the graphics card, and rain.glsl moves the water downhill one step at a time.
## With ERODE on, the flowing water also cuts the ground, and the canyon forms.

## True: start dry, with a river and wet periods, and let the water cut the ground.
## False: the ground never changes, and the water is one fall of rain, RAIN_METRES deep.
const ERODE := true
## How deep the rain is at the start, everywhere at once, when ERODE is false.
const RAIN_METRES := 10.0
## The years one step stands for on the clock when ERODE is on. This is a label, not
## physics: the water moves as water does, in seconds, and the cutting is sped up to match.
const YEARS_PER_STEP := 100.0
## Where the river comes in (column, row), and how much water it brings, in cubic
## metres a second. The real Colorado carries about 500; this is a far bigger river,
## so that it shows from the air.
const RIVER_SOURCE := Vector2i(2829, 1950)
const RIVER_FLOW := 2000.0
## The simulation starts with water lying along the river's course, this deep in
## metres and this many samples either side of the course, so the river is in place
## from the first step. tools/make_plateau.py traces the course.
const RIVER_FILE := "res://dem/gc_river.bin"
const SEED_METRES := 8.0
const SEED_HALF_WIDTH := 1
## True: it rains now and then, as below. False: the river is the only water.
const WET_PERIODS := false
## The wet periods: every WET_EVERY steps it rains everywhere for WET_STEPS steps,
## WET_RAIN_METRES deep in all. Far more than real rain, like the river.
const WET_EVERY := 5000
const WET_STEPS := 1000
const WET_RAIN_METRES := 0.25
## How fast flowing water cuts ordinary rock, the weakest flow that cuts at all, and
## the most that can be cut in one step, in metres.
const ERODIBILITY := 1.0
const CUT_THRESHOLD := 0.00005
const MOST_CUT_METRES := 0.03
## The ground is never cut below this height, in metres: the real river where it leaves the map.
const BASE_LEVEL_METRES := 492.0
## The meshes are drawn this far outside their first shape, in Godot units, because
## the ground sinks and the water rises after they are made.
const CULL_MARGIN := 70.0
## Seconds of simulated time in one step.
const TIME_STEP := 0.5
## Gravity, in Godot units a second squared: 9.81 m/s^2, with 30 m to a unit.
const GRAVITY := 9.81 / 30.0
## The fraction of the flow lost to friction each step, so waves die down.
const FRICTION := 0.005
## How fast water evaporates, in metres of depth per simulated hour. Far faster than
## real evaporation (a few millimetres a day), so thin films dry up while you watch.
const EVAPORATION_METRES_PER_HOUR := 1.0
## Water deeper than this is drawn as a surface; thinner water is not drawn at all.
const SURFACE_METRES := 0.2
## The speeds the Left and Right arrows step through, in steps per second.
const SPEEDS: Array[int] = [1, 2, 5, 10, 30, 60, 120, 300, 600, 1200]
## No more than this many steps in one frame, so the picture keeps moving.
const MOST_STEPS_PER_FRAME := 40

var rd: RenderingDevice
var ground_rd: RID
var water_rd: RID
var flow_rd: RID
var rain_shader: RID
var rain_pipeline: RID
var rain_uniforms: RID
var layers_upper_rd: RID   # the rock layers, for rain.glsl to read
var layers_lower_rd: RID
var layers_sampler: RID
var water_texture := Texture2DRD.new()   # the water depths, for water.gdshader to read
var ground_texture := Texture2DRD.new()  # the ground heights, for water.gdshader to read

var running := false   # the water starts stopped; Q starts and stops it
var rain_step := 0
var speed_index := 5
var step_clock := 0.0
var clock_time := Label.new()    # the simulated time, large, in the panel top right
var clock_state := Label.new()   # running or paused, and the speed
var clock_step := Label.new()    # the step count


## Runs on the render thread: compiles rain.glsl and puts the ground and the water
## on the graphics card.
func setup_rain() -> void:
	rd = RenderingServer.get_rendering_device()
	var shader_file: RDShaderFile = load("res://shaders/rain.glsl")
	rain_shader = rd.shader_create_from_spirv(shader_file.get_spirv())
	rain_pipeline = rd.compute_pipeline_create(rain_shader)
	ground_rd = make_image(RenderingDevice.DATA_FORMAT_R32_SFLOAT, heights.to_byte_array())
	water_rd = make_image(RenderingDevice.DATA_FORMAT_R32_SFLOAT, first_water())
	flow_rd = make_image(RenderingDevice.DATA_FORMAT_R32G32B32A32_SFLOAT, PackedByteArray())
	var uniforms: Array[RDUniform] = []
	for rid in [ground_rd, water_rd, flow_rd]:
		var uniform := RDUniform.new()
		uniform.uniform_type = RenderingDevice.UNIFORM_TYPE_IMAGE
		uniform.binding = uniforms.size()
		uniform.add_id(rid)
		uniforms.append(uniform)
	# The rock layers: two small textures the shader reads with smoothing between samples.
	var smooth := RDSamplerState.new()
	smooth.mag_filter = RenderingDevice.SAMPLER_FILTER_LINEAR
	smooth.min_filter = RenderingDevice.SAMPLER_FILTER_LINEAR
	layers_sampler = rd.sampler_create(smooth)
	layers_upper_rd = make_layer_texture(RenderingDevice.DATA_FORMAT_R32G32B32A32_SFLOAT, layers_upper)
	layers_lower_rd = make_layer_texture(RenderingDevice.DATA_FORMAT_R32G32_SFLOAT, layers_lower)
	for rid in [layers_upper_rd, layers_lower_rd]:
		var uniform := RDUniform.new()
		uniform.uniform_type = RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE
		uniform.binding = uniforms.size()
		uniform.add_id(layers_sampler)
		uniform.add_id(rid)
		uniforms.append(uniform)
	rain_uniforms = rd.uniform_set_create(uniforms, rain_shader, 0)
	rd.texture_clear(flow_rd, Color(0, 0, 0, 0), 0, 1, 0, 1)
	water_texture.set_deferred("texture_rd_rid", water_rd)
	ground_texture.set_deferred("texture_rd_rid", ground_rd)


## A texture on the graphics card holding rock layer surfaces, for the compute shader to read.
func make_layer_texture(format: int, data: PackedByteArray) -> RID:
	var texture_format := RDTextureFormat.new()
	texture_format.format = format
	texture_format.width = layer_cols
	texture_format.height = layer_rows
	texture_format.usage_bits = RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT \
		| RenderingDevice.TEXTURE_USAGE_CAN_UPDATE_BIT
	return rd.texture_create(texture_format, RDTextureView.new(), [data])


## A texture on the graphics card that the compute shader can write and other shaders can read.
func make_image(format: int, data: PackedByteArray) -> RID:
	var texture_format := RDTextureFormat.new()
	texture_format.format = format
	texture_format.width = cols
	texture_format.height = rows
	texture_format.usage_bits = RenderingDevice.TEXTURE_USAGE_STORAGE_BIT \
		| RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT \
		| RenderingDevice.TEXTURE_USAGE_CAN_UPDATE_BIT \
		| RenderingDevice.TEXTURE_USAGE_CAN_COPY_FROM_BIT 		| RenderingDevice.TEXTURE_USAGE_CAN_COPY_TO_BIT
	var contents: Array[PackedByteArray] = []
	if not data.is_empty():
		contents.append(data)
	return rd.texture_create(texture_format, RDTextureView.new(), contents)


## The water at the start, in Godot units. With ERODE on: water along the river's
## course and none anywhere else. Without: the same depth of rain on every sample.
func first_water() -> PackedByteArray:
	var depths := PackedFloat32Array()
	depths.resize(cols * rows)
	if not ERODE:
		depths.fill(RAIN_METRES / 30.0 * EXAGGERATION)
		return depths.to_byte_array()
	var file := FileAccess.open(RIVER_FILE, FileAccess.READ)
	for n in file.get_32():
		var col := file.get_16()
		var row := file.get_16()
		for r in range(maxi(row - SEED_HALF_WIDTH, 1), mini(row + SEED_HALF_WIDTH, rows - 2) + 1):
			for c in range(maxi(col - SEED_HALF_WIDTH, 1), mini(col + SEED_HALF_WIDTH, cols - 2) + 1):
				depths[r * cols + c] = SEED_METRES / 30.0 * EXAGGERATION
	return depths.to_byte_array()


## True if it is raining at the given step: the wet periods, the first one at the start.
func is_wet(step: int) -> bool:
	return ERODE and WET_PERIODS and step % WET_EVERY < WET_STEPS


## Runs on the render thread: moves the water the given number of steps, the first
## of them being step number first_step. With ERODE on, each step also cuts the ground.
func run_rain_steps(first_step: int, count: int) -> void:
	var units := EXAGGERATION / 30.0   # Godot units of height in a metre
	var params := PackedByteArray()
	params.resize(64)
	params.encode_s32(0, cols)
	params.encode_s32(4, rows)
	params.encode_float(12, TIME_STEP)
	params.encode_float(16, GRAVITY)
	params.encode_float(20, FRICTION)
	# With no rain there are no thin films to dry up, and the river must not dry up.
	var drying := EVAPORATION_METRES_PER_HOUR if WET_PERIODS or not ERODE else 0.0
	params.encode_float(24, drying / 3600.0 * TIME_STEP * units)
	params.encode_s32(32, RIVER_SOURCE.x)
	params.encode_s32(36, RIVER_SOURCE.y)
	if ERODE:
		# The river's water is spread over the 21 samples within 2.5 of the source.
		# A sample is 30 m square, so 900 square metres.
		params.encode_float(40, RIVER_FLOW * TIME_STEP / 900.0 / 21.0 * units)
		params.encode_float(44, ERODIBILITY)
	params.encode_float(48, CUT_THRESHOLD)
	params.encode_float(52, MOST_CUT_METRES * units)
	# Water runs off the map at edge samples down at the base level. Without ERODE
	# that is every edge sample, as the base level is then above all the ground.
	params.encode_float(56, BASE_LEVEL_METRES * units + 0.001 if ERODE else 1e9)
	params.encode_float(60, 30.0 / EXAGGERATION)
	var passes := 3 if ERODE else 2
	var list := rd.compute_list_begin()
	rd.compute_list_bind_compute_pipeline(list, rain_pipeline)
	rd.compute_list_bind_uniform_set(list, rain_uniforms, 0)
	for n in count:
		params.encode_float(28,
			WET_RAIN_METRES / WET_STEPS * units if is_wet(first_step + n) else 0.0)
		for pass_number in passes:
			params.encode_s32(8, pass_number)
			rd.compute_list_set_push_constant(list, params, params.size())
			rd.compute_list_dispatch(list, ceili(cols / 8.0), ceili(rows / 8.0), 1)
			rd.compute_list_add_barrier(list)
	rd.compute_list_end()


## Frees what setup_rain put on the graphics card, when the program closes.
func _exit_tree() -> void:
	water_texture.texture_rd_rid = RID()
	ground_texture.texture_rd_rid = RID()
	RenderingServer.call_on_render_thread(free_rain)


func free_rain() -> void:
	for rid in [rain_uniforms, rain_pipeline, ground_rd, water_rd, flow_rd,
			layers_upper_rd, layers_lower_rd, layers_sampler, rain_shader]:
		if rid.is_valid():
			rd.free_rid(rid)


## Runs on the render thread: puts back the ground and the water as they were at the start.
func reset_rain() -> void:
	rd.texture_update(ground_rd, 0, heights.to_byte_array())
	rd.texture_update(water_rd, 0, first_water())
	rd.texture_clear(flow_rd, Color(0, 0, 0, 0), 0, 1, 0, 1)


## Q starts and stops the water. E puts everything back and stops, as at the start.
## The Left and Right arrows make the simulation slower and faster.
func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey and event.pressed and not event.echo):
		return
	match event.physical_keycode:
		KEY_Q:
			running = not running
		KEY_E:
			running = false
			RenderingServer.call_on_render_thread(reset_rain)
			rain_step = 0
			step_clock = 0.0
		KEY_B:
			layer_colouring = not layer_colouring
			terrain_material.set_shader_parameter("show_layers", layer_colouring)
		KEY_LEFT:
			speed_index = maxi(speed_index - 1, 0)
		KEY_RIGHT:
			speed_index = mini(speed_index + 1, SPEEDS.size() - 1)


func _process(delta: float) -> void:
	if running:
		step_clock += delta * SPEEDS[speed_index]
		var count := mini(floori(step_clock), MOST_STEPS_PER_FRAME)
		step_clock -= floorf(step_clock)
		if count > 0 and rain_uniforms.is_valid():
			RenderingServer.call_on_render_thread(run_rain_steps.bind(rain_step, count))
			rain_step += count
	update_clock()


## The controls panel in the top left, and the clock panel in the top right showing
## how far the simulation has run.
func add_rain_hud() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	add_controls_panel(layer)

	var panel := PanelContainer.new()
	var box := StyleBoxFlat.new()
	box.bg_color = Color(0, 0, 0, 0.6)
	box.set_corner_radius_all(10)
	box.set_content_margin_all(14)
	panel.add_theme_stylebox_override("panel", box)
	layer.add_child(panel)
	var column := VBoxContainer.new()
	column.custom_minimum_size.x = 300
	panel.add_child(column)
	var caption := Label.new()
	caption.text = "MILLIONS OF YEARS" if ERODE else "SIMULATED HOURS"
	for label in [caption, clock_time, clock_state, clock_step]:
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		column.add_child(label)
	caption.add_theme_font_size_override("font_size", 22)
	caption.add_theme_color_override("font_color", Color(0.6, 0.85, 1.0))
	clock_time.add_theme_font_size_override("font_size", 56)
	clock_state.add_theme_font_size_override("font_size", 22)
	clock_step.add_theme_font_size_override("font_size", 22)
	clock_step.add_theme_color_override("font_color", Color(0.75, 0.75, 0.75))
	panel.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT, Control.PRESET_MODE_MINSIZE, 24)
	panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	update_clock()


## A small panel listing every key, in two groups: flying and water.
func add_controls_panel(layer: CanvasLayer) -> void:
	var panel := PanelContainer.new()
	var box := StyleBoxFlat.new()
	box.bg_color = Color(0, 0, 0, 0.6)
	box.set_corner_radius_all(10)
	box.set_content_margin_all(12)
	panel.add_theme_stylebox_override("panel", box)
	panel.position = Vector2(24, 24)
	layer.add_child(panel)
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 16)
	grid.add_theme_constant_override("v_separation", 2)
	panel.add_child(grid)
	var rows := [
		["FLYING", ""],
		["W / S", "nose down / up"],
		["A / D", "roll left / right, to turn"],
		["Up / Down", "faster / slower"],
		["Space", "level off"],
		["R", "back to the start"],
		["", ""],
		["EROSION" if ERODE else "WATER", ""],
		["Q", "start / stop"],
		["E", "reset"],
		["B", "rock colours / layer colours"],
		["Left / Right", "slower / faster"],
		["", ""],
		["Esc", "quit"],
	]
	for row in rows:
		var key := Label.new()
		var action := Label.new()
		key.text = row[0]
		action.text = row[1]
		key.add_theme_font_size_override("font_size", 18)
		action.add_theme_font_size_override("font_size", 18)
		if row[1] == "" and row[0] != "":
			key.add_theme_color_override("font_color", Color(0.6, 0.85, 1.0))   # a heading
		else:
			key.add_theme_color_override("font_color", Color(1.0, 0.85, 0.4))   # a key
		grid.add_child(key)
		grid.add_child(action)


## The clock: the time, whether the simulation is running and how fast, and the step
## count. With ERODE on the time is in millions of years, and the last line says
## whether it is a wet period; without, the time is the water's own, in hours.
func update_clock() -> void:
	var speed := SPEEDS[speed_index]
	var state := "RUNNING" if running else "STOPPED"
	if ERODE:
		clock_time.text = "%.2f Myr" % (rain_step * YEARS_PER_STEP / 1e6)
		clock_state.text = "%s   %d steps/s" % [state, speed]
		clock_step.text = "%s   step %s" % [
			"WET PERIOD" if is_wet(rain_step) else "dry", format_thousands(rain_step)]
		clock_step.add_theme_color_override("font_color",
			Color(0.6, 0.85, 1.0) if is_wet(rain_step) else Color(0.75, 0.75, 0.75))
	else:
		clock_time.text = "%.1f h" % (rain_step * TIME_STEP / 3600.0)
		clock_state.text = "%s   %d steps/s  (%dx real time)" % [
			state, speed, roundi(speed * TIME_STEP)]
		clock_step.text = "step %s" % format_thousands(rain_step)
	clock_state.add_theme_color_override("font_color",
		Color(0.5, 1.0, 0.5) if running else Color(1.0, 0.8, 0.3))


func format_thousands(n: int) -> String:
	var digits := str(n)
	var out := ""
	for i in digits.length():
		if i > 0 and (digits.length() - i) % 3 == 0:
			out += ","
		out += digits[i]
	return out


func height_at(col: int, row: int) -> float:
	return heights[clampi(row, 0, rows - 1) * cols + clampi(col, 0, cols - 1)]


## Builds the mesh for a block of samples: w columns and h rows, starting at (col0, row0).
func build_mesh(col0: int, row0: int, w: int, h: int) -> ArrayMesh:
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var indices := PackedInt32Array()
	vertices.resize(w * h)
	normals.resize(w * h)
	indices.resize((w - 1) * (h - 1) * 6)

	# One vertex per sample. The normal comes from the slope to the four neighbours.
	var v := 0
	for row in range(row0, row0 + h):
		for col in range(col0, col0 + w):
			vertices[v] = Vector3(col, height_at(col, row), row)
			normals[v] = Vector3(
				height_at(col - 1, row) - height_at(col + 1, row),
				2.0,
				height_at(col, row - 1) - height_at(col, row + 1)).normalized()
			v += 1

	# Two triangles per square of four neighbouring samples.
	var i := 0
	for r in h - 1:
		for c in w - 1:
			var a := r * w + c  # north-west corner
			var b := a + 1      # north-east
			var d := a + w      # south-west
			var e := d + 1      # south-east
			indices[i] = a
			indices[i + 1] = b
			indices[i + 2] = e
			indices[i + 3] = a
			indices[i + 4] = e
			indices[i + 5] = d
			i += 6

	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


func add_light() -> void:
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-35, -60, 0)
	add_child(sun)

	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color(0.55, 0.7, 0.9)
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color(1, 1, 1)
	environment.ambient_light_energy = 0.3
	var world := WorldEnvironment.new()
	world.environment = environment
	add_child(world)


## Where the river leaves the map (column, row): the notch in the west edge.
const NOTCH := Vector2i(0, 1721)

## The plane starts just west of the notch, 300 m above the plateau there, facing
## east up the river with its nose a little down. It starts at rest: Up arrow to move.
func add_camera() -> void:
	var plane := Camera3D.new()
	plane.set_script(preload("res://scripts/plane.gd"))
	plane.position = Vector3(NOTCH.x - 20.0,
		height_at(NOTCH.x + 5, NOTCH.y) + 300.0 / 30.0 * EXAGGERATION, NOTCH.y)
	plane.rotation_degrees = Vector3(-12.0, -90.0, 0.0)
	plane.speed = 0.0
	plane_start = plane.position
	plane.metres_per_unit_up = 30.0 / EXAGGERATION
	plane.minimap_texture = ground_texture
	plane.minimap_material = make_minimap_material()
	plane.map_size = Vector2(cols, rows)
	add_child(plane)


## The minimap shows the ground heights straight from the graphics card, so it
## changes as the ground is cut. minimap.gdshader turns a height into a colour:
## low ground blue, high ground red, like the RdBu_r colormap of the Week 5 notebook.
## The lowest colour is the base level when ERODE is on, as the ground can sink to it.
func make_minimap_material() -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = preload("res://shaders/minimap.gdshader")
	var floor_height := lowest
	if ERODE:
		floor_height = minf(lowest, BASE_LEVEL_METRES / 30.0 * EXAGGERATION)
	material.set_shader_parameter("lowest", floor_height)
	material.set_shader_parameter("highest", highest)
	material.set_shader_parameter("water", water_texture)
	material.set_shader_parameter("water_shows", SURFACE_METRES / 30.0 * EXAGGERATION)
	return material


## For checking the picture from the command line: godot --path . -- --shot
## With --steps=20000 as well, it runs that many steps first.
func save_screenshot() -> void:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--steps="):
			var wanted := int(argument.trim_prefix("--steps="))
			while rain_step < wanted:
				var count := mini(200, wanted - rain_step)
				RenderingServer.call_on_render_thread(run_rain_steps.bind(rain_step, count))
				rain_step += count
				await get_tree().process_frame
	for n in 10:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("user://shot.png")
	print("Saved ", ProjectSettings.globalize_path("user://shot.png"))
	get_tree().quit()
