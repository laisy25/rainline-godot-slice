extends Control

## Screen-space HUD and menu/result overlays. The world is drawn by main.gd;
## this layer only reads the public race model and never changes its state.

const RaceSim = preload("res://src/race_sim.gd")
const TrackData = preload("res://src/track_data.gd")

const CAR_COLORS: Array[Color] = [
	Color("#ff9f43"), Color("#ff4b8b"), Color("#a8e063"),
	Color("#5ce1e6"), Color("#ffd166"), Color("#c77dff"),
]
const INK := Color("#f4f7ff")
const DIM := Color("#93a4bf")
const CYAN := Color("#5ce1e6")
const AMBER := Color("#ffb347")
const RED := Color("#ff5d68")
const PANEL := Color(0.025, 0.045, 0.075, 0.84)

var game
var font: Font
var map_points := PackedVector2Array()
var map_rect := Rect2()
var map_scale := 1.0
var map_origin := Vector2.ZERO
var minimap_ready := false


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	font = ThemeDB.fallback_font
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


func _process(_delta: float) -> void:
	queue_redraw()


func _draw() -> void:
	if game == null:
		return
	var vp := get_viewport_rect().size
	if game.is_menu():
		_draw_menu(vp)
		return
	_draw_race_hud(vp)
	if game.is_paused():
		_draw_pause_overlay(vp)
	elif game.race.phase == RaceSim.Phase.FINISHED:
		_draw_results(vp)


func _text(text: String, x: float, y: float, font_size: int, color: Color, align: int = HORIZONTAL_ALIGNMENT_LEFT, width: float = -1.0) -> void:
	draw_string(font, Vector2(x, y), text, align, width, font_size, color)


func _panel_rect(rect: Rect2, accent: Color = CYAN) -> void:
	draw_rect(rect, PANEL)
	draw_rect(Rect2(rect.position, Vector2(rect.size.x, 2.0)), Color(accent, 0.55))
	draw_rect(Rect2(rect.position + Vector2(0.0, rect.size.y - 2.0), Vector2(rect.size.x, 2.0)), Color(0.45, 0.58, 0.76, 0.2))


func _draw_menu(vp: Vector2) -> void:
	draw_rect(Rect2(Vector2.ZERO, vp), Color(0.006, 0.01, 0.02, 0.66))
	draw_rect(Rect2(0.0, 0.0, vp.x, 6.0), Color(CYAN, 0.7))
	_text("NIGHT HARBOUR LEAGUE  /  ROUND 07", 0.0, 122.0, 20, Color(DIM, 0.95), HORIZONTAL_ALIGNMENT_CENTER, vp.x)
	_text("RAINLINE", 0.0, 240.0, 108, INK, HORIZONTAL_ALIGNMENT_CENTER, vp.x)
	draw_line(Vector2(vp.x * 0.24, 268.0), Vector2(vp.x * 0.76, 268.0), Color(CYAN, 0.8), 2.0)
	draw_line(Vector2(vp.x * 0.36, 276.0), Vector2(vp.x * 0.64, 276.0), Color(AMBER, 0.55), 1.0)
	_text("THREE LAPS  ·  FIVE RIVALS  ·  ONE WET CIRCUIT", 0.0, 322.0, 25, Color(CYAN, 0.95), HORIZONTAL_ALIGNMENT_CENTER, vp.x)

	draw_rect(Rect2(vp.x * 0.25, 386.0, vp.x * 0.5, 150.0), Color(0.03, 0.045, 0.07, 0.72))
	_text("W / ↑   THROTTLE          S / ↓   BRAKE", 0.0, 426.0, 21, INK, HORIZONTAL_ALIGNMENT_CENTER, vp.x)
	_text("A D / ← →   STEER          SPACE   DRIFT", 0.0, 460.0, 21, INK, HORIZONTAL_ALIGNMENT_CENTER, vp.x)
	_text("SHIFT   BOOST          R   RESTART          ESC   PAUSE", 0.0, 494.0, 21, INK, HORIZONTAL_ALIGNMENT_CENTER, vp.x)
	_text("DRIFT TO CHARGE THE BOOST METER. PUDDLES CUT GRIP.", 0.0, 524.0, 16, DIM, HORIZONTAL_ALIGNMENT_CENTER, vp.x)

	var pulse := 0.72 + 0.28 * sin(Time.get_ticks_msec() * 0.004)
	_text("PRESS ENTER TO START", 0.0, 604.0, 30, Color(CYAN, pulse), HORIZONTAL_ALIGNMENT_CENTER, vp.x)
	_text("ORIGINAL PROCEDURAL ART  ·  GODOT 4.8  ·  NO THIRD-PARTY ASSETS", 0.0, vp.y - 28.0, 15, Color(DIM, 0.65), HORIZONTAL_ALIGNMENT_CENTER, vp.x)


