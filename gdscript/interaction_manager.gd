extends Node
# Gère les interactions du jeu (portes/coffres)
# Chaque tuile porte/coffre a un meta booléen unique ("d1", "c2"...) mis à true
# en plus de "interactable" -> c'est ce meta qui sert d'id

const DOOR_DATA: Dictionary = {
	"d1": {"target_scene": "res://scenes/map_cavern_1.tscn", "prompt_text": "Voulez-vous entrer dans la grotte ?"},
	"d2": {"target_scene": "res://scenes/map_cavern_1.tscn", "prompt_text": "Voulez-vous entrer dans la grotte ?"},
	"d3": {"target_scene": "res://scenes/map_cavern_2.tscn", "prompt_text": "Voulez-vous descendre ?"},
	"d6": {"target_scene": "res://scenes/map_cavern_3.tscn", "prompt_text": "Voulez-vous franchir la porte ?"}
}

@onready var grid_manager: Node2D = $"../GridManager"
var current_dialog: Window = null

func _ready() -> void:
	if grid_manager == null:
		print("Interaction_manager: ERREUR: grid_manager est null, connect impossible")
		return
	grid_manager.interaction_triggered.connect(on_interaction_triggered)

# Appelé par GridManager quand une interaction se déclenche
func on_interaction_triggered(cell: Vector2i) -> void:
	print("=== INTERACTION sur cell: ", cell, " ===")
	var tile_data = grid_manager.get_cell_tile_data(cell)
	if tile_data == null:
		print("tile_data est NULL, on ne peut pas intéragir avec")
		return
	var id : String = find_interaction_id(tile_data)
	if id.is_empty():
		print("Aucun id d'interaction trouvé sur cette tuile. Metas: ", tile_data.get_meta_list())
		return
	print("id trouvé: '", id, "'")
	handle_interaction(id)

# Cherche le paramètre d'intéraction (placé sur Tiled)
func find_interaction_id(tile_data: TileData) -> String:
	for meta_name in tile_data.get_meta_list():
		var name_str := String(meta_name)
		if name_str == "interactable":
			continue
		if tile_data.get_meta(meta_name) == true:
			return name_str
	return ""

func handle_interaction(id: String) -> void:
	match id[0]:
		"d":
			handle_door(id)
		"c":
			handle_chest(id)
		_:
			push_error("Id d'interaction inconnu: %s" % id)

func handle_door(id: String) -> void:
	if not DOOR_DATA.has(id):
		push_error("Aucune donnée de porte pour id '%s'" % id)
		return
	var data: Dictionary = DOOR_DATA[id]
	print("handle_door, target_scene: '", data["target_scene"], "'")
	show_confirmation_dialog(data["prompt_text"], func(): grid_manager.change_map(data["target_scene"]))

func handle_chest(id: String) -> void:
	print("handle_chest, id: ", id)
	match id:
		"c1":
			pass 
			# TODO: donner un item au joueur (faire un item_manager)
		"c2":
			show_message_dialog("Le coffre est vide")
		_:
			push_error("Id de coffre inconnue: %s" % id)

# Gestion des dialogues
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
