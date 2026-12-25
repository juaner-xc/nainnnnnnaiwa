class_name Ch02Boss
extends StaticBody3D
## 千席宴炉（白模）。
##
## 规模严格控制：一个固定炉体、三种招式、两个场边阀门。
##   1) 地面喷高温蒸汽   —— 看预警躲开（运输站教过）
##   2) 开炉喷射焦块      —— 横向躲 / 借掩体挡（仓库没做，先留招式）
##   3) 过载蓄力          —— 冰沙弹凝结侧阀中断，制造输出窗口
##
## 玩家目前还没有生命值，所以招式只做「压迫感 + 失败惩罚」：
## 过载没被中断，Boss 会回一大截血，而不是秒杀玩家。

signal defeated

const ENEMY_GROUP := "enemies"
const EMBER := preload("res://scripts/chapter2/ch02_ember_vfx.gd")
const MAT := preload("res://scripts/chapter2/ch02_materials.gd")
const HEAT := preload("res://scripts/chapter2/ch02_heat_haze.gd")
const AUDIO := preload("res://scripts/chapter2/ch02_audio.gd")

enum State { IDLE, VENT_TELEGRAPH, VENT, FAN_TELEGRAPH, FAN, OVERLOAD, STAGGER, DEAD }

## 血量与 CH02_BOSS_HP 对齐（combat_balance.gd）。
@export var max_hp := 380.0
@export var vent_telegraph := 1.1
@export var vent_active := 0.6
@export var overload_charge := 7.5
@export var overload_heal := 100.0
@export var stagger_time := 4.0

## 过载窗口里，带 overload_bonus tag 的菜额外增伤（原先是写死查熔岩硬糖）
const OVERLOAD_BONUS := 1.5

var hp := 380.0
## 近战判定会给 Boss 加一点攻击距离（与第一章一致）
var is_boss := true
var state := State.IDLE:
	set(value):
		state = value
		_refresh_target_status()
var _timer := 0.0
var _cycle := 0
var _arena_center := Vector3.ZERO
var _vent_points: Array = []
var _valves: Array = []
var _valves_used := 0
var _pressure_warning: Node3D
var _core: MeshInstance3D
var _bar: MeshInstance3D
var _bar_back: MeshInstance3D
var _target_label: Label3D
var _front: Node3D
var _target_ring_mat: StandardMaterial3D
var _hit_tween: Tween
var _target_ring: MeshInstance3D
var _lava_face: MeshInstance3D
var _core_light: OmniLight3D
var _core_charge: Tween
## 灼烧：烤肉串这类料理挂上来的持续伤害，0.5 秒一跳（与两套杂兵同口径）
var _burn_left := 0.0
var _burn_tick := 0.0
var _burn_dps := 0.0


func _ready() -> void:
	add_to_group(ENEMY_GROUP)
	add_to_group("ch02_ember_boss")
	hp = max_hp
	_build()


func setup_arena(center: Vector3, vent_points: Array) -> void:
	_arena_center = center
	_vent_points = vent_points
	if is_instance_valid(_front):
		var toward := center - global_position
		if Vector2(toward.x, toward.z).length_squared() > 0.01:
			_front.rotation.y = atan2(toward.x, toward.z)


func register_valve(valve: Node) -> void:
	_valves.append(valve)
	if valve.has_method("enable_ember_boss_fx"):
		valve.call("enable_ember_boss_fx")


## 过载窗口开着没有。炉压取火口靠这个判断能不能借火。
func is_overload() -> bool:
	return state == State.OVERLOAD


func get_furnace_heat() -> float:
	if state == State.DEAD:
		return 0.0
	if state == State.OVERLOAD:
		var progress := 1.0 - clampf(_timer / maxf(overload_charge, 0.01), 0.0, 1.0)
		return lerpf(2.4, 9.5, smoothstep(0.0, 1.0, progress))
	return 2.4


func take_damage(amount: float, _knockback := Vector3.ZERO) -> void:
	if state == State.DEAD:
		return
	var dealt := amount * damage_window_mult()
	hp = maxf(0.0, hp - dealt)
	_refresh_health_bar()
	_flash()
	if hp <= 0.0:
		_die()


