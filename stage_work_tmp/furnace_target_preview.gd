extends SceneTree
const BOSS = preload("res://scripts/chapter2/ch02_boss.gd")
func _initialize() -> void:
	call_deferred("_preview")
func _preview() -> void:
	var scene := Node3D.new()
	root.add_child(scene)
	current_scene = scene
	var world := WorldEnvironment.new()
	world.environment = Environment.new()
	world.environment.background_mode = Environment.BG_COLOR
	world.environment.background_color = Color("282934")
	world.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	world.environment.ambient_light_color = Color("d8b69d")
	world.environment.ambient_light_energy = 0.65
	scene.add_child(world)
	var floor := MeshInstance3D.new()
	var floor_mesh := PlaneMesh.new()
	floor_mesh.size = Vector2(50, 50)
	floor.mesh = floor_mesh
	var floor_mat := StandardMaterial3D.new()
	floor_mat.albedo_color = Color("383039")
	floor.material_override = floor_mat
	scene.add_child(floor)
	var boss = BOSS.new()
	scene.add_child(boss)
	boss.setup_arena(Vector3(-11, 0, 0), [])
	boss.set_process(false)
	var cam := Camera3D.new()
	scene.add_child(cam)
	cam.position = Vector3(-13, 4.2, 5.0)
	cam.look_at(Vector3(0, 3.1, 0))
	cam.current = true
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-50, -65, 0)
	light.light_energy = 1.4
	scene.add_child(light)
	await process_frame
	await process_frame
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	img.save_png("res://stage_work_tmp/furnace_target_preview.png")
	quit()
