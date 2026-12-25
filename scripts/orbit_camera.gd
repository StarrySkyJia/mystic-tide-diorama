@tool
extends Camera3D

## Q/E orbit the camera around the diorama. Moving the camera instead of the
## world keeps the boat controls and the static collision space stable.

@export var orbit_target := Vector3(0.0, 1.25, 0.0)
@export var rotation_speed := 1.35
@export var smoothing := 12.0
@export var minimum_size := 9.0
@export var maximum_size := 24.0
@export var wheel_zoom_factor := 0.88
@export var follow_distance := 3.2
@export var follow_smoothing := 4.0
@export var pan_enabled := true

var orbit_yaw := 0.0
var target_yaw := 0.0
var orbit_radius := 0.0
var orbit_height := 0.0
var target_size := 17.4
## World-space offset grabbed with the right mouse button on empty canvas.
var pan_offset := Vector3.ZERO
var _follow_target: Node3D
var _follow_height := 0.0
var _pan_active := false


func _ready() -> void:
	var offset := global_position - orbit_target
	orbit_radius = Vector2(offset.x, offset.z).length()
	orbit_height = offset.y
	orbit_yaw = atan2(offset.x, offset.z)
	target_yaw = orbit_yaw
	target_size = size
	pan_offset = Vector3.ZERO
	_pan_active = false
	_apply_orbit()


func follow_body(body: Node3D) -> void:
	_follow_target = body
	_follow_height = orbit_target.y - body.global_position.y


func _process(delta: float) -> void:
	if Engine.is_editor_hint():
		return
	var rotation_input := Input.get_axis("view_rotate_left", "view_rotate_right")
	target_yaw += rotation_input * rotation_speed * delta
	if is_instance_valid(_follow_target):
		# A soft leash keeps a little sea ahead of the prow while letting the
		# boat explore in every direction without a world edge or camera clamp.
		var desired := Vector3(_follow_target.global_position.x, _follow_target.global_position.y + _follow_height, _follow_target.global_position.z) + pan_offset
		var separation := orbit_target - desired
		if separation.length() > follow_distance:
			desired = desired + separation.normalized() * follow_distance
		orbit_target = orbit_target.lerp(desired, 1.0 - exp(-follow_smoothing * delta))
	orbit_yaw = lerp_angle(orbit_yaw, target_yaw, 1.0 - exp(-smoothing * delta))
	size = lerpf(size, target_size, 1.0 - exp(-16.0 * delta))
	_apply_orbit()


func _unhandled_input(event: InputEvent) -> void:
	if Engine.is_editor_hint() or not event is InputEventMouseButton:
		return
	var mouse := event as InputEventMouseButton
	if mouse.button_index == MOUSE_BUTTON_RIGHT:
		# GUI controls consume their own right-clicks before unhandled input, so
		# only blank canvas arms a camera pan.
		if mouse.pressed and pan_enabled:
			_pan_active = true
			get_viewport().set_input_as_handled()
		return
	if not mouse.pressed:
		return
	if mouse.button_index == MOUSE_BUTTON_WHEEL_UP:
		target_size = clampf(target_size * wheel_zoom_factor, minimum_size, maximum_size)
		get_viewport().set_input_as_handled()
	elif mouse.button_index == MOUSE_BUTTON_WHEEL_DOWN:
		target_size = clampf(target_size / wheel_zoom_factor, minimum_size, maximum_size)
		get_viewport().set_input_as_handled()


func _input(event: InputEvent) -> void:
	if not _pan_active or Engine.is_editor_hint():
		return
	if event is InputEventMouseMotion:
		var motion := event as InputEventMouseMotion
		if (motion.button_mask & MOUSE_BUTTON_MASK_RIGHT) == 0:
			_pan_active = false
			return
		pan_by_screen(motion.relative)
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton:
		var button := event as InputEventMouseButton
		if button.button_index == MOUSE_BUTTON_RIGHT and not button.pressed:
			_pan_active = false
			get_viewport().set_input_as_handled()


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
		_pan_active = false


## Grab the scene with the cursor: the world point under the mouse follows the
## drag while the camera stays on its orbit rig.
func pan_by_screen(screen_delta: Vector2) -> void:
	if not pan_enabled or screen_delta == Vector2.ZERO:
		return
	var viewport_height := maxf(get_viewport().get_visible_rect().size.y, 1.0)
	var world_per_pixel := size / viewport_height
	var basis_now := global_transform.basis
	var world_delta := (-basis_now.x * screen_delta.x + basis_now.y * screen_delta.y) * world_per_pixel
	orbit_target += world_delta
	pan_offset += world_delta
	_apply_orbit()


func reset_pan() -> void:
	if pan_offset != Vector3.ZERO:
		orbit_target -= pan_offset
		pan_offset = Vector3.ZERO
		_apply_orbit()


func _apply_orbit() -> void:
	global_position = orbit_target + Vector3(
		sin(orbit_yaw) * orbit_radius,
		orbit_height,
		cos(orbit_yaw) * orbit_radius
	)
	look_at(orbit_target, Vector3.UP)
