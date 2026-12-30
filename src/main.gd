extends Node2D

## RAINLINE playable vertical slice. The game view is deliberately thin: all
## race rules live in race_sim.gd and all art is drawn from primitives.

const TrackData = preload("res://src/track_data.gd")
const RaceSim = preload("res://src/race_sim.gd")
const Hud = preload("res://src/hud.gd")
const Rain = preload("res://src/rain.gd")

enum Mode { MENU, RACE }

const FIXED_DT := 1.0 / 60.0
const CAR_COLORS: Array[Color] = [
	Color("#ff9f43"), Color("#ff4b8b"), Color("#a8e063"),
	Color("#5ce1e6"), Color("#ffd166"), Color("#c77dff"),
]

var track
var race
var mode: int = Mode.MENU
var paused := false
var camera: Camera2D
var hud
var rain_layer
var elapsed := 0.0
var accumulator := 0.0
var fixed_clock := 0.0
var skid_marks: Array[Dictionary] = []
var skid_timer := 0.0
var buildings: Array[Dictionary] = []
var road_polys: Array[PackedVector2Array] = []
var lane_dashes: Array[PackedVector2Array] = []
var palette_seed := 0

var capture_mode := false
var capture_menu := false
var capture_path := ""
var capture_at := 4.0
var capture_done := false
var launch_immediately := false
var capture_finish := false


func _ready() -> void:
	track = TrackData.new()
	_build_city()
	_build_track_visuals()
	_setup_input()
	_setup_camera()
	_setup_layers()
	_parse_args()
	race = RaceSim.new(track)
	if capture_mode:
		if capture_menu:
			mode = Mode.MENU
		else:
			_begin_race()
			race.player_autopilot = true
			if capture_finish:
				_fast_forward_to_result()
	elif launch_immediately:
		_begin_race()
	_update_camera(0.0)
	queue_redraw()


func _setup_input() -> void:
	_add_action("accelerate", [KEY_W, KEY_UP])
	_add_action("brake", [KEY_S, KEY_DOWN])
	_add_action("steer_left", [KEY_A, KEY_LEFT])
	_add_action("steer_right", [KEY_D, KEY_RIGHT])
	_add_action("drift", [KEY_SPACE])
	_add_action("boost", [KEY_SHIFT])
	_add_action("restart", [KEY_R])
	_add_action("pause", [KEY_ESCAPE])
	_add_action("confirm", [KEY_ENTER, KEY_KP_ENTER])


func _add_action(action: String, keys: Array) -> void:
	if InputMap.has_action(action):
		return
	InputMap.add_action(action, 0.2)
	for key in keys:
		var event := InputEventKey.new()
		event.physical_keycode = int(key)
		InputMap.action_add_event(action, event)


func _setup_camera() -> void:
	camera = Camera2D.new()
	camera.position_smoothing_enabled = false
	camera.zoom = Vector2(1.15, 1.15)
	add_child(camera)
	camera.make_current()


func _setup_layers() -> void:
	rain_layer = CanvasLayer.new()
	rain_layer.layer = 1
	add_child(rain_layer)
	var rain_control := Rain.new()
	rain_control.name = "Rain"
	rain_layer.add_child(rain_control)

	var hud_layer := CanvasLayer.new()
	hud_layer.layer = 2
	add_child(hud_layer)
	hud = Hud.new()
	hud.name = "Hud"
	hud.game = self
	hud_layer.add_child(hud)


func _parse_args() -> void:
	for raw_arg in OS.get_cmdline_user_args():
		var arg: String = raw_arg
		if arg.begins_with("--capture="):
			capture_mode = true
			capture_path = arg.trim_prefix("--capture=")
		elif arg.begins_with("--capture-at="):
			capture_at = float(arg.trim_prefix("--capture-at="))
		elif arg == "--menu":
			capture_menu = true
		elif arg == "--finish":
			capture_finish = true
		elif arg == "--autostart":
			launch_immediately = true


func _fast_forward_to_result() -> void:
	var guard := 0
	while race.phase != RaceSim.Phase.FINISHED and guard < 60 * 600:
		race.step(FIXED_DT, {})
		guard += 1
	accumulator = 0.0
	_update_camera(10.0)


