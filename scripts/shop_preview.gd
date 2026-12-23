extends "res://scripts/potion_shop.gd"

## Movie Maker preview only. The playable main scene has no scripted movement.
var preview_time := 0.0
var preview_step := 0


func _process(delta: float) -> void:
	super._process(delta)
	preview_time += delta
	if preview_step == 0 and preview_time > 0.55:
		player_target = Vector3(0.4, 0, 1.0)
		preview_step = 1
	elif preview_step == 1 and preview_time > 1.65:
		player_target = Vector3(0.7, 0, -0.45)
		preview_step = 2
	elif preview_step == 2 and preview_time > 3.05:
		_interact()
		preview_step = 3
