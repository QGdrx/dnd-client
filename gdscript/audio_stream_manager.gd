extends AudioStreamPlayer


var slash_slashes: Array[AudioStream] = [preload("res://sfx/Sword Slash.mp3"),
 preload("res://sfx/Sword Slash 2.mp3")]

var wood_impact: Array[AudioStream] = [preload("res://sfx/Wood Impact 1.mp3"),
	preload("res://sfx/Wood Impact 2.mp3")]


func _ready():
	self.volume_db -= 30


func play_slash_slashes() -> void:
	self.stream = slash_slashes[randi_range(0, slash_slashes.size() - 1)]
	self.pitch_scale = randf_range(0.85, 1.15)
	self.play()

func play_wood_impact() -> void:
	self.stream = wood_impact[randi_range(0, wood_impact.size() - 1)]
	self.pitch_scale = randf_range(0.85, 1.15)
	self.play()
