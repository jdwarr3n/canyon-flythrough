extends Node3D
## layer-viz: fly over the real canyon and see its rock layers, as estimated from the
## steepness of the walls by tools/fit_layers.py. The layers can be peeled off one at
## a time from the top.
##
## Run it from the repository folder with:  godot --path . scenes/layer_viz.tscn
## or open scenes/layer_viz.tscn in the Godot editor and press F6.
##
##   Right / Left   peel a layer off / put one back
##   0 to 5         peel that many layers
##   G              the outline of the ground that was peeled away, on / off
##   B              steps through the six surfaces, one at a time, then none: the
##                  top of the uppermost layer, then the five boundaries between
##                  layers. A line in the legend marks the one shown.
##   F              everything as wireframe, on / off
## Flying is as in the main flythrough: see plane.gd.
##
## One Godot unit is one sample of the data: 30 m on the ground and 30 m of height.

const DEM_FILE := "res://dems/grand_canyon/gc_dem.bin"
const LAYERS_FILE := "res://dems/grand_canyon/gc_layers.bin"
const TILE := 250                     # the terrain is built in tiles this many samples across
const HEIGHT_SCALE := 1.0 / 300.0     # heights in the file are decimetres
const OUTLINE_STEP := 5               # the outline of the peeled ground has a line every 150 m
const SHEET_STEP := 1                 # a surface's mesh has a line at every one of its own samples: 300 m
const SHEET_LINE_WIDTH := 1.0         # how wide those lines are drawn, in Godot units
const SHEET_LIGHTER := 0.35           # how far a mesh's colour is lightened from its layer's colour
const CULL_MARGIN := 70.0             # peeling moves the ground down after the meshes are made

## The six layers, top to bottom: a letter, the published formations at about that
## depth, what the layer looks like in the canyon, and its colour here.
const LAYERS := [
	["A", "Kaibab and Toroweap", "rim cap", Color(0.80, 0.76, 0.62)],
	["B", "Coconino Sandstone", "upper cliff", Color(0.95, 0.89, 0.62)],
	["C", "Hermit and upper Supai", "the bench", Color(0.72, 0.28, 0.20)],
	["D", "Lower Supai and Redwall", "main cliff", Color(0.86, 0.52, 0.24)],
	["E", "Muav and Bright Angel", "ledge", Color(0.50, 0.58, 0.36)],
	["F", "Tapeats and basement", "inner gorge", Color(0.34, 0.26, 0.34)],
]

var cols := 0
var rows := 0
var heights := PackedFloat32Array()   # the real ground, in Godot units
var highest := -INF
var layer_cols := 0
var layer_rows := 0
var surfaces: Array[PackedFloat32Array] = []   # six surfaces, in Godot units, on the coarse grid
var upper_texture: ImageTexture       # surfaces 0 to 3, for the shaders
var lower_texture: ImageTexture       # surfaces 4 and 5

var peeled := 0            # how many layers are taken off the top
var outline_on := true
var sheets_shown := 0      # 0 none; 1 to 6: the top of layer A, B, C, D, E or F
var terrain_material := ShaderMaterial.new()
var outline_material := ShaderMaterial.new()
var outline: MeshInstance3D
var sheets: Array[MeshInstance3D] = []   # sheets[n] is the top of layer n, as a grid of wide lines
var legend_lines: Array[ColorRect] = []  # legend_lines[n] is the line above layer n's row in the legend
var legend_rows: Array = []           # for each layer, its labels in the legend
var state_label := Label.new()
var plane: Camera3D


func _init() -> void:
	# Must be set before any mesh is made, or the F key has no wireframes to show.
	RenderingServer.set_debug_generate_wireframes(true)


func _ready() -> void:
	DisplayServer.window_set_title("layer-viz")
	load_heights()
	load_layers()
	make_materials()
	add_light()
	add_camera()
	add_panels()
	add_outline()
	add_sheets()
	show_state()
	await build_terrain()
	if "--shot" in OS.get_cmdline_user_args():
		save_screenshot()


