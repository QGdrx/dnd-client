extends Sprite2D

# Plus proche de 0.0 = background bouge plus lentement
@export var parallax_factor: float = 0.2
var base_position: Vector2


func _ready() -> void:
	base_position = self.position


func _process(_delta: float) -> void:
	var players := get_tree().get_nodes_in_group("players")
	if players.is_empty():
		return
	var player: Node2D = players[0]
	self.position = base_position + player.global_position * (1.0 - parallax_factor)
