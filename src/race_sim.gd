extends RefCounted

## Deterministic race rules and the single source of truth for the game view.
## One call to step() advances every car, handles track limits, checkpoint and
## lap order, contact, and standings.

const TrackData = preload("res://src/track_data.gd")
const Vehicle = preload("res://src/vehicle.gd")
const AIDriver = preload("res://src/ai_driver.gd")

enum Phase { COUNTDOWN, RACING, FINISHED }

const TOTAL_LAPS := 3
const COUNTDOWN_SECONDS := 3.25
const PLAYER_INDEX := 3
const CAR_COUNT := 6
const CAR_RADIUS := 1.7
const DRIVER_NAMES: Array[String] = ["KITE", "NOVA", "MIST", "YOU", "RIVET", "ECHO"]
const AI_SKILLS: Array[float] = [0.94, 0.98, 0.92, 0.95, 1.01, 0.96]
const GRID_LAT: Array[float] = [-2.6, 2.6, -2.6, 2.6, -2.6, 2.6]
const CAR_COUNT_FALLBACK := 6


class Racer:
	var id: int = 0
	var display_name: String = ""
	var is_player: bool = false
	var vehicle = null
	var ai = null
	var s: float = 0.0
	var prev_s: float = 0.0
	var lap: int = 0
	var gate_index: int = 0
	var finished: bool = false
	var finish_time: float = 0.0
	var lap_start: float = 0.0
	var lap_times: Array[float] = []
	var total_progress: float = 0.0
	var track_hint: int = -1
	var position: int = 1
	var wall_hits: int = 0
	var off_track_time: float = 0.0


var track = null
var racers: Array = []
var player = null
var phase: int = Phase.COUNTDOWN
var countdown := COUNTDOWN_SECONDS
var race_time := 0.0
var player_autopilot := false


func _init(custom_track = null) -> void:
	track = custom_track if custom_track != null else TrackData.new()
	racers.clear()
	for i in CAR_COUNT:
		var racer := Racer.new()
		racer.id = i
		racer.display_name = DRIVER_NAMES[i]
		racer.is_player = i == PLAYER_INDEX
		racer.vehicle = Vehicle.new()
		racer.ai = AIDriver.new(GRID_LAT[i], AI_SKILLS[i], float(i) * 1.17)
		var row := i >> 1
		var start_s := fposmod(track.length - 9.0 - float(row) * 6.0, track.length)
		var start_pos: Vector2 = track.point_with_offset(start_s, GRID_LAT[i])
		var start_heading: float = track.tangent_at_s(start_s).angle()
		racer.vehicle.place(start_pos, start_heading)
		racer.vehicle.boost_meter = 0.28
		racer.s = start_s
		racer.prev_s = start_s
		racer.track_hint = track.nearest(start_pos, -1).index
		racers.append(racer)
		if racer.is_player:
			player = racer
	countdown = COUNTDOWN_SECONDS
	phase = Phase.COUNTDOWN
	race_time = 0.0
	player_autopilot = false
	_update_standings()


func step(dt: float, player_input: Dictionary = {}) -> void:
	dt = clampf(dt, 0.0001, 0.05)
	if phase == Phase.FINISHED:
		return

	if phase == Phase.COUNTDOWN:
		countdown -= dt
		if countdown > 0.0:
			return
		countdown = 0.0
		phase = Phase.RACING
		race_time = 0.0

	if phase != Phase.RACING:
		return

	race_time += dt
	_simulate_racers(dt, player_input)
	_resolve_contacts()
	_update_standings()
	if player.finished:
		phase = Phase.FINISHED


func _simulate_racers(dt: float, player_input: Dictionary) -> void:
	for racer in racers:
		var input: Dictionary
		if racer.is_player and not player_autopilot:
			input = player_input
		else:
			input = racer.ai.compute(racer.vehicle, track, racer.s, race_time)

		# Cars that already took the flag coast out of the way instead of
		# continuing to race. The player's finish ends the session.
		if racer.finished:
			input = {
				"throttle": 0.0,
				"brake": 0.22,
				"steer": float(input.get("steer", 0.0)) * 0.4,
				"drift": false,
				"boost": false,
			}

		var grip: float = track.puddle_grip_scale(racer.vehicle.pos, racer.s)
		var previous_s: float = racer.s
		racer.vehicle.step(dt, input, grip)

		var info: Dictionary = track.nearest(racer.vehicle.pos, racer.track_hint)
		racer.track_hint = int(info.index)
		racer.s = float(info.s)
		racer.prev_s = previous_s
		_apply_track_limits(racer, info, dt)
		_advance_checkpoints(racer, previous_s, racer.s)