func _process(delta: float) -> void:
	elapsed += delta
	var frame_delta := minf(delta, 0.1)

	if mode == Mode.MENU:
		if Input.is_action_just_pressed("confirm"):
			_begin_race()
		_update_camera(frame_delta)
		_maybe_capture_menu()
		queue_redraw()
		return

	if Input.is_action_just_pressed("pause"):
		if race.phase == RaceSim.Phase.FINISHED:
			_go_to_menu()
		else:
			paused = not paused

	if Input.is_action_just_pressed("restart"):
		_begin_race()
	elif race.phase == RaceSim.Phase.FINISHED and Input.is_action_just_pressed("confirm"):
		_begin_race()

	if not paused:
		var input := _read_input()
		accumulator = minf(accumulator + frame_delta, 0.16)
		while accumulator >= FIXED_DT:
			race.step(FIXED_DT, input)
			accumulator -= FIXED_DT
			fixed_clock += FIXED_DT
			if race.phase == RaceSim.Phase.FINISHED:
				break
		_update_skids(frame_delta)

	_update_camera(frame_delta)
	_maybe_capture_race()
	queue_redraw()


func _read_input() -> Dictionary:
	var throttle := 1.0 if Input.is_action_pressed("accelerate") else 0.0
	var brake := 1.0 if Input.is_action_pressed("brake") else 0.0
	var steer := 0.0
	if Input.is_action_pressed("steer_left"):
		steer -= 1.0
	if Input.is_action_pressed("steer_right"):
		steer += 1.0
	var drift := Input.is_action_pressed("drift")
	var boost := Input.is_action_pressed("boost")
	var pads := Input.get_connected_joypads()
	if not pads.is_empty():
		var pad: int = pads[0]
		var axis := Input.get_joy_axis(pad, JOY_AXIS_LEFT_X)
		if absf(axis) > 0.18:
			steer += axis
		if Input.is_joy_button_pressed(pad, JOY_BUTTON_A):
			throttle = 1.0
		if Input.is_joy_button_pressed(pad, JOY_BUTTON_B):
			brake = 1.0
		if Input.is_joy_button_pressed(pad, JOY_BUTTON_X):
			drift = true
		if Input.is_joy_button_pressed(pad, JOY_BUTTON_Y):
			boost = true
	return {
		"throttle": throttle,
		"brake": brake,
		"steer": clampf(steer, -1.0, 1.0),
		"drift": drift,
		"boost": boost,
	}


func _begin_race() -> void:
	race = RaceSim.new(track)
	mode = Mode.RACE
	paused = false
	accumulator = 0.0
	fixed_clock = 0.0
	skid_marks.clear()
	skid_timer = 0.0
	if capture_mode and not capture_menu:
		race.player_autopilot = true


func _go_to_menu() -> void:
	mode = Mode.MENU
	paused = false
	race = RaceSim.new(track)
	accumulator = 0.0
	_clear_skids()


func _clear_skids() -> void:
	skid_marks.clear()


func _update_skids(delta: float) -> void:
	for mark in skid_marks:
		mark["age"] = float(mark["age"]) + delta
	while not skid_marks.is_empty() and float(skid_marks[0]["age"]) > 3.0:
		skid_marks.pop_front()

	if race == null or race.player == null:
		return
	var car = race.player.vehicle
	if car.drifting and car.speed() > 8.0:
		skid_timer += delta
		if skid_timer >= 0.045:
			skid_timer = 0.0
			var forward := Vector2.RIGHT.rotated(car.heading)
			var right := Vector2(-forward.y, forward.x)
			for side in [-0.72, 0.72]:
				var p: Vector2 = car.pos - forward * 1.5 + right * side
				skid_marks.append({"pos": p, "age": 0.0})
				if skid_marks.size() > 90:
					skid_marks.pop_front()
	else:
		skid_timer = 0.0


func _update_camera(delta: float) -> void:
	var target_pos := Vector2.ZERO
	var target_zoom := 1.18
	if mode == Mode.RACE and race != null and race.player != null:
		var car = race.player.vehicle
		target_pos = car.pos + car.velocity * 0.32
		target_zoom = 2.95
	var blend := clampf(delta * 3.2, 0.0, 1.0)
	camera.position = camera.position.lerp(target_pos, blend)
	camera.zoom = camera.zoom.lerp(Vector2(target_zoom, target_zoom), clampf(delta * 2.2, 0.0, 1.0))


func _maybe_capture_menu() -> void:
	if capture_mode and not capture_done and capture_menu and elapsed >= 1.2:
		capture_done = true
		call_deferred("_save_capture")


