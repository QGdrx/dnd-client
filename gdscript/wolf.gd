extends Node2D
# Wolf stats
var ID : StringName
@export var max_HP : int = 25
@export var current_HP : int = 25
@export var Bonus_Attack : int = 0
@export var Armor_Class : int = 6

# References
@onready var anim: AnimatedSprite2D = get_node_or_null("AnimatedSprite2D")
@onready var anim_manager : Node2D = $"../../../../AnimationManager"
@onready var audio_manager : Node = $"../../../../AudioStreamManager"
@onready var save_manager : Node = $"../../../../SaveManager"
@onready var grid_manager: Node2D = $"../../../../GridManager"

# Map related variables
var current_cell: Vector2i
var is_moving : bool = false
var is_choosing_tile : bool = false
@warning_ignore("unused_signal")
signal moved_finished
var facing_left: bool = false
@export var movement_speed: int = 3
@export var detection_range: int = 6

const ANIM_DURATIONS: Dictionary = {
	"Attack": 0.8,
	"Death":   2.5,
	"Howl":    3,
	"Hurt":    0.6,
	"Idle":    1.6,
	"Walk":    1.6,
}

func get_anim_duration(anim_name: String) -> float:
	return ANIM_DURATIONS.get(anim_name, 0.45)

func _ready() -> void:
	ID = self.name
	add_to_group("units")
	add_to_group("enemies")
	if anim:
		anim.set_meta("unit", self)
	if save_manager.is_unit_dead(ID):
		self.queue_free()

func play_anim(anim_name: String) -> void:
	anim_manager.play_anim(anim, anim_name)

func await_animation_finished() -> void:
	anim_manager.await_animation_finished(anim)

func play_attack_sound() -> void:
	audio_manager.play_wolf_bark()

func play_attack_howl() -> void:
	audio_manager.play_wolf_howl()
 
func play_defend_sound() -> void:
	pass

func death() -> void :
	audio_manager.play_wolf_scared()
	save_manager.Death_List.append(ID)
