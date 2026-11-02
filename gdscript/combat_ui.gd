extends CanvasLayer

signal combat_finished

var attacker: Node2D
var defender: Node2D
var attacker_anim: AnimatedSprite2D
var defender_anim: AnimatedSprite2D

@onready var attacker_marker: Marker2D = $Control/CenterContainer/AspectRatioContainer/PanelContainer/MarginContainer/VBoxContainer/HBoxContainer/VBoxContainer/Control/Marker2D
@onready var defender_marker: Marker2D = $Control/CenterContainer/AspectRatioContainer/PanelContainer/MarginContainer/VBoxContainer/HBoxContainer/VBoxContainer2/Control/Marker2D
@onready var attacker_hp_text: Label = $Control/CenterContainer/AspectRatioContainer/PanelContainer/MarginContainer/VBoxContainer/HBoxContainer/VBoxContainer/PanelContainer/MarginContainer/GridContainer/Label
@onready var attacker_atk_text: Label = $Control/CenterContainer/AspectRatioContainer/PanelContainer/MarginContainer/VBoxContainer/HBoxContainer/VBoxContainer/PanelContainer/MarginContainer/GridContainer/Label2
@onready var attacker_ac_text: Label = $Control/CenterContainer/AspectRatioContainer/PanelContainer/MarginContainer/VBoxContainer/HBoxContainer/VBoxContainer/PanelContainer/MarginContainer/GridContainer/Label3
@onready var defender_hp_text: Label = $Control/CenterContainer/AspectRatioContainer/PanelContainer/MarginContainer/VBoxContainer/HBoxContainer/VBoxContainer2/PanelContainer/MarginContainer/GridContainer/Label
@onready var defender_atk_text: Label = $Control/CenterContainer/AspectRatioContainer/PanelContainer/MarginContainer/VBoxContainer/HBoxContainer/VBoxContainer2/PanelContainer/MarginContainer/GridContainer/Label2
@onready var defender_ac_text: Label = $Control/CenterContainer/AspectRatioContainer/PanelContainer/MarginContainer/VBoxContainer/HBoxContainer/VBoxContainer2/PanelContainer/MarginContainer/GridContainer/Label3

@onready var log_text: RichTextLabel = $Control/CenterContainer/AspectRatioContainer/PanelContainer/MarginContainer/VBoxContainer/MarginContainer2/PanelContainer/MarginContainer/RichTextLabel

@onready var combat_manager : Node2D = $"../Game/CombatManager"
@onready var anim_manager : Node2D = $"../Game/AnimationManager"

signal continue_pressed
var waiting_for_input: bool = false

@onready var background = $Control/CenterContainer/AspectRatioContainer/PanelContainer/TextureRect
var cavern_background = preload("res://textures/Combat/Cavern.png")
var forest_background = preload("res://textures/Combat/ForestRuins.jpg")

func _input(event: InputEvent) -> void:
	if not waiting_for_input:
		return
	if event.is_action_pressed("Confirm"):
		waiting_for_input = false
		get_viewport().set_input_as_handled()
		emit_signal("continue_pressed")


func wait_for_player_input() -> void:
	waiting_for_input = true
	await continue_pressed



func create_combat(_attacker: Node2D, _defender: Node2D) -> void:
	add_to_group("combat_ui")
	if _attacker.get_parent().get_parent().get_parent().name != "ExteriorMapTest" :
		background.texture = cavern_background
	else :
		background.texture = forest_background
		
	attacker = _attacker
	defender = _defender
	if attacker == null or defender == null:
		push_error("combat_ui : The attacker or defender is null")
		return

	# On supprime au cas ou il y aurait des restes d'anciens sprites
	for child in attacker_marker.get_children():
		child.queue_free()
	for child in defender_marker.get_children():
		child.queue_free()
	
	attacker_anim = showsprite(attacker, false)
	defender_anim = showsprite(defender, true)
	if attacker_anim:
		attacker_marker.add_child(attacker_anim)
	if defender_anim:
		defender_marker.add_child(defender_anim)
		
	update_stats()
	log_text.append_text("%s entre en combat contre %s !" % [attacker.name, defender.name] + "\n")
	log_text.scroll_to_line(log_text.get_line_count())
	run_combat()