func _draw_race_hud(vp: Vector2) -> void:
	var race = game.race
	if race == null or race.player == null:
		return
	var car = race.player.vehicle

	# Lap, clock, and personal best.
	_panel_rect(Rect2(24.0, 20.0, 314.0, 118.0))
	_text("%d / %d" % [race.visible_lap(race.player), RaceSim.TOTAL_LAPS], 42.0, 54.0, 29, INK)
	_text("LAP", 42.0, 74.0, 14, DIM)
	_text("TIME", 176.0, 42.0, 14, DIM)
	_text(_fmt_time(race.race_time), 176.0, 70.0, 23, INK)
	_text("BEST", 176.0, 97.0, 14, DIM)
	_text(_fmt_time(race.best_lap(race.player)), 176.0, 120.0, 18, Color(AMBER, 0.95))

	# Position panel, bottom right.
	var pos_text := "P%d" % race.player.position
	_panel_rect(Rect2(vp.x - 236.0, vp.y - 138.0, 212.0, 108.0), AMBER)
	_text("POSITION", vp.x - 218.0, vp.y - 108.0, 14, DIM)
	_text(pos_text, vp.x - 218.0, vp.y - 62.0, 47, INK)
	_text("/ %d" % RaceSim.CAR_COUNT, vp.x - 112.0, vp.y - 66.0, 19, DIM)
	_text("YOU", vp.x - 218.0, vp.y - 42.0, 14, Color(CYAN, 0.85))

	# Speed and boost, bottom left.
	_panel_rect(Rect2(24.0, vp.y - 138.0, 310.0, 118.0))
	_text(str(int(round(car.speed() * 3.6))), 42.0, vp.y - 62.0, 48, INK)
	_text("KM/H", 166.0, vp.y - 80.0, 15, DIM)
	_text("BOOST", 42.0, vp.y - 52.0, 13, DIM)
	var bar := Rect2(98.0, vp.y - 65.0, 208.0, 10.0)
	draw_rect(bar, Color(0.12, 0.17, 0.25, 0.9))
	draw_rect(Rect2(bar.position, Vector2(bar.size.x * clampf(car.boost_meter, 0.0, 1.0), bar.size.y)), Color(CYAN, 0.88))
	draw_rect(bar, Color(0.55, 0.68, 0.84, 0.35), false, 1.0)
	if car.boosting:
		_text("BOOSTING", 42.0, vp.y - 34.0, 14, Color(AMBER, 1.0))
	elif car.drifting:
		_text("DRIFT +", 42.0, vp.y - 34.0, 14, Color(AMBER, 1.0))
	else:
		_text("WET GRIP", 42.0, vp.y - 34.0, 14, Color(DIM, 0.8))

	_draw_minimap(vp, race)
	_draw_warnings(vp, race, car)
	_draw_countdown(vp, race)


func _draw_warnings(vp: Vector2, race, car) -> void:
	if race.phase != RaceSim.Phase.RACING or race.race_time < 0.8:
		return
	var info: Dictionary = race.track.nearest(car.pos, race.player.track_hint)
	var heading_tangent: Vector2 = race.track.tangent_at_s(float(info.s))
	var wrong_way: bool = car.velocity.dot(heading_tangent) < -2.0 and car.speed() > 2.0
	var off_track: bool = absf(float(info.lateral)) > TrackData.ROAD_HALF_WIDTH and car.speed() > 1.0
	if wrong_way:
		_text("WRONG WAY", 0.0, 180.0, 44, Color(RED, 0.95), HORIZONTAL_ALIGNMENT_CENTER, vp.x)
	elif off_track:
		_text("OFF TRACK", 0.0, 180.0, 38, Color(AMBER, 0.9), HORIZONTAL_ALIGNMENT_CENTER, vp.x)