func _maybe_capture_race() -> void:
	if capture_mode and not capture_done and not capture_menu and race != null and race.race_time >= capture_at:
		capture_done = true
		call_deferred("_save_capture")


func _save_capture() -> void:
	await RenderingServer.frame_post_draw
	var image: Image = get_viewport().get_texture().get_image()
	if image == null or image.is_empty():
		push_error("Screenshot capture returned an empty image.")
		get_tree().quit(2)
		return
	image.save_png(capture_path)
	print("CAPTURED ", capture_path, " ", image.get_size())
	get_tree().quit(0)


func _build_city() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7331
	for gx in range(-12, 13):
		for gy in range(-9, 10):
			if rng.randf() > 0.62:
				continue
			var pos := Vector2(float(gx) * 46.0 + rng.randf_range(-11.0, 11.0), float(gy) * 43.0 + rng.randf_range(-11.0, 11.0))
			var info: Dictionary = track.nearest(pos, -1)
			var size := Vector2(rng.randf_range(13.0, 24.0), rng.randf_range(12.0, 22.0))
			if float(info.distance) < 34.0 + maxf(size.x, size.y) * 0.5:
				continue
			var base := Color(0.04 + rng.randf_range(0.0, 0.018), 0.058 + rng.randf_range(0.0, 0.024), 0.09 + rng.randf_range(0.0, 0.038))
			var windows: Array[Vector2] = []
			var cols := int(size.x / 5.0)
			var rows := int(size.y / 5.0)
			for wx in cols:
				for wy in rows:
					if rng.randf() < 0.24:
						windows.append(Vector2(-size.x * 0.5 + 3.0 + float(wx) * 5.0, -size.y * 0.5 + 3.0 + float(wy) * 5.0))
			buildings.append({
				"pos": pos,
				"size": size,
				"base": base,
				"windows": windows,
				"warm": rng.randf() < 0.42,
			})


func _build_track_visuals() -> void:
	road_polys.clear()
	var left := PackedVector2Array()
	var right := PackedVector2Array()
	for i in track.samples.size():
		var p: Vector2 = track.samples[i]
		var tangent: Vector2 = (track.samples[(i + 1) % track.samples.size()] - track.samples[(i - 1 + track.samples.size()) % track.samples.size()]).normalized()
		var normal := Vector2(-tangent.y, tangent.x)
		left.append(p - normal * TrackData.ROAD_HALF_WIDTH)
		right.append(p + normal * TrackData.ROAD_HALF_WIDTH)
	var shoulder_left := PackedVector2Array()
	var shoulder_right := PackedVector2Array()
	for i in track.samples.size():
		var p: Vector2 = track.samples[i]
		var tangent: Vector2 = (track.samples[(i + 1) % track.samples.size()] - track.samples[(i - 1 + track.samples.size()) % track.samples.size()]).normalized()
		var normal := Vector2(-tangent.y, tangent.x)
		shoulder_left.append(p - normal * TrackData.WALL_HALF_WIDTH)
		shoulder_right.append(p + normal * TrackData.WALL_HALF_WIDTH)
	road_polys.append(shoulder_left + _reversed(shoulder_right))
	road_polys.append(left + _reversed(right))

	lane_dashes.clear()
	var s := 0.0
	while s < track.length:
		var a: Vector2 = track.point_at_s(s)
		var b: Vector2 = track.point_at_s(s + 5.0)
		lane_dashes.append(PackedVector2Array([a, b]))
		s += 12.0


