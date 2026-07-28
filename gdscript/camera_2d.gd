extends Camera2D

@onready var player : Node2D = $"../Units/Players/Player2D"


func _ready() -> void:
	self.make_current()
	self.reset_smoothing()
	self.global_position = player.global_position

func _process(_delta: float) -> void:
	if player:
		self.global_position = player.global_position
