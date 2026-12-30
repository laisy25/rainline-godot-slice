extends SceneTree

## Headless acceptance checks. Run from the project root with:
##   godot --headless --path . --script res://tests/test_runner.gd
## The script exits non-zero on the first failed check group.

const TrackData = preload("res://src/track_data.gd")
const RaceSim = preload("res://src/race_sim.gd")
const DT := 1.0 / 60.0

var checks := 0
var failures := 0


func _initialize() -> void:
	print("RAINLINE headless checks | Godot ", Engine.get_version_info().string)
	_test_track()
	_test_rules_and_controls()
	_test_full_race()
	print("RESULT checks=%d failures=%d" % [checks, failures])
	quit(1 if failures > 0 else 0)


func _check(condition: bool, label: String, detail: String = "") -> void:
	checks += 1
	if condition:
		print("PASS  ", label)
	else:
		failures += 1
		print("FAIL  ", label, "  ", detail)


func _advance(race, seconds: float, input: Dictionary = {}) -> void:
	var steps := int(ceil(seconds / DT))
	for i in steps:
		race.step(DT, input)


func _test_track() -> void:
	var track := TrackData.new()
	_check(track.length > 1000.0 and track.length < 3000.0, "track has a drivable length", str(track.length))
	_check(track.gates.size() == 6, "six ordered checkpoints exist", str(track.gates.size()))
	var p := track.point_at_s(track.length * 0.42)
	var near := track.nearest(p, -1)
	_check(near.distance < 0.05, "nearest-point projection is closed and accurate", str(near))
	_check(track.samples.size() > 400, "track is sampled at 2 m resolution", str(track.samples.size()))


func _start_race() -> RaceSim:
	var race := RaceSim.new()
	# Countdown is 3.25 s; feed no throttle so lap 1 begins at the grid.
	_advance(race, RaceSim.COUNTDOWN_SECONDS + 0.1)
	return race


func _test_rules_and_controls() -> void:
	var race := RaceSim.new()
	_advance(race, 1.5, {"throttle": 1.0})
	_check(race.phase == RaceSim.Phase.COUNTDOWN, "throttle is locked during countdown")
	_check(race.player.vehicle.speed() < 0.01, "car stays still during countdown")
	_advance(race, RaceSim.COUNTDOWN_SECONDS - 1.5 + 0.15)
	_check(race.phase == RaceSim.Phase.RACING, "race starts after countdown")
	_check(race.race_time < 0.5, "race clock starts at green light")

	var p = race.player
	var before_speed: float = p.vehicle.speed()
	var before_pos: Vector2 = p.vehicle.pos
	_advance(race, 0.8, {"throttle": 1.0})
	_check(p.vehicle.speed() > before_speed + 3.0, "throttle accelerates the car")
	_check(p.vehicle.pos.distance_to(before_pos) > 3.0, "car translates under throttle")

	var fast_speed: float = p.vehicle.speed()
	_advance(race, 0.5, {"brake": 1.0})
	_check(p.vehicle.speed() < fast_speed - 3.0, "brake slows the car")

	var before_heading: float = p.vehicle.heading
	_advance(race, 0.35, {"throttle": 1.0, "steer": 0.9})
	_check(absf(wrapf(p.vehicle.heading - before_heading, -PI, PI)) > 0.03, "steering changes heading")

	# Crossing the start line before collecting the six gates must not count a
	# lap. The grid is ~14 m behind the line, so a straight launch reaches it.
	var line_race := _start_race()
	_advance(line_race, 2.2, {"throttle": 1.0})
	_check(line_race.player.lap == 0, "start-line crossing without gates does not award a lap", str(line_race.player.lap))
	_check(line_race.player.gate_index == 0, "checkpoint sequence starts at gate one", str(line_race.player.gate_index))

	# A full-detail launch with boost consumes the meter.
	var boost_race := _start_race()
	var b = boost_race.player
	b.vehicle.boost_meter = 0.8
	_advance(boost_race, 0.4, {"throttle": 1.0})
	var meter_before: float = b.vehicle.boost_meter
	_advance(boost_race, 0.7, {"throttle": 1.0, "boost": true})
	_check(b.vehicle.boost_meter < meter_before - 0.1, "boost consumes the meter")
	_check(b.vehicle.velocity.length() > 8.0, "boosted launch reaches speed")


func _test_full_race() -> void:
	var race := RaceSim.new()
	race.player_autopilot = true
	var max_steps := int(480.0 / DT)
	var steps := 0
	while race.phase != RaceSim.Phase.FINISHED and steps < max_steps:
		race.step(DT, {})
		steps += 1
	var p = race.player
	_check(race.phase == RaceSim.Phase.FINISHED, "three-lap race reaches a finish", "t=%.2f state=%d" % [race.race_time, race.phase])
	_check(p.finished, "player finishes")
	_check(p.lap == RaceSim.TOTAL_LAPS, "lap counter matches total laps", str(p.lap))
	_check(p.lap_times.size() == RaceSim.TOTAL_LAPS, "one lap split per lap", str(p.lap_times))
	_check(p.finish_time > 60.0, "finish time is non-trivial", str(p.finish_time))
	for t in p.lap_times:
		_check(t > 15.0 and t < 180.0, "lap split is plausible", "%.2f" % t)
	for r in race.racers:
		if not r.is_player:
			_check(r.total_progress > race.track.length * 1.2, "rival %s makes real progress" % r.display_name, "%.0f m" % r.total_progress)
			_check(r.wall_hits < 30, "rival %s does not live in the wall" % r.display_name, str(r.wall_hits))
	print("INFO  race_time=%.2f winner=%s gaps=%s" % [
		race.race_time,
		race.standings()[0].display_name,
		", ".join(race.racers.map(func(r): return "%s:%d" % [r.display_name, r.position])),
	])
	_check(race.racers.filter(func(r): return r.finished).size() >= 1, "at least one car took the flag")