func load_heights() -> void:
	var file := FileAccess.open(DEM_FILE, FileAccess.READ)
	cols = file.get_32()
	rows = file.get_32()
	var raw := file.get_buffer(cols * rows * 2)
	heights.resize(cols * rows)
	for i in cols * rows:
		heights[i] = raw.decode_u16(i * 2) * HEIGHT_SCALE
		highest = maxf(highest, heights[i])


## Reads the six surfaces and puts them in two textures for the shaders: four in the
## red, green, blue and alpha of one, two in the red and green of the other.
func load_layers() -> void:
	var file := FileAccess.open(LAYERS_FILE, FileAccess.READ)
	layer_cols = file.get_32()
	layer_rows = file.get_32()
	var count := file.get_32()
	assert(count == 6, "layer-viz expects six surfaces")
	var size := layer_cols * layer_rows
	for n in count:
		var metres := file.get_buffer(size * 4).to_float32_array()
		for i in size:
			metres[i] /= 30.0
		surfaces.append(metres)
	var upper := PackedFloat32Array()
	var lower := PackedFloat32Array()
	upper.resize(size * 4)
	lower.resize(size * 2)
	for i in size:
		for n in 4:
			upper[i * 4 + n] = surfaces[n][i]
		lower[i * 2] = surfaces[4][i]
		lower[i * 2 + 1] = surfaces[5][i]
	upper_texture = ImageTexture.create_from_image(Image.create_from_data(
		layer_cols, layer_rows, false, Image.FORMAT_RGBAF, upper.to_byte_array()))
	lower_texture = ImageTexture.create_from_image(Image.create_from_data(
		layer_cols, layer_rows, false, Image.FORMAT_RGF, lower.to_byte_array()))


func make_materials() -> void:
	var colours := PackedColorArray()
	for layer in LAYERS:
		colours.append(layer[3])
	terrain_material.shader = preload("res://shaders/layer_viz.gdshader")
	terrain_material.set_shader_parameter("colours", colours)
	outline_material.shader = preload("res://shaders/layer_wire.gdshader")
	outline_material.set_shader_parameter("colour", Color(1, 1, 1, 0.55))
	outline_material.set_shader_parameter("hide_below", true)
	for material in [terrain_material, outline_material]:
		material.set_shader_parameter("upper", upper_texture)
		material.set_shader_parameter("lower", lower_texture)
		material.set_shader_parameter("map_size", Vector2(cols, rows))


func height_at(col: int, row: int) -> float:
	return heights[clampi(row, 0, rows - 1) * cols + clampi(col, 0, cols - 1)]


## The height of surface number n at a sample of the terrain: the nearest coarse sample.
func surface_at(n: int, col: int, row: int) -> float:
	var c := clampi(col * layer_cols / cols, 0, layer_cols - 1)
	var r := clampi(row * layer_rows / rows, 0, layer_rows - 1)
	return surfaces[n][r * layer_cols + c]


## The layer a height is in, at a sample of the terrain: 0 is the top layer.
func layer_at(height: float, col: int, row: int) -> int:
	var layer := 0
	for n in range(1, 6):
		if surface_at(n, col, row) > height - 1.0 / 30.0:
			layer = n
	return layer


## Builds the real terrain one tile per frame, nearest the plane first, as main.gd does.
func build_terrain() -> void:
	var corners: Array[Vector2i] = []
	for row0 in range(0, rows - 1, TILE):
		for col0 in range(0, cols - 1, TILE):
			corners.append(Vector2i(col0, row0))
	var plane_at := Vector2(plane.position.x, plane.position.z)
	corners.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		return (Vector2(a) + Vector2(TILE, TILE) / 2.0).distance_squared_to(plane_at) \
			< (Vector2(b) + Vector2(TILE, TILE) / 2.0).distance_squared_to(plane_at))
	for corner in corners:
		var tile := MeshInstance3D.new()
		tile.mesh = build_mesh(corner.x, corner.y,
			mini(TILE + 1, cols - corner.x), mini(TILE + 1, rows - corner.y))
		tile.material_override = terrain_material
		tile.extra_cull_margin = CULL_MARGIN
		add_child(tile)
		await get_tree().process_frame


