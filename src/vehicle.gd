extends RefCounted

## Small arcade vehicle model. World units are metres and the simulation runs
## on a fixed clock, so all handling numbers below are directly tunable.

const ENGINE_ACCEL := 17.0
const BOOST_ACCEL := 13.0
const BRAKE_DECEL := 30.0
const REVERSE_ACCEL := 10.0
const COAST_DECEL := 5.0
const DRAG := 0.58
const ROLL_RESIST := 0.32
const MAX_SPEED := 30.0
const BOOST_MAX_SPEED := 37.0
const MAX_REVERSE := 9.0
const GRIP := 7.2
const DRIFT_GRIP := 1.55
const TURN_RATE := 2.35
const STEER_RESPONSE := 7.5
const DRIFT_BOOST_GAIN := 0.36
const BOOST_DRAIN := 0.42
const BOOST_MIN_SPEED := 4.0

var pos := Vector2.ZERO
var heading := 0.0
var velocity := Vector2.ZERO
var steer := 0.0
var boost_meter := 0.25
var drifting := false
var boosting := false
var slip_angle := 0.0
var lateral_speed := 0.0
var engine_intent := 0.0


func place(at_pos: Vector2, at_heading: float) -> void:
	pos = at_pos
	heading = at_heading
	velocity = Vector2.ZERO
	steer = 0.0
	drifting = false
	boosting = false
	slip_angle = 0.0
	lateral_speed = 0.0
	engine_intent = 0.0


func speed() -> float:
	return velocity.length()


func forward_speed() -> float:
	return velocity.dot(Vector2.RIGHT.rotated(heading))


func step(dt: float, input: Dictionary, grip_scale: float = 1.0) -> void:
	dt = clampf(dt, 0.0001, 0.05)
	var throttle := clampf(float(input.get("throttle", 0.0)), 0.0, 1.0)
	var brake := clampf(float(input.get("brake", 0.0)), 0.0, 1.0)
	var steer_target := clampf(float(input.get("steer", 0.0)), -1.0, 1.0)
	var want_drift := bool(input.get("drift", false))
	engine_intent = throttle

	var local := velocity.rotated(-heading)
	var fwd := local.x
	var speed_abs := absf(fwd)

	# Steering is smoothed in both directions. At a standstill there is no
	# yaw authority; the amount falls off again at high speed.
	if absf(steer_target) > 0.01:
		steer = move_toward(steer, steer_target, STEER_RESPONSE * dt)
	else:
		steer = move_toward(steer, 0.0, STEER_RESPONSE * 1.35 * dt)

	drifting = (
		want_drift
		and speed_abs > 6.5
		and absf(steer) > 0.16
		and steer_target * fwd >= -0.1
	)
	boosting = (
		bool(input.get("boost", false))
		and boost_meter > 0.0
		and throttle > 0.1
		and fwd > BOOST_MIN_SPEED
	)

	# Longitudinal model.
	if throttle > 0.0:
		local.x += ENGINE_ACCEL * throttle * (0.62 if drifting else 1.0) * dt
	else:
		local.x = move_toward(local.x, 0.0, COAST_DECEL * dt)

	if brake > 0.0:
		if local.x > 0.45:
			local.x = move_toward(local.x, 0.0, BRAKE_DECEL * brake * dt)
		else:
			local.x = move_toward(local.x, -MAX_REVERSE, REVERSE_ACCEL * brake * dt)
			local.x = maxf(local.x, -MAX_REVERSE)

	if boosting:
		local.x += BOOST_ACCEL * dt
		boost_meter = maxf(0.0, boost_meter - BOOST_DRAIN * dt)
	elif drifting:
		boost_meter = minf(1.0, boost_meter + DRIFT_BOOST_GAIN * dt)

	local.x -= local.x * DRAG * dt
	if absf(local.x) > 0.05:
		local.x = move_toward(local.x, 0.0, ROLL_RESIST * dt)

	var top_speed := BOOST_MAX_SPEED if boosting else MAX_SPEED
	if local.x > top_speed:
		local.x = move_toward(local.x, top_speed, 16.0 * dt)
	elif local.x < -MAX_REVERSE:
		local.x = maxf(local.x, -MAX_REVERSE)

	# Lateral grip. Drifting deliberately releases most of it so the heading
	# leads the velocity and the car rotates around a corner.
	var lateral_grip := (DRIFT_GRIP if drifting else GRIP) * clampf(grip_scale, 0.3, 1.1)
	local.y *= exp(-lateral_grip * dt)

	# Yaw. Positive steer turns clockwise on screen (towards +Y for heading 0).
	var speed_factor := clampf(speed_abs / 8.0, 0.0, 1.0)
	var high_speed_factor := 1.0 - 0.38 * clampf(speed_abs / MAX_SPEED, 0.0, 1.0)
	var yaw_rate := TURN_RATE * speed_factor * high_speed_factor
	if drifting:
		yaw_rate *= 1.3
	heading += steer * yaw_rate * dt * (1.0 if fwd >= -0.1 else -1.0)

	velocity = local.rotated(heading)
	pos += velocity * dt
	lateral_speed = local.y
	slip_angle = atan2(local.y, maxf(absf(local.x), 0.5))

	# A stopped car should not keep a tiny residual velocity forever.
	if throttle <= 0.0 and brake <= 0.0 and speed_abs < 0.15:
		velocity = Vector2.ZERO
