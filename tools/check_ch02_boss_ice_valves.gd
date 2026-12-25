extends Node3D

const BOSS = preload("res://scripts/chapter2/ch02_boss.gd")
const VALVE = preload("res://scripts/chapter2/ch02_valve.gd")
const SHOT = preload("res://scenes/projectile.tscn")

var failures := 0

func check(ok: bool, message: String) -> void:
	print("PASS " if ok else "FAIL ", message)
	if not ok:
		failures += 1

func _ready() -> void:
	var boss = BOSS.new()
	add_child(boss)
	boss.position = Vector3(15, 0, 0)
	boss.set_process(false)
	boss.setup_arena(Vector3.ZERO, [])
	check(boss._front.global_basis.z.dot(Vector3.LEFT) > 0.99, "main furnace mouth faces arena")
	check(boss._target_label.visible and boss._target_ring.visible, "main target marker visible")
	check(is_equal_approx(boss._bar.scale.x, 1.0), "full health fill visible")
	boss.take_damage(38.0)
	check(is_equal_approx(boss.hp, 342.0) and is_equal_approx(boss._bar.scale.x, 0.9), "main furnace damage updates fill")
	boss.reset_after_player_death()
	check(is_equal_approx(boss._bar.scale.x, 1.0), "main health refill on retry")
	boss._start_overload()
	check("冰沙弹" in boss._target_label.text, "overload target explains side nozzle counter")
	boss.reset_after_player_death()
	var valves: Array = []
	for i in 2:
		var valve = VALVE.new()
		add_child(valve)
		valve.position = Vector3(i * 4, 0, 0)
		valve.turned.connect(boss.on_valve_turned)
		boss.register_valve(valve)
		valves.append(valve)
	await get_tree().physics_frame
	await get_tree().physics_frame
	var first = valves[0]
	var second = valves[1]
	check(first.can_fire_lava() and second.can_fire_lava(), "both nozzle models are active")
	first.aim_lava_at(Vector3(0, 0, 8))
	second.aim_lava_at(Vector3(4, 0, 8))
	boss._spit_fan()
	var launched := get_tree().get_nodes_in_group("boss_projectiles")
	check(launched.size() == 5, "fan keeps original five projectiles")
	var correct_origins := true
	for projectile in launched:
		var at: Vector3 = projectile.global_position
		correct_origins = correct_origins and (at.distance_to(first.lava_fire_origin()) < 0.01 or at.distance_to(second.lava_fire_origin()) < 0.01)
		projectile.free()
	check(correct_origins, "lava shots originate at modeled nozzles")
	check(first.get("_ice_body").collision_layer == 32 and not first.window_open, "target active outside overload")
	first.interact(null)
	check(not first.closed, "F does not close boss valve")
	var shot = SHOT.instantiate()
	add_child(shot)
	shot.configure(Vector3(0, 1.15, 4), Vector3.FORWARD, 1.0, 0.4)
	await get_tree().create_timer(0.8).timeout
	check(first.closed and first.frozen, "actual ice projectile freezes and closes valve")
	check(not first.can_fire_lava() and second.can_fire_lava(), "frozen nozzle stops firing")
	check(boss._valves_used == 1, "closure counted once")
	first.receive_ice_hit(first.global_position)
	check(boss._valves_used == 1, "duplicate hit ignored")
	boss._start_overload()
	check(boss.state == BOSS.State.STAGGER, "preclosed valve blocks overload")
	check("×2" in boss._target_label.text, "stagger exposes double damage hint")
	second.receive_ice_hit(second.global_position)
	check(second.closed and boss._valves_used == 2, "second closure counted")
	boss._start_overload()
	check(boss.state == BOSS.State.STAGGER and first.closed and second.closed, "both remain closed in later cycle")
	boss.reset_after_player_death()
	check(not first.closed and not second.closed and boss._valves_used == 0, "retry resets both")
	check(first.can_fire_lava() and second.can_fire_lava(), "retry restores nozzles")
	boss._start_overload()
	first.receive_ice_hit(first.global_position)
	check(boss.state == BOSS.State.STAGGER and first.closed, "hit during overload interrupts immediately")
	var ordinary = VALVE.new()
	add_child(ordinary)
	ordinary.interact(null)
	check(ordinary.closed, "ordinary F valve unchanged")
	boss.restore_defeated()
	check(not boss._target_label.visible and not boss._target_ring.visible and not boss._bar.visible and not boss._bar_back.visible, "defeated furnace removes targeting UI")
	get_tree().quit(failures)
