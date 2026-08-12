extends Node2D

# Stone Golem stats
@export var max_HP : int = 40
@export var current_HP : int = 35
@export var Bonus_Attack : int = 50
@export var Armor_Class : int = 12

# References
@onready var anim: AnimatedSprite2D = get_node_or_null("AnimatedSprite2D")
@onready var anim_manager : Node2D = $"../../../../AnimationManager"
@onready var audio_manager : Node = $"../../../../AudioStreamManager"

var current_cell: Vector2i

const ANIM_DURATIONS: Dictionary = {
	"Attack_1": 1.4,
	"Attack_2": 1.4,
	"Death":   3,
	"Defend":    1.4,
	"Hurt":    1.4,
	"Idle": 1.4 
}

func get_anim_duration(anim_name: String) -> float:
	return ANIM_DURATIONS.get(anim_name, 0.45)

func _ready() -> void:
	add_to_group("units")
	add_to_group("enemies")
	if anim:
		anim.set_meta("unit", self)

func play_anim(anim_name: String) -> void:
	anim_manager.play_anim(anim, anim_name)

func await_animation_finished() -> void:
	anim_manager.await_animation_finished(anim)

func play_attack_sound() -> void:
	audio_manager.play_rock_attack()
	pass

func play_defend_sound() -> void:
	audio_manager.play_rock_slide()
	pass
