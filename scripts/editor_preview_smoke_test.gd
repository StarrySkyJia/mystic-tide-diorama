@tool
extends SceneTree

## Run in editor mode to verify that the procedural @tool preview is built.


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	if not Engine.is_editor_hint():
		push_error("EDITOR_PREVIEW_TEST_FAILED: this test must run with --editor")
		quit(1)
		return
	var packed: PackedScene = load("res://scenes/main.tscn")
	var shop = packed.instantiate()
	root.add_child(shop)
	await process_frame
	var first_count := shop.find_children("*", "MeshInstance3D", true, false).size()
	if first_count < 500:
		push_error("EDITOR_PREVIEW_TEST_FAILED: viewport geometry was not generated")
		quit(1)
		return
	# Rebuilding must replace the old preview rather than duplicate it.
	shop._ready()
	await process_frame
	var second_count := shop.find_children("*", "MeshInstance3D", true, false).size()
	if second_count != first_count:
		push_error("EDITOR_PREVIEW_TEST_FAILED: rebuild duplicated nodes %d -> %d" % [first_count, second_count])
		quit(1)
		return
	print("EDITOR_PREVIEW_TEST_OK meshes=%d rebuild_no_duplicates=true" % first_count)
	shop.queue_free()
	await process_frame
	quit(0)
