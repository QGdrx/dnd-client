extends Node2D

# Stone Golem stats
var ID : StringName
@export var max_HP : int = 60
@export var current_HP : int = 60
@export var Bonus_Attack : int = 15
@export var Armor_Class : int = 18

# References
@onready var anim: AnimatedSprite2D = get_node_or_null("AnimatedSprite2D")
@onready var anim_manager : Node2D = $"../../../../AnimationManager"
@onready var audio_manager : Node = $"../../../../AudioStreamManager"
@onready var save_manager : Node = $"../../../../SaveManager"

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
	audio_manager.play_rock_attack()
	pass

func play_defend_sound() -> void:
	audio_manager.play_rock_slide()
	pass