func _reversed(points: PackedVector2Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	for i in range(points.size() - 1, -1, -1):
		out.append(points[i])
	return out


func _draw() -> void:
	if track == null:
		return
	_draw_background()
	_draw_city()
	_draw_track()
	_draw_puddles()
	_draw_skids()
	_draw_cars()


func _draw_background() -> void:
	draw_rect(Rect2(-1400.0, -1000.0, 2800.0, 2000.0), Color("#050811"))
	for i in range(-28, 29):
		draw_line(Vector2(float(i) * 50.0, -1000.0), Vector2(float(i) * 50.0, 1000.0), Color(0.11, 0.16, 0.23, 0.28), 0.8)
	for j in range(-20, 21):
		draw_line(Vector2(-1400.0, float(j) * 50.0), Vector2(1400.0, float(j) * 50.0), Color(0.11, 0.16, 0.23, 0.28), 0.8)
	# A quiet water band far behind the harbour side of the circuit.
	draw_rect(Rect2(360.0, -1000.0, 600.0, 2000.0), Color(0.02, 0.075, 0.11, 0.7))
	for k in 14:
		var y := -900.0 + float(k) * 140.0
		draw_line(Vector2(375.0, y), Vector2(945.0, y + 12.0), Color(0.16, 0.35, 0.45, 0.22), 1.0)


func _draw_city() -> void:
	for building in buildings:
		var pos: Vector2 = building["pos"]
		var size: Vector2 = building["size"]
		var base: Color = building["base"]
		var top_left := Vector2(pos.x - size.x * 0.5, pos.y - size.y * 0.5)
		draw_rect(Rect2(top_left + Vector2(4.0, 4.0), size), Color(0.0, 0.0, 0.0, 0.35))
		draw_rect(Rect2(top_left, size), base)
		draw_rect(Rect2(top_left, Vector2(size.x, 2.0)), base.lightened(0.28))
		draw_rect(Rect2(top_left, Vector2(2.0, size.y)), base.lightened(0.14))
		var window_color := Color(1.0, 0.77, 0.42, 0.58) if bool(building["warm"]) else Color(0.45, 0.8, 1.0, 0.48)
		for w in building["windows"]:
			draw_rect(Rect2(pos + Vector2(w), Vector2(1.7, 2.0)), window_color)


func _draw_track() -> void:
	if road_polys.size() >= 2:
		draw_colored_polygon(road_polys[0], Color("#1e2430"))
		draw_colored_polygon(road_polys[1], Color("#272e3c"))
	for dash in lane_dashes:
		draw_line(dash[0], dash[1], Color(0.78, 0.82, 0.88, 0.42), 0.48)
	_draw_polyline_closed(track, TrackData.ROAD_HALF_WIDTH - 0.6, Color(0.72, 0.79, 0.88, 0.78), 0.5)
	_draw_polyline_closed(track, TrackData.WALL_HALF_WIDTH, Color(0.95, 0.38, 0.32, 0.78), 0.38)
	_draw_polyline_closed(track, TrackData.WALL_HALF_WIDTH + 0.5, Color(0.43, 0.83, 0.92, 0.22), 0.22)
	# Checkpoint bars visually explain why a shortcut is not an option.
	for i in track.gates.size():
		var center: Vector2 = track.point_at_s(track.gates[i])
		var normal: Vector2 = track.normal_at_s(track.gates[i])
		draw_line(center - normal * TrackData.ROAD_HALF_WIDTH, center + normal * TrackData.ROAD_HALF_WIDTH, Color(0.36, 0.88, 0.9, 0.14), 1.0)
		draw_circle(center - normal * TrackData.ROAD_HALF_WIDTH, 0.75, Color(0.36, 0.88, 0.9, 0.65))
		draw_circle(center + normal * TrackData.ROAD_HALF_WIDTH, 0.75, Color(0.36, 0.88, 0.9, 0.65))
	_draw_start_line()


func _draw_polyline_closed(tr, offset: float, color: Color, width: float) -> void:
	var pts := PackedVector2Array()
	for i in tr.samples.size():
		var p: Vector2 = tr.samples[i]
		var tangent: Vector2 = (tr.samples[(i + 1) % tr.samples.size()] - tr.samples[(i - 1 + tr.samples.size()) % tr.samples.size()]).normalized()
		var normal := Vector2(-tangent.y, tangent.x)
		pts.append(p + normal * offset)
	pts.append(pts[0])
	draw_polyline(pts, color, width, true)


func _draw_start_line() -> void:
	var center: Vector2 = track.point_at_s(0.0)
	var tangent: Vector2 = track.tangent_at_s(0.0)
	draw_set_transform(center, tangent.angle(), Vector2.ONE)
	var tile := 1.5
	var rows := 12
	for row in rows:
		for col in 2:
			var color := Color(0.92, 0.95, 1.0) if (row + col) % 2 == 0 else Color(0.035, 0.04, 0.055)
			draw_rect(Rect2(-0.75 + float(col) * 0.75, -TrackData.ROAD_HALF_WIDTH + float(row) * tile, 0.75, tile), color)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _draw_puddles() -> void:
	for p in track.puddles:
		var center: Vector2 = track.point_with_offset(float(p["s"]), float(p["offset"]))
		var radius: float = float(p["radius"])
		draw_circle(center, radius, Color(0.18, 0.48, 0.62, 0.16))
		draw_circle(center + Vector2(radius * 0.35, radius * 0.18), radius * 0.52, Color(0.27, 0.65, 0.8, 0.13))
		draw_arc(center, radius, 0.2, PI * 1.2, 20, Color(0.55, 0.85, 0.96, 0.23), 0.16)


func _draw_skids() -> void:
	for mark in skid_marks:
		var age: float = float(mark["age"])
		var alpha := clampf(1.0 - age / 3.0, 0.0, 1.0) * 0.26
		draw_circle(mark["pos"], 0.18, Color(0.01, 0.015, 0.02, alpha))


func _draw_cars() -> void:
	if race == null:
		return
	for racer in race.racers:
		var car = racer.vehicle
		var color: Color = CAR_COLORS[int(racer.id) % CAR_COLORS.size()]
		_draw_car(car.pos, car.heading, color, bool(racer.is_player), car.drifting)


func _draw_car(pos: Vector2, heading: float, color: Color, is_player: bool, drifting: bool) -> void:
	draw_set_transform(pos, heading, Vector2(1.22, 1.22))
	# Headlight wash.
	draw_colored_polygon(
		PackedVector2Array([Vector2(2.2, -0.55), Vector2(15.0, -3.3), Vector2(15.0, 3.3), Vector2(2.2, 0.55)]),
		Color(0.75, 0.87, 1.0, 0.055)
	)
	# Ground shadow.
	_draw_polygon([Vector2(-2.55, -0.85), Vector2(2.1, -0.85), Vector2(2.65, 0.0), Vector2(2.1, 0.85), Vector2(-2.55, 0.85)], Color(0.0, 0.0, 0.0, 0.38))
	# Wheels.
	for x in [-1.55, 1.35]:
		for y in [-1.04, 1.04]:
			draw_rect(Rect2(float(x) - 0.48, float(y) - 0.2, 0.96, 0.4), Color(0.012, 0.016, 0.022))
	# Body.
	var body := [Vector2(2.45, -0.55), Vector2(2.15, -0.95), Vector2(-1.7, -0.95), Vector2(-2.45, -0.58), Vector2(-2.45, 0.58), Vector2(-1.7, 0.95), Vector2(2.15, 0.95), Vector2(2.45, 0.55)]
	_draw_polygon(body, color.darkened(0.25))
	_draw_closed_outline(body, Color(0.01, 0.015, 0.02, 0.9), 0.2)
	draw_rect(Rect2(-1.9, -0.17, 4.1, 0.34), Color(1.0, 1.0, 1.0, 0.16))
	# Windscreen and roof.
	_draw_polygon([Vector2(0.35, -0.65), Vector2(1.15, -0.45), Vector2(1.15, 0.45), Vector2(0.35, 0.65)], Color(0.27, 0.54, 0.66, 0.82))
	draw_rect(Rect2(-1.15, -0.58, 1.2, 1.16), Color(0.02, 0.025, 0.035, 0.7))
	draw_rect(Rect2(-1.15, -0.58, 1.2, 0.16), color.lightened(0.2))
	# Lamps.
	draw_circle(Vector2(2.38, -0.58), 0.18, Color(1.0, 0.94, 0.72, 0.96))
	draw_circle(Vector2(2.38, 0.58), 0.18, Color(1.0, 0.94, 0.72, 0.96))
	draw_circle(Vector2(-2.4, -0.55), 0.12, Color(1.0, 0.18, 0.22, 0.9))
	draw_circle(Vector2(-2.4, 0.55), 0.12, Color(1.0, 0.18, 0.22, 0.9))
	if drifting:
		draw_arc(Vector2(-1.9, 0.0), 1.2, 0.2, 2.9, 12, Color(0.65, 0.9, 1.0, 0.32), 0.25)
	if is_player:
		# A crisp cyan outline keeps the player readable in traffic.
		_draw_closed_outline(body, Color(0.62, 1.0, 1.0, 0.95), 0.14)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _draw_polygon(points: Array, color: Color) -> void:
	var packed := PackedVector2Array()
	for p in points:
		packed.append(p)
	draw_colored_polygon(packed, color)


func _draw_closed_outline(points: Array, color: Color, width: float) -> void:
	var packed := PackedVector2Array()
	for p in points:
		packed.append(p)
	packed.append(points[0])
	draw_polyline(packed, color, width, true)


func is_menu() -> bool:
	return mode == Mode.MENU


func is_paused() -> bool:
	return paused