## 这一下能打进去多少倍（方案 §3.6）。硬直 ×2 是炉子自己给的窗口；
## 过载窗口开着、且玩家身上有带 overload_bonus tag 的菜，再 ×1.5。
## 灼烧每跳也走 take_damage，所以硬直期间烤着的肉串一样吃这个倍率。
func damage_window_mult() -> float:
	var mult := 2.0 if state == State.STAGGER else 1.0
	if state == State.OVERLOAD and _player_has_tag("overload_bonus"):
		mult *= float(OVERLOAD_BONUS)
	return mult


## 灼烧：dps 点每秒，seconds 秒。重复挂取更高一档，不叠层（与两套杂兵同规则）。
func apply_burn(dps: float, seconds: float) -> void:
	if state == State.DEAD:
		return
	_burn_dps = maxf(_burn_dps, dps)
	_burn_left = maxf(_burn_left, seconds)
	# 第一跳延后半秒，别让「这一下挨了多少」里混进一跳灼烧
	_burn_tick = maxf(_burn_tick, 0.5)


func is_burning() -> bool:
	return _burn_left > 0.0


func _tick_burn(delta: float) -> void:
	if _burn_left <= 0.0:
		return
	_burn_left = maxf(0.0, _burn_left - delta)
	_burn_tick -= delta
	if _burn_left <= 0.0:
		_burn_dps = 0.0
		return
	if _burn_tick > 0.0:
		return
	_burn_tick = 0.5
	take_damage(_burn_dps * 0.5)


func restore_defeated() -> void:
	_clear_pressure_warning()
	hp = 0.0
	state = State.DEAD
	_disable_valve_targets()
	remove_from_group(ENEMY_GROUP)
	set_process(false)
	if _bar != null:
		_bar.hide()
	if _core != null:
		_core.hide()
	scale = Vector3(1.0, 0.2, 1.0)


## 玩家身上这道菜的 buff 还剩多少秒，0 表示没在生效
func _player_buff(id: String) -> float:
	var target := get_tree().get_first_node_in_group("player")
	if target == null:
		return 0.0
	if target.has_method("buff_left"):
		return float(target.call("buff_left", id))
	return 0.0


## 玩家身上有没有带某个 tag 的菜在生效（overload_bonus 这类窗口增伤用）
func _player_has_tag(tag: String) -> bool:
	var target := get_tree().get_first_node_in_group("player")
	if target == null or not target.has_method("has_active_tag"):
		return false
	return bool(target.call("has_active_tag", tag))


## Boss 用的接口：玩家用冰沙弹打会调到这里
func apply_slow(_strength: float, _duration: float) -> void:
	pass


func is_phase_two() -> bool:
	return state != State.DEAD and hp <= max_hp * 0.5


## 冰沙弹凝结后，侧阀在本次战斗中保持关闭；蓄力会被中断。
func on_valve_turned() -> void:
	if state == State.DEAD:
		return
	_valves_used += 1
	if state == State.OVERLOAD:
		_enter_stagger(_sealed_stagger_time())
	elif state == State.STAGGER:
		_timer = maxf(_timer, _sealed_stagger_time())


func _sealed_stagger_time() -> float:
	return stagger_time + 3.0 if _valves_used >= 2 else stagger_time


func translate_arena(offset: Vector3) -> void:
	_arena_center += offset
	for i in _vent_points.size():
		_vent_points[i] += offset


func is_engaged_at(at: Vector3) -> bool:
	return state != State.DEAD and at.distance_to(_arena_center) <= 32.0


