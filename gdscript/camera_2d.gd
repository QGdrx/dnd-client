extends Camera2D

@onready var player = get_parent()

func _ready() -> void:
	self.make_current()
	self.reset_smoothing()
	self.global_position = player.global_position

func _process(_delta: float) -> void:
	if player:
		self.global_position = player.global_position
