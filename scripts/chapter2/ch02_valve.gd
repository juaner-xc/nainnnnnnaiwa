class_name Ch02Valve
extends Node3D
## 通用阀门：运输站的喷气阀、Boss 战的两个场边阀都用它。
## 普通阀按 F；Boss 侧阀由冰沙弹直接凝结关闭。

const MAT := preload("res://scripts/chapter2/ch02_materials.gd")
const EMBER := preload("res://scripts/chapter2/ch02_ember_vfx.gd")
const ICE_TARGET := preload("res://scripts/chapter2/ch02_valve_ice_target.gd")
const AUDIO := preload("res://scripts/chapter2/ch02_audio.gd")

signal turned

@export var interact_range := 2.8
@export var label := "喷气阀"
@export var accent := Color("e2701f")
## 普通剧情阀可设置互动窗口；Boss 冰沙弹阀不受此限制。
@export var gated := false

var window_open := false:
	set(value):
		window_open = value
		_sync_ice_target()
var closed := false
## 窗口外按下时把提示交给场景（Boss 场用它说「它还没开始抽热」）
var hint_target: Node
var block_reason: Callable
var rim_tint := Color.TRANSPARENT
var _ice_body: StaticBody3D
var _frost: Node3D
var _frost_tween: Tween
var frozen := false
var _ember_boss_valve := false
var _ice_active := true
var _ice_hint: Label3D
var _boss_muzzle: Node3D
var _boss_core_mat: StandardMaterial3D
var _boss_charge: Tween
var _wheel: Node3D
var _spin_tween: Tween
var _light: OmniLight3D
var _indicator: MeshInstance3D
## 运输站分步指引：只有「当前该关的那个阀」亮红轮
var _hint_ring: MeshInstance3D
var _hint_tween: Tween
## 复位用的初始视觉：Boss 每一轮过载都要把「已关闭」的绿光/转轮恢复原样，
## 否则第二轮阀门看着还是关的，玩家不会再去扳。
var _indicator_base: Material
var _wheel_base_z := 0.0
var _light_base_color := Color(1.0, 0.55, 0.2)
var _light_base_energy := 1.0


func _ready() -> void:
	add_to_group("interactable")
	_build()
	set_process(false)


func get_prompt() -> String:
	if _ember_boss_valve:
		return "%s：已关闭" % label if closed else "用冰沙弹凝结 %s" % label
	if gated and not window_open:
		return "%s：现在还扳不动" % label
	if closed:
		return "%s：已关闭" % label
	if block_reason.is_valid():
		var reason := String(block_reason.call(get_tree().get_first_node_in_group("player")))
		if not reason.is_empty():
			return reason
	return "按 [F] 关闭 %s（冰晶已凝结）" % label if frozen else "按 [F] 关闭 %s" % label


func interact(who: Node) -> void:
	if _ember_boss_valve:
		return
	if closed:
		return
	if gated and not window_open:
		if is_instance_valid(hint_target) and hint_target.has_method("_announce"):
			hint_target.call("_announce", "它还没开始抽热。等管子里往回吸，再关侧阀。")
		return
	if block_reason.is_valid() and not String(block_reason.call(who)).is_empty():
		return
	if frozen:
		_break_frost()
	restore_closed()
	_spin()
	AUDIO.play_3d(self, "valve_turn", global_position, -9.0, 18.0)
	turned.emit()


func restore_closed(keep_frost := false) -> void:
	if not keep_frost:
		_clear_frost()
	closed = true
	_sync_ice_target()
	if _light != null:
		_light.light_color = Color(0.35, 1.0, 0.5)
		_light.light_energy = 0.9
	if _indicator != null:
		var ok := StandardMaterial3D.new()
		ok.albedo_color = Color(0.3, 0.9, 0.45)
		ok.emission_enabled = true
		ok.emission = Color(0.25, 0.85, 0.4)
		ok.emission_energy_multiplier = 1.8
		_indicator.material_override = ok