## The mesh for a block of samples: one vertex per sample, two triangles per square.
func build_mesh(col0: int, row0: int, w: int, h: int) -> ArrayMesh:
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var indices := PackedInt32Array()
	vertices.resize(w * h)
	normals.resize(w * h)
	indices.resize((w - 1) * (h - 1) * 6)
	var v := 0
	for row in range(row0, row0 + h):
		for col in range(col0, col0 + w):
			vertices[v] = Vector3(col, height_at(col, row), row)
			normals[v] = Vector3(
				height_at(col - 1, row) - height_at(col + 1, row),
				2.0,
				height_at(col, row - 1) - height_at(col, row + 1)).normalized()
			v += 1
	var i := 0
	for r in h - 1:
		for c in w - 1:
			var a := r * w + c
			indices[i] = a
			indices[i + 1] = a + 1
			indices[i + 2] = a + w + 1
			indices[i + 3] = a
			indices[i + 4] = a + w + 1
			indices[i + 5] = a + w
			i += 6
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


## A grid of lines through the given points: w across and h down, row by row.
func build_grid(points: PackedVector3Array, w: int, h: int) -> ArrayMesh:
	var indices := PackedInt32Array()
	for r in h:
		for c in w:
			if c + 1 < w:
				indices.append(r * w + c)
				indices.append(r * w + c + 1)
			if r + 1 < h:
				indices.append(r * w + c)
				indices.append((r + 1) * w + c)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_LINES, arrays)
	return mesh


## The outline: the real ground as a grid of lines. Its shader draws only the part
## above the peeled surface, so it shows the rock that peeling took away.
func add_outline() -> void:
	var w := cols / OUTLINE_STEP
	var h := rows / OUTLINE_STEP
	var points := PackedVector3Array()
	points.resize(w * h)
	for r in h:
		for c in w:
			var col := c * OUTLINE_STEP
			var row := r * OUTLINE_STEP
			points[r * w + c] = Vector3(col, height_at(col, row), row)
	outline = MeshInstance3D.new()
	outline.mesh = build_grid(points, w, h)
	outline.material_override = outline_material
	outline.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(outline)


## A grid like build_grid, but each line is a flat ribbon `width` wide, so it shows
## from the air. (A plain line is one pixel wide however close you are.)
func build_ribbon_grid(points: PackedVector3Array, w: int, h: int, width: float) -> ArrayMesh:
	var vertices := PackedVector3Array()
	var indices := PackedInt32Array()
	for r in h:
		for c in w:
			for step: Vector2i in [Vector2i(1, 0), Vector2i(0, 1)]:
				if c + step.x >= w or r + step.y >= h:
					continue
				var a := points[r * w + c]
				var b := points[(r + step.y) * w + c + step.x]
				# Sideways on the ground, at right angles to the line.
				var side := Vector3(b.z - a.z, 0.0, a.x - b.x).normalized() * width / 2.0
				add_quad(vertices, indices, a - side, a + side, b + side, b - side)
	return triangles(vertices, indices)