func _draw_countdown(vp: Vector2, race) -> void:
	var center_y := vp.y * 0.43
	if race.phase == RaceSim.Phase.COUNTDOWN:
		var n := clampi(ceili(minf(race.countdown, 3.0)), 1, 3)
		draw_arc(Vector2(vp.x * 0.5, center_y - 36.0), 128.0, 0.0, TAU, 72, Color(CYAN, 0.28), 2.0)
		_text(str(n), 0.0, center_y + 34.0, 176, INK, HORIZONTAL_ALIGNMENT_CENTER, vp.x)
		_text("HOLD THROTTLE FOR A CLEAN LAUNCH", 0.0, center_y + 108.0, 18, Color(DIM, 0.95), HORIZONTAL_ALIGNMENT_CENTER, vp.x)
	elif race.phase == RaceSim.Phase.RACING and race.race_time < 0.9:
		var alpha := clampf(1.0 - race.race_time / 0.9, 0.0, 1.0)
		_text("GO!", 0.0, center_y + 25.0, 116, Color(CYAN, alpha), HORIZONTAL_ALIGNMENT_CENTER, vp.x)


func _draw_minimap(vp: Vector2, race) -> void:
	if not minimap_ready:
		_build_minimap(vp)
	var rect := Rect2(vp.x - 252.0, 20.0, 228.0, 166.0)
	_panel_rect(rect)
	_text("HARBOUR LOOP", rect.position.x + 16.0, rect.position.y + 26.0, 14, DIM)
	# Recompute the cached origin each draw so viewport resizes stay correct.
	var inner := Rect2(rect.position.x + 14.0, rect.position.y + 38.0, 200.0, 114.0)
	_build_minimap_for(inner)
	var mapped := PackedVector2Array()
	for p in map_points:
		mapped.append(map_origin + p * map_scale)
	if mapped.size() > 2:
		mapped.append(mapped[0])
		draw_polyline(mapped, Color(0.42, 0.56, 0.74, 0.95), 2.2, true)
	for i in race.track.gates.size():
		var gp: Vector2 = race.track.point_at_s(race.track.gates[i])
		var gp2 := map_origin + _map_local(gp) * map_scale
		draw_circle(gp2, 1.6, Color(CYAN, 0.45))
	for racer in race.racers:
		var screen_p := map_origin + _map_local(racer.vehicle.pos) * map_scale
		if racer.is_player:
			draw_circle(screen_p, 5.2, Color(0.0, 0.0, 0.0, 0.8))
			draw_circle(screen_p, 4.0, INK)
			draw_arc(screen_p, 5.4, 0.0, TAU, 16, Color(CYAN, 0.95), 1.2)
		else:
			var color: Color = CAR_COLORS[int(racer.id) % CAR_COLORS.size()]
			draw_circle(screen_p, 3.4, Color(0.0, 0.0, 0.0, 0.75))
			draw_circle(screen_p, 2.6, color)


func _build_minimap(_vp: Vector2) -> void:
	minimap_ready = true
	map_points = game.track.samples
	_build_minimap_for(Rect2(0.0, 0.0, 200.0, 114.0))


func _build_minimap_for(inner: Rect2) -> void:
	if map_points.is_empty():
		return
	var bounds := Rect2(map_points[0], Vector2.ZERO)
	for p in map_points:
		bounds = bounds.expand(p)
	var used_scale := minf(inner.size.x / maxf(bounds.size.x, 1.0), inner.size.y / maxf(bounds.size.y, 1.0))
	map_scale = used_scale * 0.86
	var center_local := bounds.position + bounds.size * 0.5
	var center_screen := inner.position + inner.size * 0.5
	map_origin = center_screen - center_local * map_scale


func _map_local(world_pos: Vector2) -> Vector2:
	var bounds := Rect2(map_points[0], Vector2.ZERO)
	# bounds is recomputed cheaply; this helper is only used for dots.
	for p in map_points:
		bounds = bounds.expand(p)
	return world_pos


