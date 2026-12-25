extends Node3D

func _ready() -> void:
	var original_flags := Ch02State.flags.duplicate(true)
	for flag in ["ch02.ing_warehouse_bread", "ch02.ing_warehouse_rice", "ch02.ing_warehouse_curry", "ch02.ing_warehouse_cheese", "ch02.cache_warehouse_ration"]:
		Ch02State.flags.erase(flag)
	var w := Ch02TerraceB.new()
	add_child(w)
	w.setup(Vector3.ZERO)
	await get_tree().process_frame
	await get_tree().physics_frame
	var fail := false
	for n in ["FreightDocumentRack", "OldSignatureCabinet", "RationBench", "PantryBench", "StorageRack_-1_0", "StorageRack_-1_1", "StorageRack_1_0", "StorageRack_1_1", "CentralConsole"]:
		var root := w.get_node_or_null(n) as Node3D
		var valid: bool = root != null and is_zero_approx(root.position.y) and root.find_children("*", "CollisionShape3D", true, false).size() > 0
		print("FURNITURE ", n, " grounded/collision=", valid)
		fail = fail or not valid
	for n in ["StoryFreightRack", "StorySignatureFile"]:
		var point := w.get_node_or_null(n) as Node3D
		var valid: bool = point != null and point.is_in_group("interactable") and is_equal_approx(point.position.y, 0.886)
		print("STORY ", n, "=", valid)
		fail = fail or not valid
	var cabinet := w.get_node("WarehouseRationCache")
	for item in cabinet.get("_items"):
		if not is_instance_valid(item):
			continue
		var valid: bool = is_equal_approx(item.global_position.y - 0.13, 0.78) and not item.get_meta("snap_on_reveal")
		print("CACHE BASKET ", item.name, "=", valid)
		fail = fail or not valid
	for n in ["Ingredient_bread", "Ingredient_rice"]:
		var item := w.get_node_or_null(n) as Node3D
		if item != null:
			var valid: bool = is_equal_approx(item.position.y - 0.13, 0.78)
			print("PANTRY BASKET ", n, "=", valid)
			fail = fail or not valid
		else:
			fail = true
	for sample in [Vector3(-6, 0.78, -7.9), Vector3(-3.6, 0.78, -7.9), Vector3(-1.2, 0.78, -7.9), Vector3(1.2, 0.78, -7.9), Vector3(3.7, 0.88, -3.75)]:
		var hit := w.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(sample + Vector3.UP * 0.12, sample - Vector3.UP * 0.12, 1))
		var valid: bool = not hit.is_empty() and absf(hit.position.y - sample.y) < 0.002
		print("SUPPORT ", sample, "=", valid)
		fail = fail or not valid
	Ch02State.flags = original_flags
	get_tree().quit(1 if fail else 0)