func add_quad(vertices: PackedVector3Array, indices: PackedInt32Array,
		a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> void:
	var first := vertices.size()
	vertices.append_array(PackedVector3Array([a, b, c, d]))
	indices.append_array(PackedInt32Array(
		[first, first + 1, first + 2, first, first + 2, first + 3]))


func triangles(vertices: PackedVector3Array, indices: PackedInt32Array) -> ArrayMesh:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


## The points of surface number n, every `step` of its own samples.
func surface_points(n: int, step: int) -> PackedVector3Array:
	var w := layer_cols / step
	var h := layer_rows / step
	var points := PackedVector3Array()
	points.resize(w * h)
	for r in h:
		for c in w:
			points[r * w + c] = Vector3(
				(c * step + 0.5) * cols / layer_cols,
				surfaces[n][r * step * layer_cols + c * step],
				(r * step + 0.5) * rows / layer_rows)
	return points


## The mesh of surface number n: the top of layer n, complete, as a grid of wide
## lines. Surface 0 is the top of the uppermost layer; the others are the boundaries
## between layers. It is drawn in a lighter shade of the colour of the layer it sits on
## top of, and is hidden where the ground lies over it.
func make_sheet(n: int) -> MeshInstance3D:
	var material := ShaderMaterial.new()
	material.shader = preload("res://shaders/layer_sheet.gdshader")
	material.set_shader_parameter("colour", sheet_colour(n))
	var sheet := MeshInstance3D.new()
	sheet.mesh = build_ribbon_grid(surface_points(n, SHEET_STEP),
		layer_cols / SHEET_STEP, layer_rows / SHEET_STEP, SHEET_LINE_WIDTH)
	sheet.material_override = material
	sheet.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(sheet)
	return sheet


func sheet_colour(n: int) -> Color:
	var colour: Color = LAYERS[n][3]
	return colour.lightened(SHEET_LIGHTER)


## Six places for the meshes. Each mesh is made the first time it is shown, because
## making all six at the start would hold up the program for several seconds.
func add_sheets() -> void:
	sheets.resize(6)


func add_light() -> void:
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-35, -60, 0)
	add_child(sun)
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color(0.55, 0.7, 0.9)
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color(1, 1, 1)
	environment.ambient_light_energy = 0.45
	var world := WorldEnvironment.new()
	world.environment = environment
	add_child(world)


## The same plane as the main flythrough: it starts at the middle of the south edge.
func add_camera() -> void:
	plane = Camera3D.new()
	plane.set_script(preload("res://scripts/plane.gd"))
	plane.position = Vector3(cols / 2.0, highest + 30.0, rows)
	plane.rotation_degrees.x = -12.0
	plane.minimap_texture = make_map()
	plane.map_size = Vector2(cols, rows)
	add_child(plane)


## The minimap: which layer is at the surface, as the ground is now peeled. It is
## made on the coarse grid of the layer surfaces.
func make_map() -> ImageTexture:
	var image := Image.create(layer_cols, layer_rows, false, Image.FORMAT_RGB8)
	for r in layer_rows:
		for c in layer_cols:
			var col := c * cols / layer_cols
			var row := r * rows / layer_rows
			var height := minf(height_at(col, row), surface_at(peeled, col, row)) if peeled > 0 \
				else height_at(col, row)
			image.set_pixel(c, r, LAYERS[layer_at(height, col, row)][3])
	return ImageTexture.create_from_image(image)


func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey and event.pressed and not event.echo):
		return
	var key: int = event.physical_keycode
	if key == KEY_RIGHT:
		peeled = mini(peeled + 1, 5)
	elif key == KEY_LEFT:
		peeled = maxi(peeled - 1, 0)
	elif key >= KEY_0 and key <= KEY_5:
		peeled = key - KEY_0
	elif key == KEY_G:
		outline_on = not outline_on
	elif key == KEY_B:
		sheets_shown = (sheets_shown + 1) % 7
	elif key == KEY_F:
		var viewport := get_viewport()
		viewport.debug_draw = Viewport.DEBUG_DRAW_DISABLED \
			if viewport.debug_draw == Viewport.DEBUG_DRAW_WIREFRAME else Viewport.DEBUG_DRAW_WIREFRAME
	else:
		return
	show_state()
	plane.minimap_texture.set_image(make_map().get_image())


## Puts the peeling and the switches into the shaders, the lines and the legend.
func show_state() -> void:
	terrain_material.set_shader_parameter("peeled", peeled)
	outline_material.set_shader_parameter("peeled", peeled)
	outline.visible = outline_on and peeled > 0
	# One surface is shown at a time, or none. The legend has a line above the row of
	# the layer whose top it is, in the same colour as the mesh.
	for n in sheets.size():
		var shown := n + 1 == sheets_shown
		if shown and sheets[n] == null:
			sheets[n] = make_sheet(n)
		if sheets[n] != null:
			sheets[n].visible = shown
		legend_lines[n].color = sheet_colour(n) if shown else Color(0, 0, 0, 0)
	for n in legend_rows.size():
		var gone := n < peeled
		for label: Label in legend_rows[n]:
			label.add_theme_color_override("font_color",
				Color(0.5, 0.5, 0.5) if gone else Color(1, 1, 1))
		legend_rows[n][3].text = "peeled" if gone else ("on top" if n == peeled else "")
	state_label.text = "Outline %s." % ("on" if outline_on else "off")


