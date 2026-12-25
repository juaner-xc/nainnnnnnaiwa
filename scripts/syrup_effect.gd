extends Node3D
## Caramel attack presentation. No collision, no changes to hero skin materials.

const DURATION := 3.5
const MOVE_MULT := 0.8
const DODGE_MULT := 0.8
var _actor: CharacterBody3D
var _rig: Skeleton3D
var _spine := -1
var _patches: Node3D
var _drips: GPUParticles3D
var _strand: MeshInstance3D
var _sticky: StandardMaterial3D
var _tween: Tween
var _clock := 0.0
var _flow: Array[MeshInstance3D] = []
var _active := true
var _opacity := 0.0


static func caramel_material(tint: Color) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = tint
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.roughness = 0.19
	mat.metallic = 0.08
	mat.emission_enabled = true
	mat.emission = Color(0.9, 0.32, 0.05)
	mat.emission_energy_multiplier = 0.16
	return mat


static func _blob(parent: Node3D, at: Vector3, dimensions: Vector3, mat: Material) -> MeshInstance3D:
	var mesh := SphereMesh.new()
	mesh.radius = 0.5
	mesh.height = 1.0
	mesh.radial_segments = 12
	mesh.rings = 8
	var blob := MeshInstance3D.new()
	blob.mesh = mesh
	blob.material_override = mat
	blob.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(blob)
	blob.position = at
	blob.scale = dimensions
	return blob


static func _droplets(parent: Node3D, amount: int, lifetime: float, speed: Vector2, gravity: Vector3, spread: float, direction: Vector3, oneshot: bool, size: float) -> GPUParticles3D:
	var particles := GPUParticles3D.new()
	particles.emitting = false
	particles.amount = amount
	particles.lifetime = lifetime
	particles.one_shot = oneshot
	particles.explosiveness = 0.95 if oneshot else 0.0
	particles.local_coords = false
	var motion := ParticleProcessMaterial.new()
	motion.direction = direction
	motion.spread = spread
	motion.initial_velocity_min = speed.x
	motion.initial_velocity_max = speed.y
	motion.gravity = gravity
	motion.scale_min = 0.45
	motion.scale_max = 1.25
	var shrink := Curve.new()
	shrink.add_point(Vector2(0, 1))
	shrink.add_point(Vector2(0.65, 0.85))
	shrink.add_point(Vector2(1, 0))
	var curve := CurveTexture.new()
	curve.curve = shrink
	motion.scale_curve = curve
	particles.process_material = motion
	var drop := SphereMesh.new()
	drop.radius = size * 0.5
	drop.height = size * 1.6
	drop.radial_segments = 8
	drop.rings = 4
	drop.material = caramel_material(Color(1.0, 0.53, 0.10, 0.91))
	particles.draw_pass_1 = drop
	particles.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(particles)
	return particles


static func dress_projectile(projectile: Node3D, core: MeshInstance3D, direction: Vector3) -> void:
	# Irregular glazed dough instead of a flat luminous yellow sphere.
	core.material_override = caramel_material(Color(0.91, 0.43, 0.08, 0.96))
	core.scale = Vector3(0.91, 0.82, 1.0)
	var glaze := caramel_material(Color(1.0, 0.73, 0.22, 0.83))
	_blob(core, Vector3(0.13, 0.07, -0.13), Vector3(0.27, 0.16, 0.24), glaze)
	_blob(core, Vector3(-0.12, -0.10, 0.10), Vector3(0.19, 0.25, 0.24), glaze)
	var tail := _droplets(projectile, 12, 0.32, Vector2(0.5, 1.1), Vector3(0, -1.8, 0), 22.0, -direction, false, 0.12)
	tail.emitting = true


static func burst(parent: Node3D, at: Vector3) -> void:
	if not is_instance_valid(parent) or not parent.is_inside_tree():
		return
	var splash := Node3D.new()
	splash.name = "CaramelSplash"
	parent.add_child(splash)
	splash.global_position = at
	var spray := _droplets(splash, 26, 0.52, Vector2(2.0, 4.4), Vector3(0, -10, 0), 112.0, Vector3.UP, true, 0.16)
	spray.emitting = true
	var glaze := caramel_material(Color(1.0, 0.57, 0.12, 0.9))
	# Expanding irregular liquid spokes; fade rapidly after the hit.
	for i in 6:
		var angle := float(i) * TAU / 6.0 + 0.22
		var axis := Vector3(cos(angle), 0.3 + 0.22 * sin(angle * 3), sin(angle)).normalized()
		var streak := _blob(splash, axis * 0.10, Vector3(0.08, 0.30, 0.08), glaze)
		streak.quaternion = Quaternion(Vector3.UP, axis)
		var tween := splash.create_tween().set_parallel(true)
		tween.tween_property(streak, "position", axis * 0.53, 0.22)
		tween.tween_property(streak, "scale", Vector3(0.01, 0.05, 0.01), 0.30)
	var cleanup := splash.create_tween()
	cleanup.tween_interval(0.85)
	cleanup.tween_callback(splash.queue_free)


