extends SceneTree
## Run after the editor imports assets: --headless --script res://tools/test_caramel_attack.gd --quit-after 600
const SyrupEffect := preload("res://scripts/syrup_effect.gd")
var failures := 0

func _initialize() -> void:
	_run.call_deferred()

func check(ok: bool, label: String) -> void:
	print("CARAMEL ", label, ": ", ok)
	if not ok:
		failures += 1

func _run() -> void:
	var stage := Node3D.new()
	root.add_child(stage)
	current_scene = stage
	var Hero = load("res://scripts/player.gd")
	var Toast = load("res://scripts/enemy.gd")
	var Shot = load("res://scenes/enemy_projectile.tscn")
	var hero = Hero.new()
	stage.add_child(hero)
	hero.set_physics_process(false)
	var toast = Toast.new()
	toast.enemy_type = "toast"
	# The original enemy launcher must explicitly mark its own projectile.
	stage.add_child(toast)
	toast.set_physics_process(false)
	toast._fire_projectile(Vector3.FORWARD, 10.0, Color.ORANGE, 9.5)
	var shot := stage.get_node("EnemyProjectile")
	shot.set_physics_process(false)
	check(shot._caramel and not shot._ember_lava, "toast-only projectile")
	shot._on_body_entered(hero)
	check(hero.health < hero.max_health and is_equal_approx(hero._syrup_left, 3.5), "valid hit damages and slows")
	await process_frame
	check(is_instance_valid(hero._syrup_visual), "independent attachment created")
	var original = hero._syrup_visual
	hero._tick_syrup_effect(2.0)
	hero.invulnerable_time = 0.0
	var refresh = Shot.instantiate()
	stage.add_child(refresh)
	refresh.configure(Vector3.ZERO, Vector3.FORWARD, 10.0, 9.5, Color.ORANGE)
	refresh.enable_caramel()
	refresh._on_body_entered(hero)
	await process_frame
	check(is_equal_approx(hero._syrup_left, SyrupEffect.DURATION) and hero._syrup_visual == original, "refresh without stacking")
	hero._tick_syrup_effect(3.5)
	check(hero._syrup_left == 0.0, "timer expires")
	hero.clear_syrup_effect()
	hero.invulnerable_time = 1.0
	var blocked = Shot.instantiate()
	stage.add_child(blocked)
	blocked.configure(Vector3.ZERO, Vector3.FORWARD, 10.0, 9.5, Color.ORANGE)
	blocked.enable_caramel()
	var before = hero.health
	blocked._on_body_entered(hero)
	check(hero.health == before and hero._syrup_left == 0.0, "invulnerability rejects syrup")
	var normal = Shot.instantiate()
	stage.add_child(normal)
	normal.configure(Vector3.ZERO, Vector3.FORWARD, 10.0, 9.5, Color.ORANGE)
	hero.invulnerable_time = 0.0
	normal._on_body_entered(hero)
	check(hero.health < before and hero._syrup_left == 0.0, "normal projectile unaffected")
	hero.apply_syrup_effect()
	await process_frame
	hero.restore_checkpoint(Vector3.ZERO)
	check(hero._syrup_left == 0.0 and hero._syrup_visual == null, "checkpoint clears syrup")
	hero.apply_syrup_effect()
	await process_frame
	hero.respawn_grace = 0.0
	hero.invulnerable_time = 0.0
	hero.take_damage(10000.0)
	check(hero._syrup_left == 0.0 and hero._syrup_visual == null, "death clears syrup")
	stage.queue_free()
	await process_frame
	quit(1 if failures > 0 else 0)