func _process(delta: float) -> void:
	# 灼烧在「玩家没进场」时也要烧：肉串是玩家自己烤上去的，不能靠站位决定掉不掉血
	_tick_burn(delta)
	var target := get_tree().get_first_node_in_group("player") as Node3D
	if target == null or not is_engaged_at(target.global_position):
		return
	_timer -= delta
	match state:
		State.IDLE:
			if _timer <= 0.0:
				_cycle += 1
				# 每三次一轮过载，节奏固定，玩家学得会
				# 三招轮换：喷蒸汽 → 喷焦块 → 喷蒸汽 → 过载
				if _cycle % 4 == 0:
					_start_overload()
				elif _cycle % 4 == 2:
					_start_fan()
				else:
					_start_vents()
		State.VENT_TELEGRAPH:
			if _timer <= 0.0:
				_erupt_vents()
				state = State.VENT
				_timer = vent_active
		State.VENT:
			if _timer <= 0.0:
				state = State.IDLE
				_timer = 2.4
		State.FAN_TELEGRAPH:
			if _timer <= 0.0:
				_spit_fan()
				state = State.FAN
				_timer = 0.8
		State.FAN:
			if _timer <= 0.0:
				state = State.IDLE
				_timer = 2.2
		State.OVERLOAD:
			if is_instance_valid(_pressure_warning):
				var fill := _pressure_warning.get_node("FillRing") as Node3D
				var spread := clampf(1.0 - _timer / maxf(overload_charge, 0.01), 0.05, 1.0)
				fill.scale = Vector3(spread, 1.0, spread)
			if _timer <= 0.0:
				# 没被中断：炉子把压力吞回去，回一大截血
				hp = minf(max_hp, hp + overload_heal)
				_refresh_health_bar()
				_clear_pressure_warning()
				if _core != null:
					(_core.material_override as StandardMaterial3D).emission_energy_multiplier = 2.2
				EMBER.pressure_hit(self, _arena_center, 17.5)
				if target.has_method("request_shake"):
					target.call("request_shake", 0.12, 0.18)
				_burst(_arena_center, 26.0)
				state = State.IDLE
				_timer = 2.0
				_set_valve_window(false)
		State.STAGGER:
			if _timer <= 0.0:
				state = State.IDLE
				_timer = 2.0
				_set_valve_window(false)


func _start_vents() -> void:
	state = State.VENT_TELEGRAPH
	_timer = vent_telegraph
	for point in _vent_points:
		var warning := MeshInstance3D.new()
		var cylinder := CylinderMesh.new()
		cylinder.top_radius = 1.6
		cylinder.bottom_radius = 1.6
		cylinder.height = 0.06
		warning.mesh = cylinder

		var material := StandardMaterial3D.new()
		material.albedo_color = Color(1.0, 0.3, 0.1, 0.5)
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		warning.material_override = material
		add_child(warning)
		warning.global_position = point + Vector3(0, 0.05, 0)
		var tween := create_tween()
		tween.tween_property(material, "albedo_color:a", 0.85, vent_telegraph)
		get_tree().create_timer(vent_telegraph + vent_active + 0.3).timeout.connect(
				func() -> void:
					if is_instance_valid(warning):
						warning.queue_free())


## 第二招：开炉吸入，然后横向喷出一排焦块。
## 玩家要横向躲，或者借石柱挡——石柱是现成的掩体。
func _start_fan() -> void:
	state = State.FAN_TELEGRAPH
	_timer = 1.0
	var player := get_tree().get_first_node_in_group("player") as Node3D
	if player != null:
		for valve in _valves:
			if is_instance_valid(valve) and valve.can_fire_lava():
				valve.aim_lava_at(player.global_position)
	if _core != null:
		var material := _core.material_override as StandardMaterial3D
		if material != null:
			_core_charge = create_tween()
			_core_charge.tween_property(material, "emission_energy_multiplier", 5.0, 1.0)


func _spit_fan() -> void:
	var target: Node3D = null
	var scene := get_tree().current_scene
	if scene != null:
		target = scene.find_child("CavePlayer", true, false) as Node3D
	var direction := Vector3(-1.0, 0.0, 0.0)
	if target != null:
		var to := target.global_position - global_position
		to.y = 0.0
		if to.length() > 0.1:
			direction = to.normalized()
	var projectile_scene: PackedScene = load("res://scenes/enemy_projectile.tscn")
	if projectile_scene == null:
		return
	# 料理联动：嘴里的乳酱糊住一层，喷过来的热流滑掉三成
	var spray_damage := 8.0
	var launchers: Array = []
	for valve in _valves:
		if is_instance_valid(valve) and valve.can_fire_lava():
			launchers.append(valve)
			valve.show_lava_discharge()
	for i in 5:
		var spread := deg_to_rad(-24.0 + 12.0 * float(i))
		var shot := projectile_scene.instantiate()
		scene.add_child(shot)
		var origin := global_position + Vector3(0, 2.2, 0) + direction * 2.2
		var shot_direction := direction
		if not launchers.is_empty():
			var launcher = launchers[i % launchers.size()]
			origin = launcher.lava_fire_origin()
			shot_direction = launcher.global_basis.z.normalized()
		shot.configure(origin, shot_direction.rotated(Vector3.UP, spread), spray_damage, 9.0, Color("c2501e"))
		shot.add_to_group("boss_projectiles")
		shot.call("enable_ember_lava")
	if _core != null:
		var material := _core.material_override as StandardMaterial3D
		if material != null:
			material.emission_energy_multiplier = 2.2


