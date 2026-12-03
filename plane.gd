extends Camera3D
## A camera that flies like a plane. It always moves the way its nose points.
##
##   W / S          nose down / nose up   (like pushing and pulling a stick)
##   A / D          roll left / right     (banking makes the plane turn)
##   Q / E          rudder left / right
##   Up / Down      more / less throttle
##   Space          level off
##   R              back to the start
##   Esc            quit

const PITCH_RATE := 0.9   # radians per second
const ROLL_RATE := 1.6
const YAW_RATE := 0.5
const BANK_TURN_RATE := 0.8   # how fast a full 90 degree bank turns the plane
const MAX_SPEED := 100.0      # Godot units per second; one unit is 30 m, so 3000 m/s
const THROTTLE_RATE := 10.0   # how fast the speed changes: 300 m/s each second

var speed := 10.0             # 300 m/s, a little faster than an airliner
var metres_per_unit_up := 30.0   # main.gd lowers this when heights are exaggerated
var start := Transform3D()
var speed_readout: Label
var altitude_readout: Label
var heading_readout: Label

# The minimap: main.gd sets the picture and the size of the terrain it covers.
var minimap_texture: Texture2D
var map_size := Vector2(1, 1)   # columns and rows of the terrain, in Godot units
var marker: Control


func _ready() -> void:
	far = 10000.0
	start = transform
	make_hud()


## The HUD: a dark panel at the bottom of the screen with three readouts,
## and the list of keys in the top left corner.
func make_hud() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)

	var panel := PanelContainer.new()
	var box := StyleBoxFlat.new()
	box.bg_color = Color(0, 0, 0, 0.6)
	box.set_corner_radius_all(10)
	box.set_content_margin_all(14)
	panel.add_theme_stylebox_override("panel", box)
	layer.add_child(panel)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 24)
	panel.add_child(row)
	speed_readout = add_readout(row, "SPEED  m/s")
	altitude_readout = add_readout(row, "ALTITUDE  m")
	heading_readout = add_readout(row, "HEADING")
	panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM, Control.PRESET_MODE_MINSIZE, 24)
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.grow_vertical = Control.GROW_DIRECTION_BEGIN

	var keys := Label.new()
	keys.text = "W/S pitch   A/D roll   Q/E rudder   Up/Down throttle   Space level   R restart   Esc quit"
	keys.position = Vector2(16, 12)
	keys.add_theme_font_size_override("font_size", 20)
	keys.add_theme_color_override("font_outline_color", Color.BLACK)
	keys.add_theme_constant_override("outline_size", 6)
	layer.add_child(keys)

	if minimap_texture:
		make_minimap(layer)


## The minimap: the elevation picture in the lower right corner, north at the top,
## with an arrow showing where the plane is and which way it is flying.
func make_minimap(layer: CanvasLayer) -> void:
	var frame := PanelContainer.new()
	var box := StyleBoxFlat.new()
	box.bg_color = Color(0, 0, 0, 0.6)
	box.set_corner_radius_all(10)
	box.set_content_margin_all(8)
	frame.add_theme_stylebox_override("panel", box)
	layer.add_child(frame)
	var picture := TextureRect.new()
	picture.texture = minimap_texture
	picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	picture.stretch_mode = TextureRect.STRETCH_SCALE
	picture.custom_minimum_size = Vector2(320, 320 * map_size.y / map_size.x)
	frame.add_child(picture)
	marker = Control.new()
	marker.set_anchors_preset(Control.PRESET_FULL_RECT)
	marker.draw.connect(draw_marker)
	picture.add_child(marker)
	frame.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT, Control.PRESET_MODE_MINSIZE, 24)
	frame.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	frame.grow_vertical = Control.GROW_DIRECTION_BEGIN


