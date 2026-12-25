class_name YuleSnowman
extends Node3D

## Clickable jelly snowman: a little vertical hop, under-damped squash/stretch
## and a roly-poly side rock. It rests on (and follows) the live snow height.

signal clicked(snowman: YuleSnowman, click_count: int)
signal landed(snowman: YuleSnowman, impact_speed: float)

const GRAVITY := 8.5
const LAUNCH_SPEED := 1.92
const LANDING_RESTITUTION := 0.48
const SQUASH_STIFFNESS := 238.0
const SQUASH_DAMPING := 6.8
const WOBBLE_STIFFNESS := 118.0
const WOBBLE_DAMPING := 5.4

var visual: MeshInstance3D
var snow: YuleSnowField
var base_scale := 1.75
var rest_xz := Vector2.ZERO
var base_half_height := 0.16
var pick_radius := 0.17

var hop := 0.0
var vertical_velocity := 0.0
var grounded := true
var squash := 1.0
var squash_velocity := 0.0
var wobble := 0.0
var wobble_velocity := 0.0
var click_count := 0
var landing_count := 0
var peak_hop := 0.0
var _phase := 0.0
var _configured := false
var _rocks_right := true


func configure(source_mesh: Mesh, material: Material, scale_multiplier: float, snow_ref: YuleSnowField, rest_at_xz: Vector2, phase_offset: float) -> void:
	name = "Yule_ClickableSnowman"
	base_scale = scale_multiplier
	snow = snow_ref
	rest_xz = rest_at_xz
	_phase = phase_offset
	visual = MeshInstance3D.new()
	visual.name = "SnowmanMesh"
	visual.mesh = source_mesh
	visual.material_override = material
	visual.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	add_child(visual)
	var bounds := source_mesh.get_aabb()
	base_half_height = maxf(bounds.size.y * 0.5 * base_scale, 0.02)
	pick_radius = maxf(base_half_height, maxf(bounds.size.x, bounds.size.z) * 0.5 * base_scale) * 1.08
	_configured = true
	reset_rest()
	set_process(true)


func reset_rest() -> void:
	hop = 0.0
	vertical_velocity = 0.0
	grounded = true
	squash = 1.0
	squash_velocity = 0.0
	wobble = 0.0
	wobble_velocity = 0.0
	_apply_transform()


func _process(delta: float) -> void:
	tick(delta)


func click() -> void:
	if not _configured:
		return
	click_count += 1
	_rocks_right = not _rocks_right
	if grounded or hop < 0.012:
		hop = maxf(hop, 0.0)
		vertical_velocity = LAUNCH_SPEED
		grounded = false
	else:
		# Mid-air pats add a little more lift without teleporting the snowman.
		vertical_velocity = maxf(vertical_velocity + 0.72, 0.95)
	# Anticipation compression, released into an upward stretch.
	squash = clampf(squash - 0.165, 0.68, 1.0)
	squash_velocity += 1.55
	wobble_velocity += (2.15 if _rocks_right else -2.15) + clampf(wobble * 0.6, -0.35, 0.35)
	clicked.emit(self, click_count)


func tick(raw_delta: float) -> void:
	if not _configured:
		return
	var delta := clampf(raw_delta, 0.0, 1.0 / 30.0)
	if delta <= 0.0:
		return
	var surface := snow.surface_height(rest_xz.x, rest_xz.y)
	var squash_target := 1.0
	if not grounded:
		vertical_velocity -= GRAVITY * delta
		hop += vertical_velocity * delta
		peak_hop = maxf(peak_hop, hop)
		if hop <= 0.0:
			hop = 0.0
			var impact := -vertical_velocity
			if impact > 0.32:
				vertical_velocity = impact * LANDING_RESTITUTION
				grounded = false
				landing_count += 1
				_kick_impact(impact)
				landed.emit(self, impact)
			else:
				vertical_velocity = 0.0
				grounded = true
				if impact > 0.06:
					_kick_impact(impact)
					landed.emit(self, impact)
	else:
		# Subtle idle jiggle: it looks like soft snow, not a stone statue.
		squash_target = 1.0 + 0.011 * sin(Time.get_ticks_msec() * 0.0022 + _phase)
	squash_velocity += ((squash_target - squash) * SQUASH_STIFFNESS - squash_velocity * SQUASH_DAMPING) * delta
	squash += squash_velocity * delta
	squash = clampf(squash, 0.58, 1.32)
	var wobble_target := 0.0
	if not grounded:
		# The body leans slightly into its current horizontal motion.
		wobble_target = clampf(vertical_velocity * (0.025 if _rocks_right else -0.025), -0.06, 0.06)
	wobble_velocity += ((wobble_target - wobble) * WOBBLE_STIFFNESS - wobble_velocity * WOBBLE_DAMPING) * delta
	wobble += wobble_velocity * delta
	wobble = clampf(wobble, -0.34, 0.34)
	_apply_transform(surface)


func _kick_impact(impact: float) -> void:
	squash = clampf(squash - minf(0.065 + impact * 0.035, 0.17), 0.62, 1.0)
	squash_velocity -= minf(0.25 + impact * 0.65, 1.45)
	wobble_velocity += (-0.75 if _rocks_right else 0.75) * clampf(impact * 0.7, 0.25, 1.35)


func _apply_transform(surface_override: float = NAN) -> void:
	var surface := snow.surface_height(rest_xz.x, rest_xz.y) if is_nan(surface_override) else surface_override
	position = Vector3(rest_xz.x, surface + hop, rest_xz.y)
	var height_scale := maxf(squash, 0.5)
	var width_scale := 1.0 / sqrt(height_scale)
	scale = Vector3(base_scale * width_scale, base_scale * height_scale, base_scale * width_scale)
	rotation = Vector3(wobble * 0.14, 0.0, wobble)


func ray_pick_distance(origin: Vector3, direction: Vector3) -> float:
	if not _configured:
		return -1.0
	var body_center := position + Vector3.UP * (base_half_height * maxf(squash, 0.5))
	var radius := pick_radius * (1.0 if grounded else 1.04)
	var oc := body_center - origin
	var along := oc.dot(direction)
	if along < 0.0:
		return -1.0
	var closest_sq := oc.length_squared() - along * along
	if closest_sq > radius * radius:
		return -1.0
	return along - sqrt(radius * radius - closest_sq)


func get_body_height() -> float:
	return base_half_height * 2.0 * squash


func is_airborne() -> bool:
	return not grounded
