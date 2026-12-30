extends Control

## Cheap screen-space rain sheet. It is pure decoration and does not touch the
## deterministic simulation.

const DROP_COUNT := 170

var drops: Array[Dictionary] = []
var rng := RandomNumberGenerator.new()
var elapsed := 0.0
var current_size := Vector2(1280.0, 720.0)


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	rng.seed = 424242
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_fit()
	if not get_viewport().size_changed.is_connected(_fit):
		get_viewport().size_changed.connect(_fit)
	for i in DROP_COUNT:
		drops.append({
			"x": rng.randf_range(-40.0, current_size.x + 40.0),
			"y": rng.randf_range(-80.0, current_size.y + 80.0),
			"speed": rng.randf_range(720.0, 1120.0),
			"length": rng.randf_range(12.0, 26.0),
			"alpha": rng.randf_range(0.1, 0.34),
		})


func _fit() -> void:
	current_size = get_viewport_rect().size


func _process(delta: float) -> void:
	elapsed += delta
	for drop in drops:
		drop["y"] = float(drop["y"]) + float(drop["speed"]) * delta
		drop["x"] = float(drop["x"]) - 110.0 * delta
		if float(drop["y"]) > current_size.y + 30.0:
			drop["y"] = -40.0
			drop["x"] = rng.randf_range(-30.0, current_size.x + 40.0)
		if float(drop["x"]) < -30.0:
			drop["x"] = current_size.x + 30.0
	queue_redraw()


func _draw() -> void:
	for drop in drops:
		var x: float = float(drop["x"])
		var y: float = float(drop["y"])
		var length: float = float(drop["length"])
		var alpha: float = float(drop["alpha"])
		draw_line(Vector2(x, y), Vector2(x - 3.0, y + length), Color(0.58, 0.73, 0.95, alpha), 1.0)