## Draws the plane on the minimap as a yellow arrow. East is right and south is down,
## the same as the columns and rows of the data.
func draw_marker() -> void:
	var where := Vector2(position.x, position.z) / map_size * marker.size
	where = where.clamp(Vector2.ZERO, marker.size)   # stay visible when off the map
	var nose := Vector2(-basis.z.x, -basis.z.z)
	nose = nose.normalized() if nose.length() > 0.01 else Vector2.UP
	var wing := nose.orthogonal()
	# A ring around the plane, pulsing once a second, to catch the eye.
	var pulse := 0.5 + 0.5 * sin(Time.get_ticks_msec() / 1000.0 * TAU)
	marker.draw_arc(where, 30 + 6 * pulse, 0, TAU, 48, Color.BLACK, 6.0, true)
	marker.draw_arc(where, 30 + 6 * pulse, 0, TAU, 48, Color.WHITE, 3.0, true)
	# The arrow: bright green, which is not a colour of the map, with a thick black edge.
	var arrow := PackedVector2Array([
		where + nose * 26, where - nose * 16 + wing * 15,
		where - nose * 6, where - nose * 16 - wing * 15])
	marker.draw_colored_polygon(arrow, Color(0.2, 1.0, 0.2))
	arrow.append(arrow[0])
	arrow.append(arrow[1])
	marker.draw_polyline(arrow, Color.BLACK, 4.0, true)


## One readout: a small caption with a large number under it. Returns the number's label.
func add_readout(row: HBoxContainer, caption_text: String) -> Label:
	var column := VBoxContainer.new()
	column.custom_minimum_size.x = 240
	row.add_child(column)
	var caption := Label.new()
	caption.text = caption_text
	caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	caption.add_theme_font_size_override("font_size", 22)
	caption.add_theme_color_override("font_color", Color(0.6, 0.85, 1.0))
	column.add_child(caption)
	var value := Label.new()
	value.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	value.add_theme_font_size_override("font_size", 56)
	column.add_child(value)
	return value


func pressed(key: Key) -> float:
	return 1.0 if Input.is_physical_key_pressed(key) else 0.0


func _process(delta: float) -> void:
	if Input.is_physical_key_pressed(KEY_ESCAPE):
		get_tree().quit()
	if Input.is_physical_key_pressed(KEY_R):
		transform = start

	var pitch := pressed(KEY_S) - pressed(KEY_W)   # positive is nose up
	var roll := pressed(KEY_D) - pressed(KEY_A)    # positive is right wing down
	var yaw := pressed(KEY_Q) - pressed(KEY_E)     # positive is nose left
	rotate_object_local(Vector3.RIGHT, pitch * PITCH_RATE * delta)
	rotate_object_local(Vector3.FORWARD, roll * ROLL_RATE * delta)
	rotate_object_local(Vector3.UP, yaw * YAW_RATE * delta)

	# A banked plane turns toward its low wing. basis.x is the right wing;
	# its y is positive when the right wing is high, which is a left turn.
	rotate(Vector3.UP, basis.x.y * BANK_TURN_RATE * delta)

	if Input.is_physical_key_pressed(KEY_SPACE):
		level_off(delta)
	transform = transform.orthonormalized()

	speed += (pressed(KEY_UP) - pressed(KEY_DOWN)) * THROTTLE_RATE * delta
	speed = clampf(speed, 0.0, MAX_SPEED)
	position += -basis.z * speed * delta

	var heading := fposmod(rad_to_deg(atan2(-basis.z.x, basis.z.z)), 360.0)
	if marker:
		marker.queue_redraw()
	var compass := ["N", "NE", "E", "SE", "S", "SW", "W", "NW"]
	speed_readout.text = "%d" % roundf(speed * 30.0)
	altitude_readout.text = "%d" % roundf(position.y * metres_per_unit_up)
	heading_readout.text = "%03d° %s" % [
		int(roundf(heading)) % 360, compass[int(roundf(heading / 45.0)) % 8]]


## Eases the plane back to wings level and nose on the horizon, keeping its heading.
func level_off(delta: float) -> void:
	var forward := -basis.z
	forward.y = 0.0
	if forward.length() < 0.01:
		return
	var level := Basis.looking_at(forward.normalized(), Vector3.UP)
	basis = basis.orthonormalized().slerp(level, minf(1.0, 3.0 * delta))
