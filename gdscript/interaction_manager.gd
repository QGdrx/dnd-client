extends Node
# Gère les interactions du jeu (portes/coffres)
# Chaque tuile porte/coffre a un meta booléen unique ("d1", "c2"...) mis à true en plus de "interactable"
# C'est ce booléen qui sert d'id

const DOOR_DATA: Dictionary = {
	"d1": {"target_scene": "res://scenes/map_cavern_1.tscn", "prompt_text": "Voulez-vous entrer dans la grotte ?"},
	"d2": {"target_scene": "res://scenes/map_cavern_1.tscn", "prompt_text": "Voulez-vous entrer dans la grotte ?"},
	"d3": {"target_scene": "res://scenes/map_cavern_2.tscn", "prompt_text": "Voulez-vous descendre ?"},
	"d6": {"target_scene": "res://scenes/map_cavern_3.tscn", "prompt_text": "Voulez-vous franchir la porte ?"}
}

const CHEST_DATA: Dictionary = {
	"c1": {"item_id": "shield", "message": "Vous trouvez un Bouclier !"},
	"c2": {"item_id": "", "message": "Le coffre est vide !"},
}

const BACK_DATA: Dictionary = {
	"b1": {"target_scene": "res://scenes/gamewomanagers.tscn", "prompt_text": "Voulez-vous retourner à la surface ?"},
	"b2": {"target_scene": "res://scenes/map_cavern_1.tscn", "prompt_text": "Voulez-vous prendre l'échelle ?"},
	"b3": {"target_scene": "res://scenes/map_cavern_2.tscn", "prompt_text": "Voulez-vous revenir sur vos pas ?"}
}

@onready var grid_manager: Node2D = $"../GridManager"
@onready var item_manager: Node = $"../ItemManager"
@onready var audio_manager: Node = $"../AudioStreamManager"

var current_dialog: Window = null
var prompt_label: Label
var hint_duration: float = 10.0
const CAVERN_1_SCENE := "res://scenes/map_cavern_1.tscn"
var inventory_hint_shown := false
var hint_canvas: CanvasLayer


func _ready() -> void:
	if grid_manager == null:
		print("Interaction_manager: ERREUR: grid_manager est null, connect impossible")
		return
	grid_manager.interaction_triggered.connect(on_interaction_triggered)
	create_prompt_label()
	set_process_input(false)


func create_prompt_label() -> void:
	var canvas := CanvasLayer.new()
	canvas.layer = 50
	add_child(canvas)

	prompt_label = Label.new()
	prompt_label.text = "Press [I] or [Right Click] to interact"
	prompt_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	prompt_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	prompt_label.set_anchors_preset(Control.PRESET_HCENTER_WIDE)
	prompt_label.offset_top += 40
	prompt_label.mouse_filter = Control.MOUSE_FILTER_IGNORE

	prompt_label.add_theme_font_size_override("font_size", 32)
	prompt_label.add_theme_color_override("font_color", Color.WHITE)
	prompt_label.add_theme_color_override("font_outline_color", Color.BLACK)
	prompt_label.add_theme_constant_override("outline_size", 8)

	prompt_label.visible = false
	canvas.add_child(prompt_label)


func refresh_prompt(unit: Node2D) -> void:
	if prompt_label == null:
		return
	if has_active_dialog() or unit.is_moving:
		prompt_label.visible = false
		return
	var target_cell = grid_manager.get_adjacent_interactable_cell(unit)
	prompt_label.visible = target_cell != null


# Appelé par GridManager quand une interaction se déclenche
func on_interaction_triggered(cell: Vector2i) -> void:
	print("=== INTERACTION sur cell: ", cell, " ===")
	var tile_data = grid_manager.get_cell_tile_data(cell)
	if tile_data == null:
		print("tile_data est NULL, on ne peut pas intéragir avec")
		return
	var id: String = find_interaction_id(tile_data)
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
		"b":
			handle_back(id)
		"e":
			handle_end()
		_:
			push_error("Id d'interaction inconnu: %s" % id)


func handle_door(id: String) -> void:
	if not DOOR_DATA.has(id):
		push_error("Aucune donnée de porte pour id '%s'" % id)
		return
	var data: Dictionary = DOOR_DATA[id]
	print("handle_door, target_scene: '", data["target_scene"], "'")
	show_confirmation_dialog(data["prompt_text"], func(): travel_to(data["target_scene"], false))


