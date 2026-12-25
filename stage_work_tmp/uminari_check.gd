extends SceneTree
func _initialize() -> void:
	run.call_deferred()
func run() -> void:
	var track = load("res://assets/Audio/chapter3_riya_uminari_22s.res")
	if not track is AudioStreamOggVorbis or absf(track.get_length() - 22.0) > 0.001 or track.loop:
		push_error("Incorrect audio resource")
		quit(1)
		return
	var script_text := FileAccess.get_file_as_string("res://scripts/final_banquet_hall.gd")
	var scene_text := FileAccess.get_file_as_string("res://scenes/final_banquet_hall.tscn")
	var ok := scene_text.contains("res://assets/Audio/chapter3_riya_uminari_22s.res") and script_text.contains("hall_track.loop = false") and script_text.contains("if not hall_music.playing:\n\t\treturn")
	print("Hall BGM check ",ok," length=",track.get_length()," loop=",track.loop)
	quit(0 if ok else 1)
