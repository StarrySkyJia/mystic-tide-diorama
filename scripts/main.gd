extends Node3D

## Drives the demo: squashes the blob, flickers the furnace light, drifts the
## camera, and forces nearest-neighbour filtering on every imported material
## so the 64px textures stay crisp.

@onready var workshop: Node3D = $Workshop
@onready var cam: Camera3D = $Cam
@onready var key: DirectionalLight3D = $Key
@onready var furnace: OmniLight3D = $Furnace

var _blob: Node3D
var _blob_base_y := 0.0
var _t := 0.0


func _ready() -> void:
	_blob = workshop.find_child("Blob", true, false)
	if _blob:
		_blob_base_y = _blob.position.y

	cam.position = Vector3(0.0, 1.05, 2.2)
	cam.rotation_degrees = Vector3(-13.0, 0.0, 0.0)
	cam.fov = 50.0
	cam.current = true

	key.rotation_degrees = Vector3(-35.0, -25.0, 0.0)
	key.light_energy = 0.08
	key.light_color = Color(0.85, 0.88, 1.0)
	key.shadow_enabled = true

	furnace.light_color = Color(1.0, 0.55, 0.25)
	furnace.light_energy = 1.5
	furnace.omni_range = 6.0
	furnace.shadow_enabled = true

	_force_nearest(workshop)


func _force_nearest(node: Node) -> void:
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		if mi.mesh:
			for s in mi.mesh.get_surface_count():
				var mat := mi.get_active_material(s)
				if mat is StandardMaterial3D:
					var d: StandardMaterial3D = mat.duplicate()
					d.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
					mi.set_surface_override_material(s, d)
	for c in node.get_children():
		_force_nearest(c)


func _process(delta: float) -> void:
	_t += delta

	# furnace flicker: layered sines, no random needed for a seamless loop
	furnace.light_energy = 1.5 + 0.3 * sin(_t * 11.0) + 0.18 * sin(_t * 23.7) + 0.12 * sin(_t * 5.3)

	# blob idle: squash & stretch pinned to its feet
	if _blob:
		var s := 1.0 + 0.05 * sin(_t * 2.6)
		var xz := 1.0 / sqrt(s)
		_blob.scale = Vector3(xz, s, xz)
		_blob.position.y = _blob_base_y * s
		_blob.rotation.y = 0.08 * sin(_t * 0.9)

	# slow camera breathing
	cam.position.z = 2.2 - 0.15 * sin(_t * 0.35)
	cam.rotation_degrees.x = -13.0 + 1.2 * sin(_t * 0.5)