## 新一轮开始前把视觉状态也复位：灯回到橙色、转轮回到初始角度。
## `closed` 由调用方清；这里只管「看起来是不是还关着」。
func reset_visual() -> void:
	_clear_frost()
	closed = false
	_sync_ice_target()
	if _spin_tween != null and _spin_tween.is_valid():
		_spin_tween.kill()
		_spin_tween = null
	if _indicator != null and _indicator_base != null:
		_indicator.material_override = _indicator_base
	if _wheel != null:
		_wheel.rotation.z = _wheel_base_z
	if _light != null:
		_light.light_color = _light_base_color
		_light.light_energy = _light_base_energy


## 分步指引：地面红轮只亮在当前目标上，关掉一个再换下一个。
func set_step_hint(on: bool) -> void:
	if _hint_ring == null:
		return
	if on:
		if _hint_ring.visible:
			return
		_hint_ring.visible = true
		_hint_ring.scale = Vector3.ONE
		_hint_tween = create_tween().set_loops()
		_hint_tween.tween_property(_hint_ring, "scale", Vector3.ONE * 1.12, 0.7) \
				.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		_hint_tween.tween_property(_hint_ring, "scale", Vector3.ONE, 0.7) \
				.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	else:
		_hint_ring.visible = false
		_hint_ring.scale = Vector3.ONE
		if _hint_tween != null and _hint_tween.is_valid():
			_hint_tween.kill()
		_hint_tween = null


## 转半圈：让「按了 F」这件事有反馈
func _spin() -> void:
	if _wheel == null:
		return
	if _spin_tween != null and _spin_tween.is_valid():
		_spin_tween.kill()
	_spin_tween = create_tween()
	var end_angle := _wheel.rotation.z + PI if _ember_boss_valve else _wheel_base_z + PI
	_spin_tween.tween_property(_wheel, "rotation:z", end_angle, 0.45) \
			.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)


