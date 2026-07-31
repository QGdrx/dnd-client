extends Node

# Gère les interactions du jeu (portes/coffres)"

# Ajouter d'autres interacyion ci-besoin
const INTERACTION_TYPES: Array[String] = ["door", "chest"]
@onready var grid_manager: Node2D = $"../GridManager"
var current_dialog: Window = null


func _ready() -> void:
	if grid_manager == null:
		print("ERREUR: grid_manager est null, connect impossible")
		return
	grid_manager.interaction_triggered.connect(on_interaction_triggered)


# Appelé par GridManager quand une interaction se déclenche
func on_interaction_triggered(cell: Vector2i) -> void:
	print("on_interaction_triggered reçu pour cell: ", cell)
	var tile_data = grid_manager.get_cell_tile_data(cell)
	print("tile_data: ", tile_data)
	if tile_data == null:
		return
	var interaction_type := find_interaction_type(tile_data)
	print("interaction_type trouve: '", interaction_type, "'")
	if interaction_type.is_empty():
		return
	handle_interaction(cell, interaction_type, tile_data)


# Cherche quel est le type de l'interaction
func find_interaction_type(tile_data: TileData) -> String:
	for interaction_type in INTERACTION_TYPES:
		var has_it = tile_data.has_meta(interaction_type)
		var value = tile_data.get_meta(interaction_type) if has_it else null
		print("  check '", interaction_type, "' -> has_meta: ", has_it, " value: ", value)
		if has_it and value == true:
			return interaction_type
	return ""


func handle_interaction(_cell: Vector2i, interaction_type: String, tile_data: TileData) -> void:
	match interaction_type:
		"door":
			handle_door(tile_data)
		"chest":
			handle_chest(tile_data)


func handle_door(tile_data: TileData) -> void:
	var target_scene: String = tile_data.get_meta("target_scene", "")
	var prompt_text: String = tile_data.get_meta("prompt_text", "")
	print("handle_door, target_scene: '", target_scene, "' prompt_text: '", prompt_text, "'")
	if prompt_text.is_empty():
		prompt_text = "Voulez-vous entrer dans la grotte ?"
	show_confirmation_dialog(prompt_text, func():grid_manager.change_map(target_scene))


func handle_chest(_tile_data: TileData) -> void:
	print("handle_chest")
	show_message_dialog("Vous ouvrez le coffre.")



# Gestion des dialogues d'interaction
func has_active_dialog() -> bool:
	return current_dialog != null


func show_confirmation_dialog(text: String, on_confirmed: Callable) -> void:
	if has_active_dialog():
		return
	var dialog := ConfirmationDialog.new()
	dialog.dialog_text = text
	add_child(dialog)
	current_dialog = dialog
	
	dialog.confirmed.connect(on_confirmed)
	dialog.confirmed.connect(close_dialog)
	dialog.canceled.connect(close_dialog)
	dialog.close_requested.connect(close_dialog)
	dialog.popup_centered()


func show_message_dialog(text: String) -> void:
	if has_active_dialog():
		return

	var dialog := AcceptDialog.new()
	dialog.dialog_text = text
	add_child(dialog)
	current_dialog = dialog

	dialog.confirmed.connect(close_dialog)
	dialog.close_requested.connect(close_dialog)
	dialog.popup_centered()


func close_dialog() -> void:
	if current_dialog != null:
		current_dialog.queue_free()
		current_dialog = null
