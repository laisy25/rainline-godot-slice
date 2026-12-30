extends RefCounted

## A deterministic "racing line" driver. It produces exactly the same input
## dictionary a human uses, so the AI and the player share all vehicle physics.

var lane_offset := 0.0
var skill := 1.0
var phase := 0.0
var uses_boost := true


func _init(p_lane: float = 0.0, p_skill: float = 1.0, p_phase: float = 0.0) -> void:
	lane_offset = p_lane
	skill = p_skill
	phase = p_phase


func compute(vehicle, track, s: float, _race_time: float = 0.0) -> Dictionary:
	var speed: float = vehicle.speed()
	var look := clampf(8.0 + speed * 0.58, 10.0, 34.0)
	var target_s := s + look
	var weave := 0.85 * sin(s * 0.011 + phase)
	var offset := lane_offset + weave
	var target: Vector2 = track.point_with_offset(target_s, offset)
	var to_target: Vector2 = target - vehicle.pos
	var angle := wrapf(to_target.angle() - vehicle.heading, -PI, PI)
	var steer := clampf(angle / 0.55, -1.0, 1.0)

	# Curvature ahead: angle between tangents 9 m and 31 m forward.
	var t_near: Vector2 = track.tangent_at_s(s + 9.0)
	var t_far: Vector2 = track.tangent_at_s(s + 31.0)
	var curve := absf(wrapf(t_far.angle() - t_near.angle(), -PI, PI))
	var corner_factor := clampf(curve / 1.1, 0.0, 1.0)
	var target_speed := (27.0 - 11.0 * corner_factor) * skill

	var throttle := 1.0
	var brake := 0.0
	if speed > target_speed + 1.5:
		throttle = 0.0
		brake = clampf((speed - target_speed) / 6.0, 0.2, 1.0)
	elif speed > target_speed - 2.0:
		throttle = 0.35

	var boost: bool = uses_boost and curve < 0.14 and speed > 20.0 and speed < 34.0 and vehicle.boost_meter > 0.22

	return {
		"throttle": throttle,
		"brake": brake,
		"steer": steer,
		"drift": false,
		"boost": boost,
	}