func handle_chest(id: String) -> void:
	if not CHEST_DATA.has(id):
		push_error("Id de coffre inconnue: %s" % id)
		return
	if item_manager.is_chest_opened(id):
		show_message_dialog("Le coffre est vide.")
		return
	var data: Dictionary = CHEST_DATA[id]
	item_manager.mark_chest_opened(id)
	var item_id: String = data.get("item_id", "")
	if item_id.is_empty():
		NarratorEvents.empty_chest_opened.emit()
		show_message_dialog(data["message"])
		return
	item_manager.add_item(item_id)
	show_message_dialog(data["message"])


func handle_back(id: String) -> void:
	if not BACK_DATA.has(id):
		push_error("Aucune donnée de back pour id '%s'" % id)
		return
	var data: Dictionary = BACK_DATA[id]
	print("handle_back, target_scene: '", data["target_scene"], "'")
	show_confirmation_dialog(data["prompt_text"], func(): travel_to(data["target_scene"], true))


func handle_end() -> void:
	var missing_keys_message = item_manager.check_final_door()
	if missing_keys_message.is_empty():
		print("Le joueur a toutes les clefs")
		audio_manager.play_stone_door()
	else:
		show_message_dialog(missing_keys_message)


# Gestion des dialogues
func has_active_dialog() -> bool:
	return current_dialog != null


func show_confirmation_dialog(text: String, on_confirmed: Callable) -> void:
	if has_active_dialog():
		return
	if prompt_label != null:
		prompt_label.visible = false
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
	if prompt_label != null:
		prompt_label.visible = false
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
	var players := get_tree().get_nodes_in_group("players")
	if not players.is_empty():
		refresh_prompt(players[0])


func show_inventory_hint() -> void:
	inventory_hint_shown = true

	hint_canvas = CanvasLayer.new()
	hint_canvas.layer = 50
	add_child(hint_canvas)

	var label := Label.new()
	label.text = "Press [Tab] or [MB1] to open Inventory"
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.set_anchors_preset(Control.PRESET_HCENTER_WIDE)
	label.offset_top += 100
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_size_override("font_size", 32)
	label.add_theme_color_override("font_color", Color.WHITE)
	label.add_theme_color_override("font_outline_color", Color.BLACK)
	label.add_theme_constant_override("outline_size", 8)
	hint_canvas.add_child(label)
	get_tree().create_timer(hint_duration).timeout.connect(close_inventory_hint)
	print ("TEST INPUT")
	set_process_input(true)


func close_inventory_hint() -> void:
	if hint_canvas != null:
		hint_canvas.queue_free()
		hint_canvas = null
	set_process_input(false)


func _input(event: InputEvent) -> void:
	if hint_canvas != null and event.is_action_pressed("Inventory"):
		close_inventory_hint()


func travel_to(target_scene: String, is_back: bool) -> void:
	if Net.mode == Net.Mode.CLIENT:
		Net.send_to_server("request_map_change", {
			"map_path": target_scene,
			"placeplayeratmarker": is_back
		})
	grid_manager.change_map(target_scene, is_back)
	if target_scene == CAVERN_1_SCENE and not inventory_hint_shown:
		show_inventory_hint()


# Ajouté pour le multijoueur
@onready var m_network_signals_connected: bool = m_connect_network_signals()


# Ajouté pour le multijoueur
func m_connect_network_signals() -> bool:
	call_deferred("m_redirect_interaction_signal")
	if not Net.message_received.is_connected(m_on_network_message):
		Net.message_received.connect(m_on_network_message)
	return true


# Ajouté pour le multijoueur
func m_redirect_interaction_signal() -> void:
	if grid_manager == null:
		return
	if grid_manager.interaction_triggered.is_connected(on_interaction_triggered):
		grid_manager.interaction_triggered.disconnect(on_interaction_triggered)
	if not grid_manager.interaction_triggered.is_connected(m_on_interaction_triggered):
		grid_manager.interaction_triggered.connect(m_on_interaction_triggered)