func _erupt_vents() -> void:
	for point in _vent_points:
		_burst(point, 8.0)
		var haze := HEAT.place(self, to_local(point) + Vector3.UP * 2.1,
				Vector2(3.6, 4.2), 7.0, 47.0)
		haze.call("fade_to", 0.0, vent_active + 0.22)
		var cleanup := haze.create_tween()
		cleanup.tween_interval(vent_active + 0.22)
		cleanup.tween_callback(haze.queue_free)


func _start_overload() -> void:
	# 提前凝结的阀门同样有效，主炉不能再完成回吸回血。
	if _valves_used > 0:
		_enter_stagger(_sealed_stagger_time())
		return
	state = State.OVERLOAD
	AUDIO.play_3d(self, "boss_roar", global_position + Vector3(0.0, 2.0, 0.0), -3.0, 70.0)
	AUDIO.play_3d(self, "pipe_suck", global_position + Vector3(0.0, 2.0, 0.0), -10.0, 40.0)
	_timer = overload_charge
	_clear_pressure_warning()
	_pressure_warning = EMBER.pressure_warning(self, _arena_center, 17.5, overload_charge)
	_set_valve_window(true)
	if _core != null:
		var material := _core.material_override as StandardMaterial3D
		if material != null:
			_core_charge = create_tween()
			_core_charge.tween_property(material, "emission_energy_multiplier", 6.0, overload_charge)


## 蓄力窗口只控制阀轮空转动画，不限制冰沙弹命中。
func _set_valve_window(open: bool) -> void:
	for valve in _valves:
		if is_instance_valid(valve):
			valve.window_open = open


func _enter_stagger(duration: float) -> void:
	_clear_pressure_warning()
	state = State.STAGGER
	_set_valve_window(false)
	_timer = duration
	if _core != null:
		var material := _core.material_override as StandardMaterial3D
		if material != null:
			material.emission_energy_multiplier = 0.6
	_core.rotation.z = 0.12


func _disable_valve_targets() -> void:
	_set_valve_window(false)
	for valve in _valves:
		if is_instance_valid(valve) and valve.has_method("disable_boss_valve"):
			valve.call("disable_boss_valve")


func _reset_valves() -> void:
	for valve in _valves:
		if is_instance_valid(valve):
			# 只清 closed 不够：指示灯、转轮还停在「已关闭」，第二轮会被误读成扳过了。
			if valve.has_method("reset_visual"):
				valve.call("reset_visual")
			else:
				valve.closed = false


func _burst(at: Vector3, radius: float) -> void:
	var steam := CPUParticles3D.new()
	steam.one_shot = true
	steam.amount = 60
	steam.lifetime = 1.2
	steam.explosiveness = 0.9
	steam.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	steam.emission_sphere_radius = radius * 0.4
	steam.direction = Vector3(0, 1, 0)
	steam.spread = 60.0
	steam.initial_velocity_min = 3.0
	steam.initial_velocity_max = 6.0
	steam.gravity = Vector3(0, 2.0, 0)
	steam.scale_amount_min = 0.6
	steam.scale_amount_max = 1.8
	steam.color = Color(0.95, 0.9, 0.85, 0.33)
	HEAT.style_steam(steam, 2.0)
	add_child(steam)
	steam.global_position = at
	steam.emitting = true
	get_tree().create_timer(2.0).timeout.connect(func() -> void:
		if is_instance_valid(steam):
			steam.queue_free())


