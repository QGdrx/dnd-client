extends Node2D

@onready var grid_manager: Node = $GridManager
@onready var combat_manager : Node = $CombatManager
@onready var map_content: Node2D = $ExteriorMapTest

func _ready() -> void:
	grid_manager.setup_for_map(map_content, false)
	combat_manager.register_map_units()
