extends Node2D

# Corrupted Knight stats
var ID : StringName
@export var max_HP : int = 50
@export var current_HP : int = 35
@export var Bonus_Attack : int = 7
@export var Armor_Class : int = 10

# Map related variables
var current_cell: Vector2i
var is_moving : bool = false
var is_choosing_tile : bool = false
@warning_ignore("unused_signal")
signal moved_finished
var facing_left: bool = false
@export var movement_speed: int = 2
@export var detection_range: int = 4

# References
@onready var anim: AnimatedSprite2D = get_node_or_null("AnimatedSprite2D")
@onready var anim_manager : Node2D = $"../../../../AnimationManager"
@onready var audio_manager : Node = $"../../../../AudioStreamManager"
@onready var save_manager : Node = $"../../../../SaveManager"


const ANIM_DURATIONS: Dictionary = {
	"Attack1": 0.65,
	"Attack2": 0.75,
	"Attack3": 1.15,
	"Death":   3,
	"Defend":    0.5,
	"Dodge":    0.8,
	"Idle":    1.2,
	"Walk":    1.2,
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
	audio_manager.play_sword_slashes()
	pass

func play_defend_sound() -> void:
	audio_manager.play_sword_block()
	pass
