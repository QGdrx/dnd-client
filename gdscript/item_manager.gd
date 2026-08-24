extends Node

signal inventory_changed
signal item_equipped(slot: String, item_id: String)
signal item_unequipped(slot: String)

const ITEM_DATA: Dictionary = {
	"shield": {
		"name": "Bouclier",
		"description": "Un solide bouclier en fer.",
		"type": "equipment",
		"slot": "armor",
		"stat_bonuses": {"Armor_Class": 10},
		"icon": "res://textures/Inventory/Shield_sprite.png",
	},
	"magic_sword": {
		"name": "Épée magique",
		"description": "Une épée qui vibre d'énergie arcanique.",
		"type": "equipment",
		"slot": "weapon",
		"stat_bonuses": {"Bonus_Attack": 13},
		"icon": null,
	},
	"torch": {
		"name": "Torche",
		"description": "Éclaire les alentours dans l'obscurité.",
		"type": "equipment",
		"slot": "light",
		"stat_bonuses": {},
		"icon": null,
	},
	"key_bronze": {"name": "Clé en bronze", "description": "Une clé en bronze.", "type": "key_item", "icon": null},
	"key_silver": {"name": "Clé en argent", "description": "Une clé en argent.", "type": "key_item", "icon": null},
	"key_gold": {"name": "Clé en or", "description": "Une clé en or.", "type": "key_item", "icon": null},
	"key_diamond": {"name": "Clé en diamant", "description": "Une clé en diamants.", "type": "key_item", "icon": null},
}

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
	elif event.is_action_pressed("Inventory") and inventory_open == true :
		inventory_open = false
		inventory_scene.queue_free()
		inventory_scene = preload("res://scenes/inventory.tscn").instantiate()


func add_item(item_id: String, quantity: int = 1) -> void:
	if not ITEM_DATA.has(item_id):
		push_error("ItemManager.add_item: id d'item inconnue '%s'" % item_id)
		return
	inventory[item_id] = inventory.get(item_id, 0) + quantity
	inventory_changed.emit()


func has_item(item_id: String, quantity: int = 1) -> bool:
	return inventory.get(item_id, 0) >= quantity


func has_all_final_keys() -> bool:
	for key_id in FINAL_DOOR_KEYS:
		if not has_item(key_id):
			return false
	return true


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


func remove_bonuses(item_id: String) -> void:
	var player := get_player()
	if player == null:
		return
	var data: Dictionary = ITEM_DATA.get(item_id, {})
	var bonuses: Dictionary = data.get("stat_bonuses", {})
	for stat_name in bonuses:
		player.set(stat_name, player.get(stat_name) - bonuses[stat_name])

func reapply_equipped_bonuses(new_player: Node2D) -> void:
	for slot in equipped:
		var item_id: String = equipped[slot]
		var data: Dictionary = ITEM_DATA.get(item_id, {})
		var bonuses: Dictionary = data.get("stat_bonuses", {})
		for stat_name in bonuses:
			new_player.set(stat_name, new_player.get(stat_name) + bonuses[stat_name])
