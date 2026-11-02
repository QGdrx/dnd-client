extends Node

signal inventory_changed
signal item_equipped(slot: String, item_id: String)
signal item_unequipped(slot: String)

@onready var grid_manager = $"../GridManager"

const ITEM_DATA: Dictionary = {
	"shield": {
		"name": "Bouclier",
		"description": "Un solide bouclier en fer.",
		"type": "equipment",
		"slot": "armor",
		"stat_bonuses": {"Armor_Class": 8},
		"icon": "res://textures/Inventory/Shield_sprite.png",
	},
	"magic_sword": {
		"name": "Épée magique",
		"description": "Une épée qui vibre d'énergie arcanique.",
		"type": "equipment",
		"slot": "weapon",
		"stat_bonuses": {"Bonus_Attack": 8},
		"icon": "res://textures/Inventory/Sword_sprite.png",
	},
	"torch": {
		"name": "Torche",
		"description": "Éclaire les alentours dans l'obscurité.",
		"type": "equipment",
		"slot": "light",
		"stat_bonuses": {},
		"icon": "res://textures/Inventory/Torch_sprite.png",
	},
	"key_bronze": {"name": "Clé en bronze", "description": "Une clé en bronze.", "type": "key_item", "icon": "res://textures/Inventory/Bronze_key_sprite.png"},
	"key_silver": {"name": "Clé en argent", "description": "Une clé en argent.", "type": "key_item", "icon": "res://textures/Inventory/Silver_key_sprite.png"},
	"key_gold": {"name": "Clé en or", "description": "Une clé en or.", "type": "key_item", "icon": "res://textures/Inventory/Gold_key_sprite.png"},
	"key_diamond": {"name": "Clé en diamant", "description": "Une clé en diamants.", "type": "key_item", "icon": "res://textures/Inventory/Diamond_key_sprite.png"},
	"health_potion": {
	"name": "Potion de vie",
	"description": "Une potion régénérant 15 PV.",
	"type": "consumable",
	"icon": "res://textures/Inventory/Health_potion.png"
	},
	"empty_potion": {
	"name": "Potion vide",
	"description": "Une potion vide.",
	"type": "key_item",
	"icon": "res://textures/Inventory/Health_potion_empty.png"
	},
}

# Réglages de la lumière de torche, ajustables facilement ici
const TORCH_INDOOR := {"energy": 1, "scale": 1.5}
const TORCH_OUTDOOR := {"energy": 0.4, "scale": 0.9}

const FINAL_DOOR_KEYS: Array[String] = ["key_bronze", "key_silver", "key_gold", "key_diamond"]

var inventory: Dictionary = {}          # item_id -> quantité
var equipped: Dictionary = {}           # slot -> item_id
var opened_chests: Array[String] = []   # ids des coffres déjà ouverts

var inventory_open : bool = false
var inventory_scene := preload("res://scenes/inventory.tscn").instantiate()


func _input(event: InputEvent) -> void:
	if event.is_action_pressed("Inventory") and inventory_open == false :
		inventory_open = true
		inventory_scene.item_manager = self
		get_tree().root.add_child(inventory_scene)
		await get_tree().process_frame
	elif event.is_action_pressed("Inventory") or event.is_action_pressed("Return") and inventory_open == true :
		inventory_open = false
		inventory_scene.queue_free()
		inventory_scene = preload("res://scenes/inventory.tscn").instantiate()


func add_item(item_id: String, quantity: int = 1, narrator_comment : bool = true) -> void:
	if not ITEM_DATA.has(item_id):
		push_error("ItemManager.add_item: id d'item inconnue '%s'" % item_id)
		return
	inventory[item_id] = inventory.get(item_id, 0) + quantity
	if narrator_comment :
		NarratorEvents.item_picked_up.emit(false, item_id)
	inventory_changed.emit()

func remove_item(item_id: String, quantity: int = 1) -> void:
	if not has_item(item_id, quantity):
		return
	inventory[item_id] -= quantity
	if inventory[item_id] <= 0:
		inventory.erase(item_id)
	inventory_changed.emit()

func has_item(item_id: String, quantity: int = 1) -> bool:
	return inventory.get(item_id, 0) >= quantity


func check_final_door() -> String:
	var missing_keys: Array[String] = []
	for key_id in FINAL_DOOR_KEYS:
		if not has_item(key_id):
			var item_data: Dictionary = ITEM_DATA.get(key_id, {})
			missing_keys.append(item_data.get("name", key_id))
	if missing_keys.is_empty():
		return ""
	var message := "Il vous manque :\n\n"
	for key_name in missing_keys:
		message += "• " + key_name + "\n"
	return message


func get_item_data(item_id: String) -> Dictionary:
	return ITEM_DATA.get(item_id, {})


func is_chest_opened(chest_id: String) -> bool:
	return chest_id in opened_chests