func _flash() -> void:
	if not is_instance_valid(_target_ring):
		return
	if _hit_tween != null and _hit_tween.is_valid():
		_hit_tween.kill()
	var normal := _target_color()
	_target_ring_mat.albedo_color = Color("fff6d9")
	_target_ring_mat.emission = Color("fff6d9")
	_target_ring.scale = Vector3.ONE * 1.04
	_hit_tween = create_tween().set_parallel(true)
	_hit_tween.tween_property(_target_ring_mat, "albedo_color", normal, 0.20)
	_hit_tween.tween_property(_target_ring_mat, "emission", normal, 0.20)
	_hit_tween.tween_property(_target_ring, "scale", Vector3.ONE, 0.20)

func _die() -> void:
	_clear_pressure_warning()
	state = State.DEAD
	_disable_valve_targets()
	# 炉体塌下去的那一下：闷响压住，别做成爆炸
	AUDIO.play_3d(self, "clank", global_position + Vector3(0.0, 1.5, 0.0), -3.0, 80.0)
	_burst(global_position + Vector3(0, 2.0, 0), 6.0)
	defeated.emit()
	if _core != null:
		_core.visible = false
	var tween := create_tween()
	tween.tween_property(self, "scale", Vector3(1.0, 0.2, 1.0), 1.2) \
			.set_trans(Tween.TRANS_SINE)