func _build() -> void:
	var pipe := CylinderMesh.new()
	pipe.top_radius = 0.12
	pipe.bottom_radius = 0.14
	pipe.height = 1.1
	var pipe_node := MeshInstance3D.new()
	pipe_node.mesh = pipe
	pipe_node.position.y = 0.55
	pipe_node.material_override = _metal()
	add_child(pipe_node)

	# 底座：让阀门看起来是「装在地上」的，不是插在土里
	var base := CylinderMesh.new()
	base.top_radius = 0.34
	base.bottom_radius = 0.4
	base.height = 0.16
	var base_node := MeshInstance3D.new()
	base_node.mesh = base
	base_node.position.y = 0.08
	base_node.material_override = _metal()
	add_child(base_node)
	# 底座法兰与一圈螺栓
	var flange := MeshInstance3D.new()
	var fmesh := CylinderMesh.new()
	fmesh.top_radius = 0.58
	fmesh.bottom_radius = 0.58
	fmesh.height = 0.1
	fmesh.radial_segments = 20
	flange.mesh = fmesh
	flange.position.y = 0.18
	flange.material_override = MAT.brass()
	add_child(flange)
	for i in 6:
		var a := TAU * float(i) / 6.0
		var bolt := MeshInstance3D.new()
		var bs := SphereMesh.new()
		bs.radius = 0.075
		bs.height = 0.13
		bolt.mesh = bs
		bolt.position = Vector3(cos(a) * 0.47, 0.25, sin(a) * 0.47)
		bolt.material_override = MAT.iron()
		add_child(bolt)
	# 阀体：中间一段加粗的管身
	var body := CylinderMesh.new()
	body.top_radius = 0.22
	body.bottom_radius = 0.22
	body.height = 0.5
	var body_node := MeshInstance3D.new()
	body_node.mesh = body
	body_node.position.y = 0.5
	body_node.material_override = _metal()
	add_child(body_node)
	# 两侧伸出的小支管
	for side in [-1.0, 1.0]:
		var stub := CylinderMesh.new()
		stub.top_radius = 0.11
		stub.bottom_radius = 0.11
		stub.height = 0.42
		var stub_node := MeshInstance3D.new()
		stub_node.mesh = stub
		stub_node.rotation.z = PI * 0.5
		stub_node.position = Vector3(0.3 * side, 0.5, 0)
		stub_node.material_override = _metal()
		add_child(stub_node)

	_wheel = Node3D.new()
	_wheel.position.y = 1.15
	add_child(_wheel)
	var hub := CylinderMesh.new()
	hub.top_radius = 0.1
	hub.bottom_radius = 0.1
	hub.height = 0.16
	var hub_node := MeshInstance3D.new()
	hub_node.mesh = hub
	hub_node.rotation.x = PI * 0.5
	hub_node.material_override = _metal()
	_wheel.add_child(hub_node)
	# 轮缘 + 五根辐条 + 一根握把，比四根方条更像手轮
	var rim := TorusMesh.new()
	rim.inner_radius = 0.62
	rim.outer_radius = 0.74
	var rim_node := MeshInstance3D.new()
	rim_node.mesh = rim
	rim_node.rotation.x = PI * 0.5
	var rim_material := MAT.brass() if rim_tint.a == 0.0 else MAT.iron(rim_tint)
	rim_node.material_override = rim_material
	_wheel.add_child(rim_node)
	for i in 5:
		var angle := TAU * float(i) / 5.0
		var spoke := BoxMesh.new()
		spoke.size = Vector3(0.66, 0.06, 0.06)
		var spoke_node := MeshInstance3D.new()
		spoke_node.mesh = spoke
		spoke_node.position = Vector3(cos(angle) * 0.33, sin(angle) * 0.33, 0)
		spoke_node.rotation.z = angle
		spoke_node.material_override = rim_material
		_wheel.add_child(spoke_node)
	var handle := CylinderMesh.new()
	handle.top_radius = 0.065
	handle.bottom_radius = 0.065
	handle.height = 0.22
	var handle_node := MeshInstance3D.new()
	handle_node.mesh = handle
	handle_node.position = Vector3(0.76, 0, 0)
	handle_node.rotation.z = PI * 0.5
	handle_node.material_override = MAT.brass()
	_wheel.add_child(handle_node)

	# 压力表：一块小圆盘，关阀时会亮
	var gauge := CylinderMesh.new()
	gauge.top_radius = 0.13
	gauge.bottom_radius = 0.13
	gauge.height = 0.05
	var gauge_node := MeshInstance3D.new()
	gauge_node.mesh = gauge
	gauge_node.position = Vector3(0, 0.72, -0.26)
	gauge_node.rotation.x = PI * 0.5
	var gauge_mat := StandardMaterial3D.new()
	gauge_mat.albedo_color = Color(0.85, 0.82, 0.7)
	gauge_mat.emission_enabled = true
	gauge_mat.emission = Color(1.0, 0.55, 0.2)
	gauge_mat.emission_energy_multiplier = 0.8
	gauge_node.material_override = gauge_mat
	add_child(gauge_node)

	# 指示灯：没关是橙的，关掉变绿
	_indicator = MeshInstance3D.new()
	var dot := SphereMesh.new()
	dot.radius = 0.09
	dot.height = 0.18
	_indicator.mesh = dot
	_indicator.position = Vector3(0, 1.42, 0)
	var warn := StandardMaterial3D.new()
	warn.albedo_color = accent
	warn.emission_enabled = true
	warn.emission = accent
	warn.emission_energy_multiplier = 2.0
	_indicator.material_override = warn
	add_child(_indicator)

	# 分步指引的红轮：平铺在底座外圈，默认不显示，由场景挑「当前该关的那一个」
	_hint_ring = MeshInstance3D.new()
	_hint_ring.name = "StepHint"
	var hint_mesh := TorusMesh.new()
	hint_mesh.inner_radius = 0.82
	hint_mesh.outer_radius = 1.0
	_hint_ring.mesh = hint_mesh
	_hint_ring.position = Vector3(0, 0.09, 0)
	var hint_mat := StandardMaterial3D.new()
	hint_mat.albedo_color = Color(1.0, 0.24, 0.1, 0.85)
	hint_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	hint_mat.emission_enabled = true
	hint_mat.emission = Color(1.0, 0.26, 0.1)
	hint_mat.emission_energy_multiplier = 3.0
	hint_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_hint_ring.material_override = hint_mat
	_hint_ring.visible = false
	add_child(_hint_ring)

	# 指示灯本身就是自发光的，不再额外挂一盏点光源
	_light = null

	# 记下初始状态，供 Boss 每轮过载前复位
	_indicator_base = warn
	_wheel_base_z = _wheel.rotation.z
	if _light != null:
		_light_base_color = _light.light_color
		_light_base_energy = _light.light_energy