func make_panel() -> PanelContainer:
	var panel := PanelContainer.new()
	var box := StyleBoxFlat.new()
	box.bg_color = Color(0, 0, 0, 0.6)
	box.set_corner_radius_all(10)
	box.set_content_margin_all(12)
	panel.add_theme_stylebox_override("panel", box)
	return panel


func make_label(text: String, size := 18) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", size)
	return label


## The controls in the top left and the legend of layers in the top right.
func add_panels() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)

	var controls := make_panel()
	controls.position = Vector2(24, 24)
	layer.add_child(controls)
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 16)
	grid.add_theme_constant_override("v_separation", 2)
	controls.add_child(grid)
	var keys := [
		["FLYING", ""],
		["W / S", "nose down / up"],
		["A / D", "roll left / right, to turn"],
		["Up / Down", "faster / slower"],
		["Space", "level off"],
		["R", "back to the start"],
		["", ""],
		["LAYERS", ""],
		["Right / Left", "peel a layer off / put one back"],
		["0 to 5", "peel that many layers"],
		["G", "outline of the peeled ground"],
		["B", "next surface: the top of a layer"],
		["F", "everything as wireframe"],
		["", ""],
		["Esc", "quit"],
	]
	for row in keys:
		var key := make_label(row[0])
		key.add_theme_color_override("font_color",
			Color(0.6, 0.85, 1.0) if row[1] == "" else Color(1.0, 0.85, 0.4))
		grid.add_child(key)
		grid.add_child(make_label(row[1]))

	var legend := make_panel()
	layer.add_child(legend)
	var column := VBoxContainer.new()
	legend.add_child(column)
	var title := make_label("ROCK LAYERS, estimated from steepness", 20)
	title.add_theme_color_override("font_color", Color(0.6, 0.85, 1.0))
	column.add_child(title)
	# One row for each layer. Above each row is a thin line, which shows only while
	# the top of that layer is on view.
	var widths := [20, 250, 120, 70]
	for n in LAYERS.size():
		var line := ColorRect.new()
		line.custom_minimum_size.y = 4
		line.color = Color(0, 0, 0, 0)
		column.add_child(line)
		legend_lines.append(line)
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 12)
		column.add_child(row)
		var swatch := ColorRect.new()
		swatch.color = LAYERS[n][3]
		swatch.custom_minimum_size = Vector2(28, 22)
		row.add_child(swatch)
		var labels := [make_label(LAYERS[n][0]), make_label(LAYERS[n][1]),
			make_label(LAYERS[n][2]), make_label("")]
		for i in labels.size():
			labels[i].custom_minimum_size.x = widths[i]
			row.add_child(labels[i])
		legend_rows.append(labels)
	state_label.add_theme_font_size_override("font_size", 18)
	state_label.add_theme_color_override("font_color", Color(1.0, 0.85, 0.4))
	column.add_child(state_label)
	legend.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT, Control.PRESET_MODE_MINSIZE, 24)
	legend.grow_horizontal = Control.GROW_DIRECTION_BEGIN


## For checking the picture from the command line:
##   godot --path . scenes/layer_viz.tscn -- --shot --peel=2
func save_screenshot() -> void:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--peel="):
			peeled = clampi(int(argument.trim_prefix("--peel=")), 0, 5)
		if argument.begins_with("--sheets="):
			sheets_shown = clampi(int(argument.trim_prefix("--sheets=")), 0, 6)
	show_state()
	plane.minimap_texture.set_image(make_map().get_image())
	for n in 10:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("user://layer_viz.png")
	print("Saved ", ProjectSettings.globalize_path("user://layer_viz.png"))
	get_tree().quit()
