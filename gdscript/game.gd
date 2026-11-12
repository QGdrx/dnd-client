extends Node2D

@onready var grid_manager: Node2D = $GridManager
@onready var combat_manager: Node = $CombatManager
@onready var map_content: Node2D = $ExteriorMapTest
@onready var item_manager: Node2D = $ItemManager


func _ready() -> void:
	grid_manager.setup_for_map(map_content, false)
	combat_manager.register_map_units()
	item_manager.add_item("torch", 1, false)
	item_manager.add_item("key_bronze", 1, false)
	item_manager.add_item("key_silver", 1, false)
	item_manager.add_item("key_gold", 1, false)
	item_manager.add_item("health_potion", 1, false)
	MultiplayerManager.m_initialize_level()
	if not NarratorEvents.has_narrated_launch:
		NarratorEvents.game_launch.emit()
		NarratorEvents.has_narrated_launch = true


func on_map_changed() -> void:
	MultiplayerManager.m_on_map_changed()
