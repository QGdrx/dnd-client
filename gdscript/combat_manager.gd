extends Node

var in_combat := false

@onready var grid_manager : Node2D = $"../GridManager"
@onready var save_manager : Node2D = $"../SaveManager"
@onready var item_manager : Node2D = $"../ItemManager"
@onready var interaction_manager : Node2D = $"../InteractionManager"



func _ready() -> void:
	add_to_group("combat_manager")


func register_map_units() -> void:
	for unit in get_tree().get_nodes_in_group("units"):
		if unit.has_signal("moved_finished") and not unit.moved_finished.is_connected(on_unit_moved):
			unit.moved_finished.connect(on_unit_moved)

func on_unit_moved(unit) -> void:
	if in_combat:
		print("combat_manager : Units are already in combat, you can't move during combat")
		return
	var enemy: Node2D = get_adjacent_enemy(unit)
	if enemy != null:
		await start_combat(unit, enemy)


func get_adjacent_enemy(unit) -> Node2D:
	var target_group := "enemies" if unit.is_in_group("players") else "players"
	for i in get_tree().get_nodes_in_group("units"):
		if i == unit:
			continue
		if not i.is_in_group(target_group):
			continue
		if in_combat_range(unit.current_cell, i.current_cell):
			return i
	return null


func in_combat_range(a: Vector2i, b: Vector2i) -> bool:
	var d : Vector2i = a - b
	return abs(d.x) <= 1 and abs(d.y) <= 1


func start_combat(attacker: Node2D, defender: Node2D) -> void:
	if in_combat:
		print("combat_manager : Can't start combat if already in combat")
		return
	in_combat = true
	NarratorEvents.combat_started.emit(attacker.name, defender.name)
	var combat_scene := preload("res://scenes/testfightscene.tscn").instantiate()
	get_tree().root.add_child(combat_scene)
	await get_tree().process_frame
	combat_scene.create_combat(attacker, defender)
	await combat_scene.combat_finished
	in_combat = false

func add_to_death_list(unit : StringName) -> void :
	save_manager.Death_List.append(unit)


func on_corrupted_knight_death() -> void :
	interaction_manager.show_message_dialog("Vous récupérez l'épée du chevalier !")
	item_manager.add_item("magic_sword")


func on_golem_death() -> void :
	interaction_manager.show_message_dialog("Vous récupérez la clef en diamant sur les restes du Golem !")
	item_manager.add_item("key_diamond")

# Ajouté pour le multijoueur


func m_register_map_units() -> void:
	for unit in get_tree().get_nodes_in_group("units"):
		if unit.has_signal("moved_finished"):
			if unit.moved_finished.is_connected(on_unit_moved):
				unit.moved_finished.disconnect(on_unit_moved)
			if not unit.moved_finished.is_connected(m_on_unit_moved):
				unit.moved_finished.connect(m_on_unit_moved)


func m_on_unit_moved(unit: Node2D) -> void:
	if in_combat or not Net.is_online():
		return
	var enemy: Node2D = get_adjacent_enemy(unit)
	if enemy != null:
		await m_start_combat(unit, enemy)


func m_start_combat(attacker: Node2D, defender: Node2D) -> void:
	if in_combat:
		return
	in_combat = true
	NarratorEvents.combat_started.emit(attacker.name, defender.name)
	var combat_scene := preload("res://scenes/testfightscene.tscn").instantiate()
	get_tree().root.add_child(combat_scene)
	await get_tree().process_frame
	combat_scene.m_create_combat(attacker, defender)
	await combat_scene.combat_finished
	in_combat = false