func _metal() -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(0.34, 0.32, 0.30)
	material.roughness = 0.55
	material.metallic = 0.4
	return material


func enable_ember_boss_fx() -> void:
	if _ember_boss_valve:
		return
	_ember_boss_valve = true
	_build_lava_nozzle()
	remove_from_group("interactable")
	_ice_hint = Label3D.new()
	_ice_hint.position = Vector3(0, 2.95, 0)
	_ice_hint.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_ice_hint.font_size = 52
	_ice_hint.pixel_size = 0.011
	_ice_hint.outline_size = 8
	add_child(_ice_hint)
	_add_ice_target()
	_sync_ice_target()
	set_process(true)


func _process(delta: float) -> void:
	if window_open and not closed and not frozen and is_instance_valid(_wheel):
		_wheel.rotation.z = fposmod(_wheel.rotation.z + delta * 0.60, TAU)


func _sync_ice_target() -> void:
	if is_instance_valid(_ice_body):
		_ice_body.set_deferred("collision_layer", 32 if _ice_active and not closed else 0)
	if is_instance_valid(_ice_hint):
		_ice_hint.visible = _ice_active
		_ice_hint.text = "%s · 已封冻" % label if closed else "%s · 熔岩喷口\n用冰沙弹攻击发光核心" % label
		_ice_hint.modulate = Color("9ef8b7") if closed else Color("fff0b6")
		_ice_hint.position.y = 2.65 if closed else 2.95
	if is_instance_valid(_boss_muzzle):
		_update_nozzle_state()


func disable_boss_valve() -> void:
	_ice_active = false
	_sync_ice_target()


func _add_ice_target() -> void:
	var body := ICE_TARGET.new() as StaticBody3D
	body.name = "IceOnlyTarget"
	body.collision_layer = 32 if _ice_active and not closed else 0
	body.collision_mask = 0
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(2.35, 2.45, 2.05)
	shape.shape = box
	shape.position = Vector3(0, 1.30, 0.28)
	body.add_child(shape)
	add_child(body)
	_ice_body = body


func receive_ice_hit(_at: Vector3) -> void:
	if not _ember_boss_valve or not _ice_active or closed or frozen or not is_instance_valid(_wheel):
		return
	frozen = true
	if is_instance_valid(_boss_muzzle):
		EMBER.ice_hit(self, _boss_muzzle.global_position, 0.85)
	if _spin_tween != null and _spin_tween.is_valid():
		_spin_tween.kill()
	_frost = Node3D.new()
	_frost.name = "FrozenWheel"
	_wheel.add_child(_frost)
	var ice := StandardMaterial3D.new()
	ice.albedo_color = Color(0.48, 0.80, 1.0)
	ice.emission_enabled = true
	ice.emission = Color(0.23, 0.63, 0.95)
	ice.emission_energy_multiplier = 0.38
	ice.roughness = 0.38
	for i in 15:
		var angle := TAU * i / 15.0
		var shard := MeshInstance3D.new()
		var crystal := CylinderMesh.new()
		crystal.top_radius = 0.025
		crystal.bottom_radius = 0.13 + 0.035 * sin(i * 3.1)
		crystal.height = 0.29 + 0.12 * cos(i * 2.3)
		crystal.radial_segments = 5
		shard.mesh = crystal
		shard.material_override = ice
		_frost.add_child(shard)
		shard.position = Vector3(cos(angle) * 0.65, sin(angle) * 0.65, 0.06)
		shard.rotation.z = angle - PI * 0.5
		shard.rotation.x = 0.30 * sin(i * 2.1)
		shard.scale = Vector3.ONE * 0.02
	_frost_tween = create_tween().set_parallel(true)
	for i in _frost.get_child_count():
		_frost_tween.tween_property(_frost.get_child(i), "scale", Vector3.ONE, 0.25).set_delay(i * 0.025).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	# 命中就关闭，保留冰晶和自动转轮动画，不等待 F 或蓄力。
	restore_closed(true)
	_spin()
	AUDIO.play_3d(self, "valve_turn", global_position, -9.0, 18.0)
	turned.emit()
	if is_instance_valid(hint_target) and hint_target.has_method("_announce"):
		hint_target.call("_announce", "%s 已凝结关闭！" % label)