func mark_chest_opened(chest_id: String) -> void:
	if chest_id not in opened_chests:
		opened_chests.append(chest_id)


func equip_item(item_id: String) -> void:
	if not has_item(item_id):
		return
	var data: Dictionary = ITEM_DATA.get(item_id, {})
	if data.get("type") != "equipment":
		return
	var slot: String = data.get("slot", "")
	if slot.is_empty():
		return
	if equipped.has(slot):
		remove_bonuses(equipped[slot])
	equipped[slot] = item_id
	apply_bonuses(item_id)
	item_equipped.emit(slot, item_id)
	inventory_changed.emit()

func use_item(item_id: String) -> bool:
	if not has_item(item_id):
		return false
	var data: Dictionary = ITEM_DATA.get(item_id, {})
	if data.get("type") != "consumable":
		return false
	var player := get_player()
	if player == null:
		return false
	match item_id:
		"health_potion":
			if player.current_HP >= player.max_HP:
				return false
			player.current_HP = min(player.current_HP + 15, player.max_HP)
			
			var combat_ui = get_tree().get_first_node_in_group("combat_ui")
			if combat_ui != null:
				combat_ui.update_stats()
		_:
			return false
	remove_item(item_id)
	return true

func unequip_slot(slot: String) -> void:
	if not equipped.has(slot):
		return
	remove_bonuses(equipped[slot])
	equipped.erase(slot)
	item_unequipped.emit(slot)
	inventory_changed.emit()


func get_player() -> Node2D:
	var players := get_tree().get_nodes_in_group("players")
	if players.is_empty():
		return null
	return players[0]


func apply_bonuses(item_id: String) -> void:
	var player := get_player()
	if player == null:
		return
	var data: Dictionary = ITEM_DATA.get(item_id, {})
	var bonuses: Dictionary = data.get("stat_bonuses", {})
	for stat_name in bonuses:
		player.set(stat_name, player.get(stat_name) + bonuses[stat_name])
	if data.get("slot") == "light":
		set_torch_active(player, true)
	

func remove_bonuses(item_id: String) -> void:
	var player := get_player()
	if player == null:
		return
	var data: Dictionary = ITEM_DATA.get(item_id, {})
	var bonuses: Dictionary = data.get("stat_bonuses", {})
	for stat_name in bonuses:
		player.set(stat_name, player.get(stat_name) - bonuses[stat_name])
	if data.get("slot") == "light":
		set_torch_active(player, false)


func reapply_equipped_bonuses(new_player: Node2D) -> void:
	for slot in equipped:
		var item_id: String = equipped[slot]
		var data: Dictionary = ITEM_DATA.get(item_id, {})
		var bonuses: Dictionary = data.get("stat_bonuses", {})
		for stat_name in bonuses:
			new_player.set(stat_name, new_player.get(stat_name) + bonuses[stat_name])
		if data.get("slot") == "light":
			set_torch_active(new_player, true)
	if not equipped.has("light"):
		update_background_visibility(false)


func set_torch_active(player: Node2D, active: bool) -> void:
	var visual_node := player.get_child(0)
	var existing_light := visual_node.get_node_or_null("TorchLight")
	if active:
		if existing_light == null:
			var light := PointLight2D.new()
			light.name = "TorchLight"
			light.texture = make_light_texture()
			visual_node.add_child(light)
			existing_light = light
		apply_torch_settings(existing_light)
	else:
		if existing_light != null:
			existing_light.queue_free()
	update_background_visibility(active)


func apply_torch_settings(light: PointLight2D) -> void:
	var is_dark: bool = grid_manager != null and grid_manager.is_current_map_dark()
	var settings: Dictionary = TORCH_INDOOR if is_dark else TORCH_OUTDOOR
	light.energy = settings["energy"]
	light.texture_scale = settings["scale"]


func make_light_texture() -> GradientTexture2D:
	var gradient := Gradient.new()
	gradient.set_color(0, Color(1.0, 0.75, 0.6, 1.0))
	gradient.set_color(1, Color(1, 1, 1, 0))
	var tex := GradientTexture2D.new()
	tex.gradient = gradient
	tex.fill = GradientTexture2D.FILL_RADIAL
	tex.fill_from = Vector2(0.5, 0.5)
	tex.fill_to = Vector2(1.0, 0.5)
	tex.width = 256
	tex.height = 256
	return tex


func update_background_visibility(active: bool) -> void:
	if grid_manager == null:
		return
	var background: CanvasItem = grid_manager.get_background_node()
	if background == null:
		return
	var canvas_mod = grid_manager.get_canvas_modulate()
	if canvas_mod == null or not active:
		background.self_modulate = Color(1, 1, 1, 1)
	else:
		var c = canvas_mod.color
		background.self_modulate = Color(1.0 / max(c.r, 0.05), 1.0 / max(c.g, 0.05), 1.0 / max(c.b, 0.05), 1.0)