func _build() -> void:
	var iron := MAT.iron(Color("d7b9a0"))
	iron.metallic = 0.28
	iron.emission_enabled = true
	iron.emission = Color("865135")
	iron.emission_energy_multiplier = 0.32
	var dark := MAT.iron(Color("8c7770"))
	dark.metallic = 0.25
	dark.emission_enabled = true
	dark.emission = Color("41271f")
	dark.emission_energy_multiplier = 0.20
	var brass := MAT.brass(Color("ffe4ac"))
	brass.metallic = 0.34
	brass.emission_enabled = true
	brass.emission = Color("ba7131")
	brass.emission_energy_multiplier = 0.28
	# Heavy industrial silhouette with an anchored base and stacked boiler bands.
	_furnace_cylinder(self, Vector3(0, 0.18, 0), 3.05, 3.20, 0.36, dark)
	_furnace_cylinder(self, Vector3(0, 0.53, 0), 3.0, 3.12, 0.34, brass)
	_furnace_cylinder(self, Vector3(0, 2.75, 0), 2.58, 2.95, 4.2, iron)
	_furnace_cylinder(self, Vector3(0, 1.03, 0), 2.97, 3.02, 0.22, dark)
	_furnace_cylinder(self, Vector3(0, 4.55, 0), 2.73, 2.82, 0.28, brass)
	_furnace_cylinder(self, Vector3(0, 4.91, 0), 2.05, 2.76, 0.48, dark)
	_furnace_cylinder(self, Vector3(0, 5.18, 0), 1.70, 2.05, 0.18, brass)
	for i in 12:
		var angle := TAU * float(i) / 12.0
		_furnace_cylinder(self, Vector3(cos(angle) * 2.82, 0.77, sin(angle) * 2.82), 0.11, 0.11, 0.20, iron)
	# Chimneys and brass pressure flanges identify it as a furnace from any angle.
	for side in [-1.0, 1.0]:
		_furnace_cylinder(self, Vector3(0.7, 5.55, side * 1.25), 0.30, 0.37, 1.45, dark)
		_furnace_cylinder(self, Vector3(0.7, 6.27, side * 1.25), 0.47, 0.42, 0.23, brass)
		_furnace_cylinder(self, Vector3(0.7, 6.40, side * 1.25), 0.31, 0.31, 0.08, dark)
	# Front is mounted toward the arena, not sideways behind its own cylinder.
	_front = Node3D.new()
	_front.name = "ArenaFacingFurnaceMouth"
	_front.rotation.y = -PI * 0.5
	add_child(_front)
	var collar := _furnace_cylinder(_front, Vector3(0, 2.70, 2.57), 1.60, 1.45, 0.54, dark)
	collar.rotation.x = PI * 0.5
	var border := _furnace_cylinder(_front, Vector3(0, 2.70, 2.86), 1.51, 1.51, 0.20, brass)
	border.rotation.x = PI * 0.5
	var bore := _furnace_cylinder(_front, Vector3(0, 2.70, 3.00), 1.34, 1.34, 0.10, dark)
	bore.rotation.x = PI * 0.5
	_core = MeshInstance3D.new()
	_core.name = "MoltenFurnaceCore"
	var core_mesh := SphereMesh.new()
	core_mesh.radius = 1.14
	core_mesh.height = 2.28
	core_mesh.radial_segments = 32
	core_mesh.rings = 16
	_core.mesh = core_mesh
	_core.position = Vector3(0, 2.70, 3.11)
	_core.scale = Vector3(1.0, 1.0, 0.21)
	var core_material := StandardMaterial3D.new()
	core_material.albedo_color = Color("ffb344")
	core_material.emission_enabled = true
	core_material.emission = Color("ff4913")
	core_material.emission_energy_multiplier = 2.2
	core_material.roughness = 0.68
	_core.material_override = core_material
	_front.add_child(_core)
	# Existing animated lava shader gives the broad core a molten, textured surface.
	var molten := MAT.LAVA_POOL.duplicate() as ShaderMaterial
	molten.set_shader_parameter("crust_color", Color("9e2f0c"))
	molten.set_shader_parameter("hot_color", Color("ff5815"))
	molten.set_shader_parameter("core_color", Color("ffdc75"))
	molten.set_shader_parameter("vein_power", 0.8)
	molten.set_shader_parameter("scale", 2.0)
	molten.set_shader_parameter("glow_gain", 1.25)
	_lava_face = _furnace_cylinder(_front, Vector3(0, 2.70, 3.37), 0.89, 0.89, 0.035, molten)
	_lava_face.rotation.x = PI * 0.5
	_target_ring_mat = StandardMaterial3D.new()
	_target_ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_target_ring_mat.emission_enabled = true
	_target_ring_mat.emission_energy_multiplier = 1.5
	_target_ring_mat.albedo_color = Color("ffc149")
	_target_ring_mat.emission = Color("ffc149")
	var ring := TorusMesh.new()
	ring.inner_radius = 1.13
	ring.outer_radius = 1.25
	ring.rings = 48
	ring.ring_segments = 10
	_target_ring = _furnace_mesh(_front, ring, Vector3(0, 2.70, 3.20), _target_ring_mat)
	_target_ring.name = "FurnaceTargetRing"
	_target_ring.rotation.x = PI * 0.5
	for i in 8:
		var angle := TAU * float(i) / 8.0
		var rivet := _furnace_cylinder(_front, Vector3(cos(angle) * 1.44, 2.70 + sin(angle) * 1.44, 3.03), 0.09, 0.09, 0.13, iron)
		rivet.rotation.x = PI * 0.5
	for side in [-1.0, 1.0]:
		_furnace_cylinder(_front, Vector3(side * 1.92, 2.9, 2.09), 0.19, 0.19, 2.6, brass)
		for height in [1.65, 4.10]:
			_furnace_cylinder(_front, Vector3(side * 1.92, height, 2.09), 0.31, 0.31, 0.22, iron)
	# Hot vertical slits on both sides make the machine readable even off-axis.
	for side in [-1.0, 1.0]:
		var vent := Node3D.new()
		vent.rotation.y = side * PI * 0.5
		_front.add_child(vent)
		var panel := _furnace_box(vent, Vector3(0, 2.65, 2.68), Vector3(1.24, 2.0, 0.24), dark)
		for j in 4:
			_furnace_box(panel, Vector3(0, -0.60 + j * 0.40, 0.15), Vector3(0.90, 0.16, 0.10), core_material)
	_core_light = OmniLight3D.new()
	_core_light.position = Vector3(0, 2.70, 3.55)
	_core_light.light_color = Color("ff8f36")
	_core_light.light_energy = 2.4
	_core_light.omni_range = 12.0
	_front.add_child(_core_light)
	# Main body remains the damage receiver; the visible core is guidance, not a new hit restriction.
	collision_layer = 3
	collision_mask = 1
	var shape := CollisionShape3D.new()
	var cylinder := CylinderShape3D.new()
	cylinder.radius = 3.0
	cylinder.height = 5.2
	shape.shape = cylinder
	shape.position.y = 2.6
	add_child(shape)
	_target_label = Label3D.new()
	_target_label.name = "MainFurnaceTargetLabel"
	_target_label.position = Vector3(0, 4.65, 3.42)
	_target_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_target_label.font_size = 64
	_target_label.pixel_size = 0.010
	_target_label.outline_size = 10
	_front.add_child(_target_label)
	_bar_back = _make_health_quad(Vector2(4.6, 0.30), Color("39271b"), 0)
	_bar = _make_health_quad(Vector2(4.4, 0.18), Color("ff8d32"), 1)
	_refresh_target_status()
	_refresh_health_bar()


