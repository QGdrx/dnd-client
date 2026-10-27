extends AudioStreamPlayer


var sword_slashes: Array[AudioStream] = [preload("res://sfx/Player/Sword_Slash_1.mp3"),
 	preload("res://sfx/Player/Sword_Slash_2.mp3")]

var shield_impact: Array[AudioStream] = [preload("res://sfx/Player/Wood_Impact_1.mp3"),
	preload("res://sfx/Player/Wood_Impact_2.mp3")]

var rock_impact: Array[AudioStream] = [preload("res://sfx/StoneGolem/Attack_1.mp3"),
	preload("res://sfx/StoneGolem/Attack_2.mp3")]

var rock_slide: AudioStream = preload("res://sfx/StoneGolem/Death.mp3")

var wolf_bark: Array[AudioStream] = [preload("res://sfx/Wolf/Bark_1.mp3"),
	preload("res://sfx/Wolf/Bark_2.mp3")]

var wolf_howl : AudioStream = preload("res://sfx/Wolf/Howl.mp3")

var wolf_scared : AudioStream = preload("res://sfx/Wolf/Hurt.mp3")

var sword_block : Array[AudioStream] = [preload("res://sfx/CorruptedKnight/Sword_Block_1.mp3"),
	preload("res://sfx/CorruptedKnight/Sword_Block_2.mp3"),
	preload("res://sfx/CorruptedKnight/Sword_Block_3.mp3")]

var secret_music : AudioStream = preload("res://sfx/Door/Back To The Future Twinkle Chime.mp3")
var stone_door_opening : AudioStream = preload("res://sfx/Door/Stone Door Opening.mp3")

func _ready():
	self.volume_db -= 5

func play_sword_slashes() -> void:
	self.stream = sword_slashes[randi_range(0, sword_slashes.size() - 1)]
	self.pitch_scale = randf_range(0.85, 1.15)
	self.play()

func play_shield_impact() -> void:
	self.stream = shield_impact[randi_range(0, shield_impact.size() - 1)]
	self.pitch_scale = randf_range(0.85, 1.15)
	self.play()

func play_rock_attack() -> void:
	self.stream = rock_impact[randi_range(0, rock_impact.size() - 1)]
	self.pitch_scale = randf_range(0.85, 1.15)
	await get_tree().create_timer(0.2).timeout
	self.play()
	
func play_rock_slide() -> void:
	self.stream = rock_slide
	self.pitch_scale = randf_range(0.85, 1.15)
	await get_tree().create_timer(0.2).timeout
	self.play()

func play_wolf_bark() -> void:
	self.stream = wolf_bark[randi_range(0, wolf_bark.size() - 1)]
	self.pitch_scale = randf_range(0.85, 1.15)
	self.play()

func play_wolf_howl() -> void:
	self.stream = wolf_howl
	self.pitch_scale = randf_range(1.05, 1.2)
	self.play()

func play_wolf_scared() -> void:
	self.stream = wolf_scared
	self.pitch_scale = randf_range(0.85, 1.15)
	self.play()

func play_sword_block() -> void:
	self.stream = sword_block[randi_range(0, sword_block.size() - 1)]
	self.pitch_scale = randf_range(0.85, 1.15)
	self.play()

func play_stone_door() -> void:
	self.stream = secret_music
	self.play()
	await self.finished
	self.stream = stone_door_opening
	self.play()
