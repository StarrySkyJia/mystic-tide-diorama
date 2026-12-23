extends SceneTree

## Run with: godot --headless --path . --script res://scripts/shop_smoke_test.gd


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var packed: PackedScene = load("res://scenes/main.tscn")
	var shop = packed.instantiate()
	root.add_child(shop)
	await process_frame
	var mesh_count := shop.find_children("*", "MeshInstance3D", true, false).size()
	if mesh_count < 500:
		_fail("Expected a furnished large shop, found only %d meshes" % mesh_count)
		return
	if shop.find_child("MoontailShopkeeper", true, false) == null:
		_fail("Missing cat shopkeeper")
		return
	shop._try_move(Vector3(0, 0, -1))
	if not shop.player_target.is_equal_approx(Vector3(0.4, 0, 1.75)):
		_fail("WASD-style grid movement did not update the target correctly")
		return
	shop.player_target = Vector3(0.7, 0, -0.5)
	shop.player.position = shop.player_target
	var before: Vector3 = shop.player_target
	shop._try_move(Vector3(0, 0, -1))
	if not shop.player_target.is_equal_approx(before):
		_fail("Player crossed the counter collision area")
		return
	shop._interact()
	if not shop.dialogue_open or not shop.dialogue_panel.visible or shop.dialogue_text.text.is_empty():
		_fail("Near-counter E interaction did not open shopkeeper dialogue")
		return
	print("SHOP_TEST_OK meshes=%d movement=true collision=true dialogue=true" % mesh_count)
	shop.queue_free()
	await process_frame
	quit(0)


func _fail(message: String) -> void:
	push_error("SHOP_TEST_FAILED: " + message)
	quit(1)