func _furnace_cylinder(parent: Node3D, at: Vector3, top: float, bottom: float, height: float, material: Material) -> MeshInstance3D:
	var mesh := CylinderMesh.new()
	mesh.top_radius = top
	mesh.bottom_radius = bottom
	mesh.height = height
	mesh.radial_segments = 32
	return _furnace_mesh(parent, mesh, at, material)


func _furnace_box(parent: Node3D, at: Vector3, size: Vector3, material: Material) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	return _furnace_mesh(parent, mesh, at, material)


func _furnace_mesh(parent: Node3D, mesh: Mesh, at: Vector3, material: Material) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.position = at
	node.material_override = material
	parent.add_child(node)
	return node


func _make_health_quad(size: Vector2, tint: Color, priority: int) -> MeshInstance3D:
	var quad := QuadMesh.new()
	quad.size = size
	var mat := StandardMaterial3D.new()
	mat.albedo_color = tint
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	mat.render_priority = priority
	mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	return _furnace_mesh(_front, quad, Vector3(0, 5.60, 3.42), mat)


func _refresh_health_bar() -> void:
	if is_instance_valid(_bar):
		_bar.scale.x = clampf(hp / maxf(max_hp, 0.01), 0.0, 1.0)
		_bar.visible = state != State.DEAD and hp > 0.0
	if is_instance_valid(_bar_back):
		_bar_back.visible = state != State.DEAD


func _target_color() -> Color:
	match state:
		State.STAGGER:
			return Color("a8f4ff")
		State.OVERLOAD:
			return Color("ff5d31")
		_:
			return Color("ffc149")


func _refresh_target_status() -> void:
	if not is_instance_valid(_target_label):
		return
	if _core_charge != null and _core_charge.is_valid():
		_core_charge.kill()
	if is_instance_valid(_core):
		var material := _core.material_override as StandardMaterial3D
		material.emission_energy_multiplier = 0.0 if state == State.DEAD else (0.6 if state == State.STAGGER else 2.2)
		if state == State.DEAD:
			material.albedo_color = Color("302822")
	if is_instance_valid(_core_light):
		_core_light.visible = state != State.DEAD
	_target_label.visible = state != State.DEAD
	_target_label.modulate = Color("fff1d1") if state != State.STAGGER else Color("c8f6ff")
	match state:
		State.STAGGER:
			_target_label.text = "千席宴炉 · 主炉\n炉心失稳！攻击伤害 ×2"
		State.OVERLOAD:
			_target_label.text = "千席宴炉 · 主炉\n蓄压中！冰沙弹冻结侧喷口"
		_:
			_target_label.text = "千席宴炉 · 主炉\n攻击发光炉心"
	if is_instance_valid(_lava_face):
		_lava_face.visible = state != State.DEAD
	if is_instance_valid(_target_ring):
		if _hit_tween != null and _hit_tween.is_valid():
			_hit_tween.kill()
		_target_ring.visible = state != State.DEAD
		_target_ring.scale = Vector3.ONE
		_target_ring_mat.albedo_color = _target_color()
		_target_ring_mat.emission = _target_color()
	_refresh_health_bar()

func reset_after_player_death() -> void:
	_clear_pressure_warning()
	if state == State.DEAD:
		return
	hp = max_hp
	state = State.IDLE
	_cycle = 0
	_timer = 4.0
	_valves_used = 0
	_reset_valves()
	_set_valve_window(false)
	_refresh_health_bar()
	if _core != null:
		_core.rotation.z = 0.0
		(_core.material_override as StandardMaterial3D).emission_energy_multiplier = 2.2


func _clear_pressure_warning() -> void:
	if is_instance_valid(_pressure_warning):
		_pressure_warning.queue_free()
	_pressure_warning = null
