extends Node

func _ready() -> void:
	if not has_meta("watcher"):
		var watcher := Node.new()
		watcher.set_script(get_script())
		watcher.set_meta("watcher", true)
		get_tree().root.add_child.call_deferred(watcher)
		return
	_run.call_deferred()


func _run() -> void:
	RunState.progress_path = "res://stage_work_tmp/.cg_handoff_test_%s.cfg" % Time.get_ticks_usec()
	Ch02State.reset()
	RunState.second_checkpoint.clear()
	# The first and second chapter use the same completion card.
	var aftermath := load("res://scripts/furnace_aftermath.gd") as Script
	if aftermath == null or not aftermath.can_instantiate():
		get_tree().quit(6)
		return
	var card_text := "第一章 · 雪原边境\n完"
	CinematicFlow.show_chapter_card(card_text, true)
	await get_tree().create_timer(1.75).timeout
	var card := get_tree().current_scene.get_node_or_null("ChapterCompletionCard")
	var labels := card.find_children("*", "Label", true, false) if card != null else []
	var card_ok: bool = labels.size() == 1 and labels[0].text == card_text and labels[0].get_parent().modulate.a > 0.95
	print("CH01_COMPLETION_CARD_PASS=", card_ok)
	if not card_ok:
		get_tree().quit(6)
		return
	await get_tree().create_timer(2.0).timeout
	CinematicFlow.pending_scene = "res://scenes/chapter2/volcano_cave.tscn"
	get_tree().change_scene_to_file("res://scenes/chapter2_film.tscn")
	var level: Node
	var starting_cart := Vector3.ZERO
	var ride_seen := false
	var movie_seen := false
	var deadline := Time.get_ticks_msec() + 55000
	while Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
		var scene := get_tree().current_scene
		if not is_instance_valid(scene) or scene.scene_file_path != "res://scenes/chapter2/volcano_cave.tscn":
			continue
		if not is_instance_valid(level):
			level = scene
			starting_cart = scene.get("minecart").global_position
			print("First scene = CG; riding=", scene.get("riding"))
			if scene.get("riding"):
				get_tree().quit(2)
				return
		if scene != level:
			push_error("Workshop reloaded after CG")
			get_tree().quit(2)
			return
		var movie: Control = scene.get("_meeting_cg")
		if is_instance_valid(movie) and not movie_seen:
			var video: VideoStreamPlayer = movie.get("video")
			if video != null and video.is_playing() and not video.paused:
				movie_seen = true
				var distance: float = scene.get("minecart").global_position.distance_to(starting_cart)
				print("Cart travel=", distance, " CG=", video.stream.resource_path)
				if scene.get("riding") or distance > 0.05 or video.stream.resource_path != "res://assets/cinematics/taotao_meeting_new.ogv":
					get_tree().quit(3)
					return
				if "--skip-cg" in OS.get_cmdline_user_args():
					movie.call("_finish")
		if movie_seen and scene.get("riding") and not is_instance_valid(movie):
			ride_seen = true
		if not movie_seen or not ride_seen or scene.get("riding") or scene.get("_entry_handoff_active"):
			continue
		var hero: Node3D = scene.get("player")
		var tao := scene.get_node_or_null("TaoTao") as Node3D
		var hub: Node = scene.get("workshop_hub")
		var dialogue: Node = hub.get("dialogue")
		var close := hero.global_position.distance_to(tao.global_position) < 4.0
		var distance: float = scene.get("minecart").global_position.distance_to(starting_cart)
		var result: bool = distance > 20.0 and ride_seen and movie_seen and close and not scene.get("riding") and dialogue.call("is_playing") and not CinematicFlow.hold.visible
		print("CG handoff distance=", hero.global_position.distance_to(tao.global_position), " riding=", scene.get("riding"), " dialogue=", dialogue.call("is_playing"), " hold=", CinematicFlow.hold.visible)
		if result:
			dialogue.call("stop")
			result = Ch02State.has("met_taotao") and Ch02State.has("ch02.wrench_taken")
		print("CG_CART_DIALOGUE_PASS=", result)
		for suffix in ["", ".bak", ".tmp"]:
			DirAccess.remove_absolute(ProjectSettings.globalize_path(RunState.progress_path + suffix))
		get_tree().quit(0 if result else 4)
		return
	push_error("Cart/CG handoff timed out")
	get_tree().quit(5)