# Probablement la fonction la plus moche du projet, elle gère tout le système de combat une fois l'UI affichée
# La fonction devrait de base être dans combat_manager.gd et il faudrait plutôt faire un système
# qui appelle des fonctions présentent dans les scripts des unités mais je suis limité en temps 
# donc on va rester comme ça vu que le jeu n'est pas très gros
func run_combat() -> void:
	var combatants = [{"unit": attacker, "sprite": attacker_anim}, {"unit": defender, "sprite": defender_anim}]
	var turn : int = 0
	
	while is_instance_valid(combatants[0].unit) and is_instance_valid(combatants[1].unit):
		var actor = combatants[turn % 2]
		var target = combatants[(turn + 1) % 2]
		
		if actor.unit.name == "Player2D":
			await wait_for_player_input()
		else :
			await get_tree().create_timer(1).timeout
		
		# Hurlement du loup : aucun dégât, +2 au bonus d'attaque
		if actor.unit.name.begins_with("Wolf") and actor.sprite != null \
				and actor.sprite.sprite_frames.has_animation("Howl") and randf() < 0.3:
			anim_manager.play_anim(actor.sprite, "Howl")
			actor.unit.play_attack_howl()
			await anim_manager.await_animation_finished(actor.sprite)
			actor.unit.Bonus_Attack += 2
			update_stats()
			log_text.append_text("%s hurle et gagne +2 en attaque !" % actor.unit.name + "\n")
			log_text.scroll_to_line(log_text.get_line_count())
			turn += 1
			continue
		
		# Phase d'Attaque
		var attack_anim : String
		if actor.unit.name.begins_with("Player2D") or actor.unit.name.begins_with("CorruptedKnight"):
			attack_anim = ["Attack1", "Attack2", "Attack3"].pick_random()
		elif actor.unit.name.begins_with("StoneGolem"):
			attack_anim = ["Attack1", "Attack2"].pick_random()
		else:
			attack_anim = "Attack"
		
		anim_manager.play_anim(actor.sprite, attack_anim)
		actor.unit.play_attack_sound()
		await anim_manager.await_animation_finished(actor.sprite)
		
		var attack_roll: int = randi_range(1, 20) + actor.unit.Bonus_Attack
		log_text.append_text("%s attaque et obtient %d" % [actor.unit.name, attack_roll] + "\n")
		log_text.scroll_to_line(log_text.get_line_count())
		
		# Phase de Défense
		if attack_roll > target.unit.Armor_Class:
			var damage = attack_roll - target.unit.Armor_Class
			target.unit.current_HP -= damage
			update_stats()
					
			if target.unit.current_HP <= 0:
				log_text.append_text("%s meurt." % target.unit.name + "\n")
				log_text.scroll_to_line(log_text.get_line_count())
				
				if target.sprite != null and target.sprite.sprite_frames.has_animation("Death"):
					anim_manager.play_anim(target.sprite, "Death")
					await anim_manager.await_animation_finished(target.sprite)
					
				combat_manager.add_to_death_list(target.unit.name)
				target.unit.queue_free()
				emit_signal("combat_finished")
				
				if target.unit.name == "Player2D":
					NarratorEvents.combat_ended.emit(false, actor.unit.name)
					var cam := _find_camera(target.unit)
					if cam :
						show_game_over_screen(cam.global_position, cam.zoom)
					else :
						print ("combat_ui : no camera found after player's death")
					return
				NarratorEvents.combat_ended.emit(true, target.unit.name)
				if target.unit.name == "CorruptedKnight1":
					combat_manager.on_corrupted_knight_death()
				if target.unit.name == "StoneGolem1":
					combat_manager.on_golem_death()
				queue_free()
				
			else:
				log_text.append_text("%s subit %d dégâts." % [target.unit.name, damage] + "\n")
				log_text.scroll_to_line(log_text.get_line_count())
				
				if target.sprite != null:
					if target.sprite.sprite_frames.has_animation("Hurt"):
						anim_manager.play_anim(target.sprite, "Hurt")
						await anim_manager.await_animation_finished(target.sprite)
					else:
						anim_manager.play_anim(target.sprite, "Idle")
						await get_tree().create_timer(0.4).timeout
		else:
			log_text.append_text("%s se défend et ne subit aucun dégat." % target.unit.name + "\n")
			log_text.scroll_to_line(log_text.get_line_count())
			target.unit.play_defend_sound()
			
			if target.sprite != null:
				if target.sprite.sprite_frames.has_animation("Defend"):
					anim_manager.play_anim(target.sprite, "Defend")
					await anim_manager.await_animation_finished(target.sprite)
				else:
					anim_manager.play_anim(target.sprite, "Idle")
					await get_tree().create_timer(0.15).timeout
		turn += 1