# Ajouté pour le multijoueur
func m_on_interaction_triggered(cell: Vector2i) -> void:
	print("=== INTERACTION MULTIJOUEUR sur cell: ", cell, " ===")
	var tile_data = grid_manager.get_cell_tile_data(cell)
	if tile_data == null:
		print("tile_data est NULL, interaction impossible")
		return
	var id := find_interaction_id(tile_data)
	if id.is_empty():
		print("Aucun id d'interaction trouvé sur cette tuile.")
		return
	m_handle_interaction(id)


# Ajouté pour le multijoueur
func m_handle_interaction(id: String) -> void:
	if id.is_empty():
		return
	match id[0]:
		"d":
			m_handle_door(id)
		"c":
			m_handle_chest(id)
		"b":
			m_handle_back(id)
		"e":
			handle_end()
		_:
			push_error("Id d'interaction inconnu: %s" % id)


# Ajouté pour le multijoueur
func m_handle_door(id: String) -> void:
	if not DOOR_DATA.has(id):
		push_error("Aucune donnée de porte pour id '%s'" % id)
		return
	var data: Dictionary = DOOR_DATA[id]
	show_confirmation_dialog(
		String(data["prompt_text"]),
		func(): m_travel_to(String(data["target_scene"]), false)
	)


# Ajouté pour le multijoueur
func m_handle_back(id: String) -> void:
	if not BACK_DATA.has(id):
		push_error("Aucune donnée de back pour id '%s'" % id)
		return
	var data: Dictionary = BACK_DATA[id]
	show_confirmation_dialog(
		String(data["prompt_text"]),
		func(): m_travel_to(String(data["target_scene"]), true)
	)


# Ajouté pour le multijoueur
func m_handle_chest(id: String) -> void:
	if not CHEST_DATA.has(id):
		push_error("Id de coffre inconnue: %s" % id)
		return

	if item_manager.is_chest_opened(id):
		show_message_dialog("Le coffre est vide.")
		return

	var data: Dictionary = CHEST_DATA[id]
	var item_id := String(data.get("item_id", ""))
	var message := String(data.get("message", "Le coffre est vide."))

	if Net.mode == Net.Mode.CLIENT:
		item_manager.m_request_inventory_action(
			"open_chest",
			"",
			"",
			{
				"chest_id": id,
				"item_id": item_id,
				"message": message
			}
		)
		return

	item_manager.mark_chest_opened(id)

	if item_id.is_empty():
		NarratorEvents.empty_chest_opened.emit()
		show_message_dialog(message)
		return

	item_manager.add_item(item_id)
	show_message_dialog(message)


# Ajouté pour le multijoueur
func m_travel_to(target_scene: String, is_back: bool) -> void:
	if Net.mode == Net.Mode.CLIENT:
		Net.send_to_server("request_map_change", {
			"map_path": target_scene,
			"placeplayeratmarker": is_back
		})
		return

	grid_manager.change_map(target_scene, is_back)

	if target_scene == CAVERN_1_SCENE and not inventory_hint_shown:
		show_inventory_hint()


# Ajouté pour le multijoueur
func m_on_network_message(type: String, data: Dictionary, sender: int) -> void:
	match type:
		"map_change":
			if Net.mode != Net.Mode.CLIENT:
				return

			var target_scene := String(data.get("map_path", ""))
			var is_back := bool(data.get("placeplayeratmarker", false))

			if target_scene.is_empty():
				return

			if grid_manager != null:
				grid_manager.change_map(target_scene, is_back)

			if target_scene == CAVERN_1_SCENE and not inventory_hint_shown:
				show_inventory_hint()

		"inventory_action_apply":
			if String(data.get("action", "")) != "open_chest":
				return

			var sender_peer_id := int(data.get("sender_peer_id", -1))
			var extra_data: Dictionary = data.get("extra_data", {})
			var chest_id := String(extra_data.get("chest_id", ""))
			var item_id := String(extra_data.get("item_id", ""))
			var message := String(extra_data.get("message", "Le coffre est vide."))

			if chest_id.is_empty():
				return

			if sender_peer_id == Net.my_id:
				if not item_id.is_empty():
					item_manager.add_item(item_id)
					item_manager.m_send_inventory_state()
				else:
					NarratorEvents.empty_chest_opened.emit()

				show_message_dialog(message)