func _break_frost() -> void:
	var root := get_tree().current_scene as Node3D
	if root != null and is_instance_valid(_wheel):
		EMBER.ice_hit(root, _wheel.global_position, 0.72)
	_clear_frost()


func _clear_frost() -> void:
	frozen = false
	if _frost_tween != null and _frost_tween.is_valid():
		_frost_tween.kill()
	_frost_tween = null
	if is_instance_valid(_frost):
		_frost.queue_free()
	_frost = null

# Dedicated arena model. Transport-station and tent valves keep the original model.
func _build_lava_nozzle() -> void:
	for child in get_children():
		if child is Node3D and child != _wheel and child != _hint_ring:
			child.hide()
	for child in _wheel.get_children():
		if child is Node3D:
			child.hide()
	_wheel.position = Vector3(0, 1.45, 0.81)
	var armor := MAT.iron(Color("55535b"))
	var brass := MAT.brass(Color("bc8a48"))
	var dark := MAT.iron(Color("26232a"))
	# Anchored industrial plinth, pressure vessel, reinforced braces and rivets.
	_nozzle_cylinder(self, Vector3(0, 0.16, 0), 1.05, 1.22, 0.32, dark)
	_nozzle_cylinder(self, Vector3(0, 0.40, 0), 0.96, 1.04, 0.18, brass)
	_nozzle_cylinder(self, Vector3(0, 1.27, -0.18), 0.73, 0.88, 1.62, armor)
	_nozzle_cylinder(self, Vector3(0, 2.13, -0.18), 0.57, 0.73, 0.30, brass)
	for side in [-1.0, 1.0]:
		_nozzle_box(self, Vector3(side * 0.81, 0.63, -0.1), Vector3(0.30, 1.0, 1.17), dark)
		_nozzle_box(self, Vector3(side * 0.83, 0.91, 0.20), Vector3(0.35, 0.16, 0.82), brass)
		var pipe := _nozzle_cylinder(self, Vector3(side * 0.64, 1.68, -0.55), 0.15, 0.15, 0.94, brass)
		pipe.rotation.x = PI * 0.5
	for i in 8:
		var a := TAU * float(i) / 8.0
		_nozzle_cylinder(self, Vector3(cos(a) * 0.94, 0.51, sin(a) * 0.94), 0.09, 0.09, 0.15, armor)
	# Broad armored collar, dark recessed bore and a visibly molten central target.
	var collar := _nozzle_cylinder(self, Vector3(0, 1.45, 0.43), 0.76, 0.61, 0.85, armor)
	collar.rotation.x = PI * 0.5
	_nozzle_ring(self, Vector3(0, 1.45, 0.86), 0.64, 0.82, brass)
	var bore := _nozzle_cylinder(_wheel, Vector3(0, 0, 0.11), 0.60, 0.60, 0.17, dark)
	bore.rotation.x = PI * 0.5
	_boss_core_mat = StandardMaterial3D.new()
	_boss_core_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_boss_core_mat.albedo_color = Color("ff9c28")
	_boss_core_mat.emission_enabled = true
	_boss_core_mat.emission = Color("ff5520")
	_boss_core_mat.emission_energy_multiplier = 2.5
	# Hot side vents remain recognizable from behind the turret.
	for side in [-1.0, 1.0]:
		for j in 3:
			_nozzle_box(self, Vector3(side * 0.75, 1.16 + j * 0.19, -0.18), Vector3(0.10, 0.075, 0.53), _boss_core_mat)
	# Low solid base prevents walking through the large machine without blocking ice shots into its upper core.
	var base_body := StaticBody3D.new()
	base_body.name = "NozzleBase"
	base_body.collision_layer = 1
	base_body.collision_mask = 0
	var base_shape := CollisionShape3D.new()
	var base_collider := CylinderShape3D.new()
	base_collider.radius = 0.92
	base_collider.height = 0.82
	base_shape.shape = base_collider
	base_shape.position.y = 0.41
	base_body.add_child(base_shape)
	add_child(base_body)
	var core := _nozzle_cylinder(_wheel, Vector3(0, 0, 0.21), 0.43, 0.43, 0.10, _boss_core_mat)
	core.rotation.x = PI * 0.5
	_nozzle_ring(_wheel, Vector3(0, 0, 0.28), 0.45, 0.53, _boss_core_mat)
	for i in 6:
		var angle := TAU * float(i) / 6.0
		var tooth := _nozzle_box(_wheel, Vector3(cos(angle) * 0.67, sin(angle) * 0.67, 0.21), Vector3(0.18, 0.13, 0.16), brass)
		tooth.rotation.z = angle
	_boss_muzzle = Node3D.new()
	_boss_muzzle.position = Vector3(0, 1.45, 1.36)
	add_child(_boss_muzzle)
	_hint_ring.position.y = 0.08
	_hint_ring.scale = Vector3.ONE * 1.35