func setup(actor: CharacterBody3D, rig: Skeleton3D) -> void:
	_actor = actor
	_rig = rig
	if is_instance_valid(_rig):
		_spine = _rig.find_bone("Spine")
	_sticky = caramel_material(Color(1.0, 0.56, 0.12, 0.0))
	_patches = Node3D.new()
	add_child(_patches)
	# Model-space torso patches, not a full-body overlay. Follow the animated spine.
	for info in [
		[Vector3(-0.072, 0.32, -0.117), Vector3(0.115, 0.097, 0.040), -0.32],
		[Vector3(-0.096, 0.270, -0.106), Vector3(0.043, 0.13, 0.036), 0.16],
		[Vector3(0.045, 0.294, -0.122), Vector3(0.083, 0.075, 0.035), 0.28],
		[Vector3(0.067, 0.249, -0.107), Vector3(0.035, 0.11, 0.035), -0.21],
		[Vector3(0.065, 0.32, 0.122), Vector3(0.073, 0.095, 0.040), 0.12],
		[Vector3(0.079, 0.267, 0.114), Vector3(0.031, 0.085, 0.037), -0.18],
	]:
		var patch := _blob(_patches, info[0], info[1], _sticky)
		patch.rotation.z = info[2]
		patch.set_meta("rest_scale", patch.scale)
		_flow.append(patch)
	_drips = _droplets(self, 5, 0.62, Vector2(0.0, 0.10), Vector3(0, -4.6, 0), 16.0, Vector3.DOWN, false, 0.075)
	_drips.position = Vector3(-0.28, 0.76, 0.34)
	_strand = _blob(self, Vector3.ZERO, Vector3(0.025, 0.3, 0.025), _sticky)
	_strand.hide()
	_update_patch_pose()
	refresh()


func refresh() -> void:
	_active = true
	_clock = 0.0
	if _tween != null and _tween.is_valid():
		_tween.kill()
	_drips.emitting = true
	_tween = create_tween()
	_tween.tween_method(_set_opacity, _opacity, 0.85, 0.14)


func dissolve() -> void:
	_active = false
	_drips.emitting = false
	_strand.hide()
	if _tween != null and _tween.is_valid():
		_tween.kill()
	_tween = create_tween().set_parallel(true)
	_tween.tween_method(_set_opacity, _opacity, 0.0, 0.42)
	_tween.chain().tween_callback(queue_free)


func _set_opacity(value: float) -> void:
	_opacity = value
	_sticky.albedo_color.a = value


func _update_patch_pose() -> void:
	if is_instance_valid(_rig) and _spine >= 0:
		_patches.global_transform = _rig.global_transform * _rig.get_bone_global_pose(_spine) * _rig.get_bone_global_rest(_spine).affine_inverse()
	else:
		_patches.transform = Transform3D(Basis(Vector3.UP, PI).scaled(Vector3.ONE * 2.7), Vector3.ZERO)


func _process(delta: float) -> void:
	if not is_instance_valid(_actor):
		queue_free()
		return
	_update_patch_pose()
	_clock += delta
	_drips.global_position = _patches.global_transform * Vector3(-0.096, 0.24, -0.112)
	for i in _flow.size():
		var base: Vector3 = _flow[i].get_meta("rest_scale")
		_flow[i].scale.y = base.y * (1.0 + 0.18 * sin(_clock * 4.0 + i))
	var travel := Vector3(_actor.velocity.x, 0, _actor.velocity.z)
	var pulse := maxf(0.0, sin(_clock * 8.0))
	_strand.visible = _active and travel.length() > 2.0 and pulse > 0.55
	if _strand.visible:
		var axis := (-travel.normalized() + Vector3.DOWN * 0.28).normalized()
		var length := 0.15 + 0.53 * pulse
		_strand.global_position = _patches.global_transform * Vector3(-0.096, 0.27, -0.116) + axis * length * 0.45
		_strand.global_basis = Basis(Quaternion(Vector3.UP, axis)).scaled(Vector3(0.035, 0.035, 0.035))
		_strand.scale = Vector3(0.035, length, 0.035)
