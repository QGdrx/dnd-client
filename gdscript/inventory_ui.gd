extends CanvasLayer

@onready var item_manager: Node = $"../Game/ItemManager"
@onready var grid_container: GridContainer = $Control/CenterContainer/AspectRatioContainer/PanelContainer/MarginContainer/VBoxContainer/GridContainer
@onready var info_label: RichTextLabel = $Control/CenterContainer/AspectRatioContainer/PanelContainer/MarginContainer/VBoxContainer/MarginContainer2/PanelContainer/MarginContainer/RichTextLabel

var slot_panels: Array[Panel] = []
var slot_sprites: Array[Sprite2D] = []
var confirm_squares: Array[Sprite2D] = []
var slot_items: Array[String] = []   # item_id occupant chaque slot, "" si vide
var selected_slot: int = 0



func _ready() -> void:
	info_label.bbcode_enabled = true
	for child in grid_container.get_children():
		if child is Panel:
			var index: int = slot_panels.size()
			slot_panels.append(child)
			slot_sprites.append(child.get_node("Sprite2D"))
			confirm_squares.append(child.get_node("ConfirmSquare"))
			confirm_squares[index].visible = false
			
			child.mouse_filter = Control.MOUSE_FILTER_STOP
			child.mouse_entered.connect(on_slot_mouse_entered.bind(index))
			child.gui_input.connect(on_slot_gui_input.bind(index))
	if item_manager != null:
		item_manager.inventory_changed.connect(refresh)
	refresh()
	update_selection_visual()


func _input(event: InputEvent) -> void:
	if item_manager == null:
		return
	if event.is_action_pressed("Right"):
		move_selection(1)
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("Left"):
		move_selection(-1)
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("Up"):
		move_selection(4)
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("Down"):
		move_selection(4)
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("Confirm"):
		toggle_equip_selected()
		get_viewport().set_input_as_handled()


func on_slot_mouse_entered(index: int) -> void:
	selected_slot = index
	update_selection_visual()


func on_slot_gui_input(event: InputEvent, index: int) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		selected_slot = index
		update_selection_visual()
		toggle_equip_selected()


func move_selection(delta: int) -> void:
	if slot_panels.is_empty():
		return
	# modulo qui fonctionne uniquement pour les nombres positifs donc on ajoute "+ slot_panels.size()"
	selected_slot = (selected_slot + delta + slot_panels.size()) % slot_panels.size()
	update_selection_visual()


func update_selection_visual() -> void:
	for i in slot_panels.size():
		slot_panels[i].modulate = Color(1.8, 1.8, 1.8) if i == selected_slot else Color(1, 1, 1)
	update_info_label()


# Renvoie le slot d'équipement ("weapon"/"armor"/"light") et si l'item y est actuellement équipé
func get_equip_status(item_id: String, data: Dictionary) -> Dictionary:
	var slot: String = data.get("slot", "")
	var is_equipped: bool = slot != "" and item_manager.equipped.get(slot, "") == item_id
	return {"slot": slot, "is_equipped": is_equipped}


func update_info_label() -> void:
	if selected_slot < 0 or selected_slot >= slot_items.size():
		info_label.text = ""
		return
	var item_id: String = slot_items[selected_slot]
	if item_id.is_empty():
		info_label.text = "[i]Emplacement vide[/i]"
		return
	var data: Dictionary = item_manager.get_item_data(item_id)
	var text := "[b]%s[/b]\n%s" % [data.get("name", item_id), data.get("description", "")]
	
	if data.get("type") == "equipment":
		var bonuses: Dictionary = data.get("stat_bonuses", {})
		var effect_lines: Array[String] = []
		for stat_name in bonuses:
			var value: int = bonuses[stat_name]
			var sign_str := "+" if value >= 0 else ""
			effect_lines.append("%s%d %s" % [sign_str, value, stat_name])
		if data.get("slot") == "light":
			effect_lines.append("Éclaire les alentours")
		if not effect_lines.is_empty():
			text += "\n[color=aaaaaa]Équipé : %s[/color]" % ", ".join(effect_lines)
		
		var status := get_equip_status(item_id, data)
		text += "\n[color=88ff88][b]Équipé[/b][/color]" if status["is_equipped"] else "\n[color=cccccc]Non équipé[/color]"
	elif data.get("type") == "key_item":
		text += "\n[color=ffcc66]Objet clé[/color]"
	elif data.get("type") == "consumable":
		text += "\n[color=66ccff]Consommable — Utiliser pour récupérer 15 PV[/color]"
	
	info_label.text = text


func toggle_equip_selected() -> void:
	if selected_slot < 0 or selected_slot >= slot_items.size():
		return
	var item_id: String = slot_items[selected_slot]
	if item_id.is_empty():
		return
	var data: Dictionary = item_manager.get_item_data(item_id)
	if data.get("type") == "consumable":
		item_manager.use_item(item_id)
		return
	if data.get("type") != "equipment":
		return
	var status := get_equip_status(item_id, data)
	if status["is_equipped"]:
		item_manager.unequip_slot(status["slot"])
	else:
		item_manager.equip_item(item_id)
	update_info_label()


func refresh() -> void:
	slot_items.clear()
	var ids = item_manager.inventory.keys()
	for i in slot_sprites.size():
		if i >= ids.size():
			slot_items.append("")
			slot_sprites[i].visible = false
			confirm_squares[i].visible = false
			continue
		
		var item_id: String = ids[i]
		slot_items.append(item_id)
		var data: Dictionary = item_manager.get_item_data(item_id)
		var icon_path = data.get("icon", null)
		
		slot_sprites[i].visible = icon_path != null and icon_path != ""
		if slot_sprites[i].visible:
			slot_sprites[i].texture = load(icon_path)
		confirm_squares[i].visible = get_equip_status(item_id, data)["is_equipped"]
	update_info_label()
