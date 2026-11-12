extends Node2D
class_name Player2D

# References
@onready var anim_manager : Node2D = $"../../../../AnimationManager"
@onready var grid_manager : Node2D = $"../../../../GridManager"
@onready var combat_manager : Node2D = $"../../../../CombatManager"
@onready var audio_manager : Node = $"../../../../AudioStreamManager"

# Player stats
@export var max_HP : int = 50
@export var current_HP : int = 50
@export var Bonus_Attack : int = 2
@export var Armor_Class : int = 11
@export var movement_speed : int = 3

# Map related variables
var current_cell: Vector2i
var is_moving : bool = false
var is_choosing_tile : bool = false
@warning_ignore("unused_signal")
signal moved_finished
var facing_left: bool = false

const ANIM_DURATIONS: Dictionary = {
	"Attack1": 0.75,
	"Attack2": 0.45,
	"Attack3": 0.6,
	"Death":   3.5,
	"Defend":  0.7,
	"Hurt":    0.55,
	"Idle":    1.5,
	"Jump":    0.75,
	"Run":     1.6,
	"Walk":    1.6,
}

func get_anim_duration(anim_name: String) -> float:
	return ANIM_DURATIONS.get(anim_name)

func _ready() -> void:
	self.z_index = 0
	add_to_group("units")
	add_to_group("players")


func _input(event: InputEvent) -> void:
	if event.is_action_pressed("Move"):
		if is_choosing_tile == true or combat_manager.in_combat == true or is_moving == true or grid_manager.enemies_moving == true:
			return
		is_choosing_tile = true
		grid_manager.get_reachable_cells(self)

	if event.is_action_pressed("Interact"):
		if grid_manager.enemies_moving:
			return
		print("Interacted")
		grid_manager.try_interact(self)

	if is_choosing_tile == false:
		return
	if event.is_action_pressed("Confirm"):
		grid_manager.confirm_selection(self)
	elif event.is_action_pressed("Up"):
		grid_manager.move_selection(Vector2i.UP)
	elif event.is_action_pressed("Down"):
		grid_manager.move_selection(Vector2i.DOWN)
	elif event.is_action_pressed("Left"):
		grid_manager.move_selection(Vector2i.LEFT)
	elif event.is_action_pressed("Right"):
		grid_manager.move_selection(Vector2i.RIGHT)
	if event is InputEventMouseMotion:
		var mouse_cell = grid_manager.ground_layer.local_to_map(grid_manager.ground_layer.to_local(get_global_mouse_position()))
		if grid_manager.is_cell_selectable(mouse_cell):
			grid_manager.update_selection_highlight(mouse_cell)


func play_attack_sound() -> void:
	audio_manager.play_sword_slashes()
	pass

func play_defend_sound() -> void:
	audio_manager.play_shield_impact()
	pass


# Ajouté pour le multijoueur
var network_peer_id: int = 1
var is_local_player: bool = true
var can_control_turn: bool = true
var network_action_pending: bool = false


func m_set_network_control(enabled: bool, peer_id: int) -> void:
	network_peer_id = peer_id
	can_control_turn = enabled
	set_process_input(not Net.is_online())