func _nozzle_cylinder(parent: Node3D, at: Vector3, top: float, bottom: float, height: float, material: Material) -> MeshInstance3D:
	var mesh := CylinderMesh.new()
	mesh.top_radius = top
	mesh.bottom_radius = bottom
	mesh.height = height
	mesh.radial_segments = 24
	return _nozzle_mesh(parent, mesh, at, material)

func _nozzle_box(parent: Node3D, at: Vector3, size: Vector3, material: Material) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	return _nozzle_mesh(parent, mesh, at, material)

func _nozzle_ring(parent: Node3D, at: Vector3, inner: float, outer: float, material: Material) -> void:
	var mesh := TorusMesh.new()
	mesh.inner_radius = inner
	mesh.outer_radius = outer
	mesh.rings = 32
	mesh.ring_segments = 10
	var node := _nozzle_mesh(parent, mesh, at, material)
	node.rotation.x = PI * 0.5

func _nozzle_mesh(parent: Node3D, mesh: Mesh, at: Vector3, material: Material) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.material_override = material
	node.position = at
	parent.add_child(node)
	return node

func _update_nozzle_state() -> void:
	if _boss_charge != null and _boss_charge.is_valid():
		_boss_charge.kill()
	_boss_core_mat.albedo_color = Color("b9e9ff") if closed else (Color("ffb444") if _ice_active else Color("353535"))
	_boss_core_mat.emission = Color("5ca9e4") if closed else Color("ff4b13")
	_boss_core_mat.emission_energy_multiplier = 0.65 if closed else (2.5 if _ice_active else 0.0)
	_hint_ring.visible = _ice_active and not closed

func can_fire_lava() -> bool:
	return _ember_boss_valve and _ice_active and not closed and is_instance_valid(_boss_muzzle)

func aim_lava_at(at: Vector3) -> void:
	if not can_fire_lava():
		return
	var direction := at - global_position
	direction.y = 0.0
	if direction.length_squared() > 0.01:
		rotation.y = atan2(direction.x, direction.z)
	if _boss_charge != null and _boss_charge.is_valid():
		_boss_charge.kill()
	_boss_charge = create_tween()
	_boss_charge.tween_property(_boss_core_mat, "emission_energy_multiplier", 6.0, 0.8)

func lava_fire_origin() -> Vector3:
	return _boss_muzzle.global_position

func show_lava_discharge() -> void:
	if not can_fire_lava():
		return
	EMBER.burst(self, EMBER.FIRE, lava_fire_origin(), 0.42, Color("ffab50"), 0.75)
	_update_nozzle_state()