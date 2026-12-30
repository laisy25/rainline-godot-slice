extends RefCounted

## Analytical, closed-loop circuit used by both the game view and the
## deterministic race simulation. All geometry is original and generated at
## runtime; no external art or data is required.

const ROAD_HALF_WIDTH := 9.0
const SHOULDER := 2.5
const WALL_HALF_WIDTH := 11.5
const SAMPLE_STEP := 2.0
const GATE_FRACTIONS: Array[float] = [0.15, 0.30, 0.45, 0.60, 0.75, 0.90]
const PUDDLE_FRACTIONS: Array[float] = [0.19, 0.37, 0.57, 0.78]

const CONTROL_POINTS: Array[Vector2] = [
	Vector2(-240.0, 180.0),
	Vector2(-60.0, 180.0),
	Vector2(120.0, 180.0),
	Vector2(240.0, 150.0),
	Vector2(300.0, 80.0),
	Vector2(300.0, 0.0),
	Vector2(250.0, -100.0),
	Vector2(140.0, -160.0),
	Vector2(20.0, -180.0),
	Vector2(-120.0, -160.0),
	Vector2(-230.0, -110.0),
	Vector2(-290.0, -40.0),
	Vector2(-300.0, 60.0),
	Vector2(-280.0, 130.0),
]

var samples := PackedVector2Array()
var sample_s := PackedFloat32Array()
var length := 0.0
var gates := PackedFloat32Array()
var puddles: Array[Dictionary] = []


func _init() -> void:
	_build()


func _build() -> void:
	var raw := PackedVector2Array()
	var count := CONTROL_POINTS.size()
	for i in count:
		var p0: Vector2 = CONTROL_POINTS[(i - 1 + count) % count]
		var p1: Vector2 = CONTROL_POINTS[i]
		var p2: Vector2 = CONTROL_POINTS[(i + 1) % count]
		var p3: Vector2 = CONTROL_POINTS[(i + 2) % count]
		for j in 16:
			raw.append(_catmull_rom(p0, p1, p2, p3, float(j) / 16.0))

	var raw_n := raw.size()
	var seg := PackedFloat32Array()
	var total := 0.0
	for i in raw_n:
		var d := raw[i].distance_to(raw[(i + 1) % raw_n])
		seg.append(d)
		total += d

	var resampled_count := maxi(48, int(round(total / SAMPLE_STEP)))
	samples.clear()
	for k in resampled_count:
		var target := total * float(k) / float(resampled_count)
		var acc := 0.0
		var idx := 0
		while idx < raw_n - 1 and acc + seg[idx] < target:
			acc += seg[idx]
			idx += 1
		var t := 0.0
		if seg[idx] > 0.00001:
			t = clampf((target - acc) / seg[idx], 0.0, 1.0)
		samples.append(raw[idx].lerp(raw[(idx + 1) % raw_n], t))

	sample_s.resize(samples.size())
	sample_s[0] = 0.0
	for i in range(1, samples.size()):
		sample_s[i] = sample_s[i - 1] + samples[i - 1].distance_to(samples[i])
	length = sample_s[samples.size() - 1] + samples[samples.size() - 1].distance_to(samples[0])

	gates.clear()
	for f in GATE_FRACTIONS:
		gates.append(length * f)
	puddles.clear()
	for i in PUDDLE_FRACTIONS.size():
		var lateral: float = [-3.6, 3.2, -2.2, 4.0, 1.5][i % 5]
		puddles.append({
			"s": fposmod(length * PUDDLE_FRACTIONS[i], length),
			"offset": lateral,
			"radius": 4.8,
		})


func _catmull_rom(p0: Vector2, p1: Vector2, p2: Vector2, p3: Vector2, t: float) -> Vector2:
	var t2 := t * t
	var t3 := t2 * t
	return 0.5 * (
		2.0 * p1
		+ (-p0 + p2) * t
		+ (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * t2
		+ (-p0 + 3.0 * p1 - 3.0 * p2 + p3) * t3
	)


func _index_for_s(s: float) -> int:
	var lo := 0
	var hi := sample_s.size() - 1
	while lo < hi:
		var mid := (lo + hi + 1) / 2
		if sample_s[mid] <= s:
			lo = mid
		else:
			hi = mid - 1
	return lo


func point_at_s(s: float) -> Vector2:
	s = fposmod(s, length)
	var i := _index_for_s(s)
	var j := (i + 1) % samples.size()
	var seg_len := samples[i].distance_to(samples[j])
	if seg_len < 0.00001:
		return samples[i]
	var t := clampf((s - sample_s[i]) / seg_len, 0.0, 1.0)
	return samples[i].lerp(samples[j], t)


func tangent_at_s(s: float) -> Vector2:
	s = fposmod(s, length)
	var i := _index_for_s(s)
	var j := (i + 1) % samples.size()
	var v := samples[j] - samples[i]
	if v.length_squared() < 0.000001:
		return Vector2.RIGHT
	return v.normalized()


func normal_at_s(s: float) -> Vector2:
	var t := tangent_at_s(s)
	return Vector2(-t.y, t.x)


func point_with_offset(s: float, offset: float) -> Vector2:
	return point_at_s(s) + normal_at_s(s) * offset


func nearest(pos: Vector2, hint: int = -1) -> Dictionary:
	var n := samples.size()
	var best_i := 0
	var best_d := INF
	if hint < 0:
		for i in n:
			var d := pos.distance_squared_to(samples[i])
			if d < best_d:
				best_d = d
				best_i = i
	else:
		best_i = clampi(hint, 0, n - 1)
		for k in range(-40, 41):
			var i := ((best_i + k) % n + n) % n
			var d := pos.distance_squared_to(samples[i])
			if d < best_d:
				best_d = d
				best_i = i
		# A teleport or respawn invalidates the local hint. Fall back to a full
		# scan only when the local result is implausibly far away.
		if best_d > 45.0 * 45.0:
			for i in n:
				var d := pos.distance_squared_to(samples[i])
				if d < best_d:
					best_d = d
					best_i = i

	var best_proj := INF
	var result := {}
	for offset in [-1, 0]:
		var i: int = ((best_i + offset) % n + n) % n
		var j: int = (i + 1) % n
		var a := samples[i]
		var ab := samples[j] - a
		var denom := ab.length_squared()
		var t := 0.0
		if denom > 0.000001:
			t = clampf((pos - a).dot(ab) / denom, 0.0, 1.0)
		var projected := a + ab * t
		var seg_len := sqrt(denom)
		var s := sample_s[i] + t * seg_len
		if s >= length:
			s -= length
		var tangent := ab / maxf(seg_len, 0.00001)
		var lateral := tangent.cross(pos - projected)
		var d := pos.distance_squared_to(projected)
		if d < best_proj:
			best_proj = d
			result = {
				"s": fposmod(s, length),
				"lateral": lateral,
				"index": i,
				"distance": sqrt(d),
				"tangent": tangent,
				"center": projected,
			}
	return result


func puddle_grip_scale(pos: Vector2, s: float) -> float:
	for p in puddles:
		var ds := _wrapped_delta(s, float(p.s))
		var center := point_with_offset(float(p.s), float(p.offset))
		if absf(ds) < 7.0 and pos.distance_to(center) < float(p.radius):
			return 0.58
	return 1.0


func _wrapped_delta(from_s: float, to_s: float) -> float:
	return fposmod(to_s - from_s + length * 0.5, length) - length * 0.5