func _draw_pause_overlay(vp: Vector2) -> void:
	draw_rect(Rect2(Vector2.ZERO, vp), Color(0.005, 0.01, 0.02, 0.72))
	_text("PAUSED", 0.0, vp.y * 0.4, 86, INK, HORIZONTAL_ALIGNMENT_CENTER, vp.x)
	draw_line(Vector2(vp.x * 0.32, vp.y * 0.43), Vector2(vp.x * 0.68, vp.y * 0.43), Color(CYAN, 0.65), 2.0)
	_text("ESC   RESUME          R   RESTART RACE", 0.0, vp.y * 0.55, 26, Color(CYAN, 0.95), HORIZONTAL_ALIGNMENT_CENTER, vp.x)
	_text("LAP 3 / 3 ENDS THE RACE AND SHOWS THE CLASSIFICATION.", 0.0, vp.y * 0.61, 17, Color(DIM, 0.85), HORIZONTAL_ALIGNMENT_CENTER, vp.x)


func _draw_results(vp: Vector2) -> void:
	var race = game.race
	draw_rect(Rect2(Vector2.ZERO, vp), Color(0.005, 0.01, 0.02, 0.68))
	var panel := Rect2(vp.x * 0.5 - 380.0, vp.y * 0.5 - 244.0, 760.0, 488.0)
	draw_rect(panel, Color(0.025, 0.04, 0.065, 0.96))
	draw_rect(panel, Color(CYAN, 0.5), false, 1.0)
	draw_rect(Rect2(panel.position, Vector2(panel.size.x, 4.0)), Color(CYAN, 0.9))
	_text("RACE COMPLETE", panel.position.x + 34.0, panel.position.y + 56.0, 35, INK)
	var place := "P%d" % race.player.position
	_text(place, panel.position.x + 34.0, panel.position.y + 130.0, 68, CYAN)
	_text("TOTAL  %s" % _fmt_time(race.player.finish_time), panel.position.x + 178.0, panel.position.y + 96.0, 22, INK)
	_text("BEST   %s" % _fmt_time(race.best_lap(race.player)), panel.position.x + 178.0, panel.position.y + 130.0, 22, Color(AMBER, 0.95))
	var splits := ""
	for i in race.player.lap_times.size():
		if i > 0:
			splits += "   "
		splits += "L%d %s" % [i + 1, _fmt_time(race.player.lap_times[i])]
	_text(splits, panel.position.x + 178.0, panel.position.y + 162.0, 17, DIM)

	_text("CLASSIFICATION", panel.position.x + 34.0, panel.position.y + 218.0, 16, DIM)
	draw_line(Vector2(panel.position.x + 34.0, panel.position.y + 230.0), Vector2(panel.position.x + panel.size.x - 34.0, panel.position.y + 230.0), Color(0.5, 0.6, 0.76, 0.3), 1.0)
	var standings: Array = race.standings()
	for i in standings.size():
		var racer = standings[i]
		var y := panel.position.y + 258.0 + float(i) * 30.0
		var color: Color = CAR_COLORS[int(racer.id) % CAR_COLORS.size()]
		draw_circle(Vector2(panel.position.x + 46.0, y - 6.0), 5.0, color)
		_text("P%d" % (i + 1), panel.position.x + 62.0, y, 19, INK if racer.is_player else Color(INK, 0.8))
		_text(racer.display_name, panel.position.x + 118.0, y, 19, CYAN if racer.is_player else Color(INK, 0.85))
		var status := ""
		if racer.finished:
			status = _fmt_time(racer.finish_time)
		else:
			status = "LAP %d/%d" % [race.visible_lap(racer), RaceSim.TOTAL_LAPS]
		_text(status, panel.position.x + panel.size.x - 154.0, y, 18, DIM if not racer.finished else INK, HORIZONTAL_ALIGNMENT_RIGHT, 120.0)

	_text("R / ENTER   RETRY          ESC   GARAGE", 0.0, panel.position.y + panel.size.y - 28.0, 21, Color(CYAN, 0.95), HORIZONTAL_ALIGNMENT_CENTER, panel.position.x * 2.0 + panel.size.x)


func _fmt_time(seconds: float) -> String:
	if seconds <= 0.0:
		return "--:--.--"
	var hundredths := int(round(seconds * 100.0))
	var minutes := int(floor(hundredths / 6000.0))
	var sec_part := float(hundredths % 6000) / 100.0
	return "%02d:%05.2f" % [minutes, sec_part]
