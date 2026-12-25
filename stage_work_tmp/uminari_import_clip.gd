extends SceneTree
func _initialize() -> void:
	var clip := AudioStreamOggVorbis.load_from_file("res://assets/Audio/chapter3_riya_uminari_22s.ogg")
	if clip == null:
		push_error("Could not load OGG")
		quit(1)
		return
	clip.loop = false
	var result := ResourceSaver.save(clip, "res://assets/Audio/chapter3_riya_uminari_22s.res")
	print("TRACK length=",clip.get_length()," loop=",clip.loop," save=",result)
	quit(result)
