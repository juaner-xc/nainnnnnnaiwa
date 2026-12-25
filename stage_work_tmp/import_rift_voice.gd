extends SceneTree
func _initialize() -> void:
	var clip := AudioStreamMP3.load_from_file("res://assets/Audio/Voice/Naiwa/rift_my_pot.mp3")
	if clip == null:
		quit(1)
		return
	clip.loop = false
	var result := ResourceSaver.save(clip, "res://assets/Audio/Voice/Naiwa/rift_my_pot.res")
	print("POT VOICE length=",clip.get_length()," save=",result)
	quit(result)