func _apply_track_limits(racer: Racer, info: Dictionary, dt: float) -> void:
	var lateral := float(info.lateral)
	var side := 1.0 if lateral >= 0.0 else -1.0
	if absf(lateral) > TrackData.WALL_HALF_WIDTH:
		# Reflect the outward component and bleed speed. The position is
		# clamped back inside the barrier for the next frame.
		var normal: Vector2 = track.normal_at_s(float(info.s))
		var outward := normal * side
		var vn: float = racer.vehicle.velocity.dot(outward)
		if vn > 0.0:
			racer.vehicle.velocity -= outward * (vn * 1.3)
		racer.vehicle.velocity *= 0.74
		racer.vehicle.pos = Vector2(info.center) + outward * TrackData.WALL_HALF_WIDTH
		# Re-project after clamping; this also refreshes the checkpoint reading.
		var clamped: Dictionary = track.nearest(racer.vehicle.pos, racer.track_hint)
		racer.track_hint = int(clamped.index)
		racer.s = float(clamped.s)
		racer.wall_hits += 1
	elif absf(lateral) > TrackData.ROAD_HALF_WIDTH:
		# Grass / wet shoulder: strong drag punishes cutting without a hard
		# invisible wall in the approach.
		racer.vehicle.velocity *= exp(-1.25 * dt)
		racer.off_track_time += dt
	else:
		racer.off_track_time = 0.0


func _advance_checkpoints(racer: Racer, previous_s: float, current_s: float) -> void:
	if racer.finished:
		return
	var delta: float = track._wrapped_delta(previous_s, current_s)
	if delta > 0.0:
		racer.total_progress += delta

		if racer.gate_index < track.gates.size():
			var target: float = track.gates[racer.gate_index]
			var to_target: float = track._wrapped_delta(previous_s, target)
			if to_target >= 0.0 and to_target <= delta + 0.01:
				racer.gate_index += 1

		var to_line: float = track._wrapped_delta(previous_s, 0.0)
		if to_line >= 0.0 and to_line <= delta + 0.01:
			if racer.gate_index >= track.gates.size():
				racer.lap += 1
				racer.lap_times.append(race_time - racer.lap_start)
				racer.lap_start = race_time
				racer.gate_index = 0
				if racer.lap >= TOTAL_LAPS:
					racer.finished = true
					racer.finish_time = race_time


func _resolve_contacts() -> void:
	for i in racers.size():
		var a: Racer = racers[i]
		for j in range(i + 1, racers.size()):
			var b: Racer = racers[j]
			if a.finished and b.finished:
				continue
			var delta: Vector2 = b.vehicle.pos - a.vehicle.pos
			var dist := delta.length()
			if dist < 0.001 or dist >= CAR_RADIUS * 2.0:
				continue
			var normal := delta / dist
			var push := (CAR_RADIUS * 2.0 - dist) * 0.5
			a.vehicle.pos -= normal * push
			b.vehicle.pos += normal * push
			var relative: float = (b.vehicle.velocity - a.vehicle.velocity).dot(normal)
			if relative < 0.0:
				a.vehicle.velocity += normal * relative * 0.35
				b.vehicle.velocity -= normal * relative * 0.35
				a.vehicle.velocity *= 0.97
				b.vehicle.velocity *= 0.97


func _compare_racers(a: Racer, b: Racer) -> bool:
	if a.finished and b.finished:
		return a.finish_time < b.finish_time
	if a.finished != b.finished:
		return a.finished
	if absf(a.total_progress - b.total_progress) > 0.0001:
		return a.total_progress > b.total_progress
	return a.id < b.id


func _update_standings() -> void:
	var order := racers.duplicate()
	order.sort_custom(Callable(self, "_compare_racers"))
	for i in order.size():
		order[i].position = i + 1


func standings() -> Array:
	var order := racers.duplicate()
	order.sort_custom(Callable(self, "_compare_racers"))
	return order


func visible_lap(racer: Racer) -> int:
	return clampi(racer.lap + 1, 1, TOTAL_LAPS)


func current_lap_time(racer: Racer) -> float:
	if racer.finished:
		return racer.lap_times[racer.lap_times.size() - 1] if not racer.lap_times.is_empty() else 0.0
	return maxf(0.0, race_time - racer.lap_start)


func best_lap(racer: Racer) -> float:
	if racer.lap_times.is_empty():
		return 0.0
	var best := racer.lap_times[0]
	for t in racer.lap_times:
		best = minf(best, t)
	return best
