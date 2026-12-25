extends SceneTree
var failures := 0
func _initialize() -> void:
	run.call_deferred()
func check(ok: bool, detail: String) -> void:
	print("PASS " if ok else "FAIL ", detail)
	if not ok: failures += 1
func run() -> void:
	var film = load("res://scenes/origin_film.tscn").instantiate()
	root.add_child(film)
	current_scene = film
	await process_frame
	check(film.pot_voice.stream != null and absf(film.pot_voice.stream.get_length()-3.1347)<0.01, "Voice clip loaded")
	check(not film.pot_voice_started, "No voice before the line")
	var deadline := Time.get_ticks_msec()+8000
	while film.video.get_stream_position() < 2.6 and Time.get_ticks_msec() < deadline:
		await process_frame
	check(film.pot_voice_started and film.pot_voice.playing, "Voice starts with 2.5s subtitle")
	check(film.subtitle.text == "等、等一下——我的锅！", "Subtitle matches")
	film._toggle_pause()
	await process_frame
	await process_frame
	check(film.pot_voice.stream_paused, "Voice pauses with film")
	film._toggle_pause()
	await process_frame
	await process_frame
	check(not film.pot_voice.stream_paused, "Voice resumes with film")
	film.leaving = true
	await process_frame
	await process_frame
	check(not film.pot_voice.playing, "Voice stops on exit")
	film.queue_free()
	await process_frame
	print("RIFT VOICE failures=",failures)
	quit(failures)