func update_stats() -> void:
	attacker_hp_text.text = "HP: %d / %d" % [attacker.current_HP, attacker.max_HP]
	attacker_atk_text.text = "ATK: +%d" % attacker.Bonus_Attack
	attacker_ac_text.text = "AC: %d" % attacker.Armor_Class

	defender_hp_text.text = "HP: %d / %d" % [defender.current_HP, defender.max_HP]
	defender_atk_text.text = "ATK: +%d" % defender.Bonus_Attack
	defender_ac_text.text = "AC: %d" % defender.Armor_Class


func showsprite(unit: Node2D, flip_sprite: bool) -> AnimatedSprite2D:
	var visual : Node2D = unit.get_child(0)
	var src : AnimatedSprite2D = visual.get_node("AnimatedSprite2D")
	if src!= null:
		var combat_scale := 4.0
		# Transform du sprite par rapport à la racine de l'unité (VisualNode inclus)
		var rel : Transform2D = visual.transform * src.transform
		var copy := AnimatedSprite2D.new()
		copy.sprite_frames = src.sprite_frames
		copy.animation = src.animation
		copy.frame = src.frame
		copy.flip_h = flip_sprite
		copy.centered = src.centered
		copy.offset = src.offset
		copy.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		copy.set_meta("unit", unit)
		copy.play()
		copy.position = rel.origin * combat_scale
		copy.scale = rel.get_scale() * combat_scale
		return copy
	return null

func _find_camera(unit: Node) -> Camera2D:
	for child in unit.get_children():
		if child is Camera2D:
			return child
	return null

func show_game_over_screen(cam_position: Vector2, cam_zoom: Vector2) -> void:
	var frozen_camera := Camera2D.new()
	frozen_camera.global_position = cam_position
	frozen_camera.zoom = cam_zoom
	get_tree().root.add_child(frozen_camera)
	frozen_camera.make_current()
	
	var overlay := CanvasLayer.new()
	overlay.layer = 100
	var go_background := ColorRect.new()
	go_background.color = Color(0, 0, 0, 0.75)
	go_background.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.add_child(go_background)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.add_child(center)
	var box := VBoxContainer.new()
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	center.add_child(box)
	var title := Label.new()
	title.text = "Game Over"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 32)
	box.add_child(title)
	var restart_button := Button.new()
	restart_button.text = "Recommencer"
	restart_button.pressed.connect(func():
		print("1 - bouton cliqué")
		overlay.queue_free()
		print("2 - overlay libéré")
		frozen_camera.queue_free()
		print("3 - camera libérée")
		get_tree().change_scene_to_file("res://scenes/Game.tscn")
		print("4 - change_scene_to_file appelé")
		queue_free()
		print("5 - self libéré")
	)
	box.add_child(restart_button)
	var quit_button := Button.new()
	quit_button.text = "Quitter"
	quit_button.pressed.connect(func(): get_tree().quit())
	box.add_child(quit_button)
	get_tree().root.add_child(overlay)
