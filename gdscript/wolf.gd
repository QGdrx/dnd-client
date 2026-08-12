extends Node2D
# Wolf stats
@export var max_HP : int = 20
@export var current_HP : int = 20
@export var Bonus_Attack : int = 2
@export var Armor_Class : int = 10

# References
@onready var anim: AnimatedSprite2D = get_node_or_null("AnimatedSprite2D")
@onready var anim_manager : Node2D = $"../../../../AnimationManager"
@onready var audio_manager : Node = $"../../../../AudioStreamManager"

var current_cell: Vector2i

const ANIM_DURATIONS: Dictionary = {
	"Attack": 0.5,
	"Death":   2,
	"Howl":    1.1,
	"Hurt":    0.4,
	"Idle":    1.2,
	"Walk":    1.2,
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
	audio_manager.play_wolf_bark()
 
func play_defend_sound() -> void:
	audio_manager.play_wolf_scared()
