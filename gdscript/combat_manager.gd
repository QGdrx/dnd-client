extends Node
var in_combat := false


func _ready() -> void:
	add_to_group("combat_manager")


func register_map_units() -> void:
	for unit in get_tree().get_nodes_in_group("units"):
		if unit.has_signal("moved_finished") and not unit.moved_finished.is_connected(_on_unit_moved):
			unit.moved_finished.connect(_on_unit_moved)

func _on_unit_moved(unit) -> void:
	if in_combat:
		print("Units are already in combat")
		return
	var enemy: Node2D = get_adjacent_enemy(unit)
	if enemy != null:
		await start_combat(unit, enemy)

func get_adjacent_enemy(unit) -> Node2D:
	var target_group := "enemies" if unit.is_in_group("players") else "players"
	for other in get_tree().get_nodes_in_group("units"):
		print(other)
		if other == unit:
			continue
		if not other.is_in_group(target_group):
			continue
		if in_combat_range(unit.current_cell, other.current_cell):
			return other
	return null


func in_combat_range(a: Vector2i, b: Vector2i) -> bool:
	var d := a - b
	return abs(d.x) <= 1 and abs(d.y) <= 1


func start_combat(attacker: Node2D, defender: Node2D) -> void:
	if in_combat:
		return
	in_combat = true
	var combat_scene := preload("res://scenes/testfightscene.tscn").instantiate()
	get_tree().root.add_child(combat_scene)
	await get_tree().process_frame
	combat_scene.create_combat(attacker, defender)
	await combat_scene.combat_finished
	in_combat = false
