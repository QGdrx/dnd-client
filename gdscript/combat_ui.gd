extends CanvasLayer

signal combat_finished

var attacker: Node2D
var defender: Node2D
var attacker_anim: AnimatedSprite2D
var defender_anim: AnimatedSprite2D
var combat_id: String = ""

@onready var attacker_marker: Marker2D = $Control/CenterContainer/AspectRatioContainer/PanelContainer/MarginContainer/VBoxContainer/HBoxContainer/VBoxContainer/Control/Marker2D
@onready var defender_marker: Marker2D = $Control/CenterContainer/AspectRatioContainer/PanelContainer/MarginContainer/VBoxContainer/HBoxContainer/VBoxContainer2/Control/Marker2D
@onready var attacker_hp_text: Label = $Control/CenterContainer/AspectRatioContainer/PanelContainer/MarginContainer/VBoxContainer/HBoxContainer/VBoxContainer/PanelContainer/MarginContainer/GridContainer/Label
@onready var attacker_atk_text: Label = $Control/CenterContainer/AspectRatioContainer/PanelContainer/MarginContainer/VBoxContainer/HBoxContainer/VBoxContainer/PanelContainer/MarginContainer/GridContainer/Label2
@onready var attacker_ac_text: Label = $Control/CenterContainer/AspectRatioContainer/PanelContainer/MarginContainer/VBoxContainer/HBoxContainer/VBoxContainer/PanelContainer/MarginContainer/GridContainer/Label3
@onready var defender_hp_text: Label = $Control/CenterContainer/AspectRatioContainer/PanelContainer/MarginContainer/VBoxContainer/HBoxContainer/VBoxContainer2/PanelContainer/MarginContainer/GridContainer/Label
@onready var defender_atk_text: Label = $Control/CenterContainer/AspectRatioContainer/PanelContainer/MarginContainer/VBoxContainer/HBoxContainer/VBoxContainer2/PanelContainer/MarginContainer/GridContainer/Label2
@onready var defender_ac_text: Label = $Control/CenterContainer/AspectRatioContainer/PanelContainer/MarginContainer/VBoxContainer/HBoxContainer/VBoxContainer2/PanelContainer/MarginContainer/GridContainer/Label3

@onready var log_text: RichTextLabel = $Control/CenterContainer/AspectRatioContainer/PanelContainer/MarginContainer/VBoxContainer/MarginContainer2/PanelContainer/MarginContainer/RichTextLabel
@onready var combat_manager: Node = $"../Game/CombatManager"
@onready var anim_manager: Node2D = $"../Game/AnimationManager"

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
	if Net.is_online():
		while is_instance_valid(self):
			var local_player = MultiplayerManager.m_get_local_player()
			if local_player != null and local_player.can_control_turn:
				break
			await get_tree().process_frame
	waiting_for_input = true
	await continue_pressed


func create_combat(_attacker: Node2D, _defender: Node2D) -> void:
	add_to_group("combat_ui")
	if _attacker.get_parent().get_parent().get_parent().name != "ExteriorMapTest":
		background.texture = cavern_background
	else:
		background.texture = forest_background

	attacker = _attacker
	defender = _defender
	if attacker == null or defender == null:
		push_error("combat_ui : The attacker or defender is null")
		return

	for child in attacker_marker.get_children():
		child.queue_free()
	for child in defender_marker.get_children():
		child.queue_free()

	var map_path = MultiplayerManager.m_current_map_path()
	combat_id = "%s|%s|%s" % [map_path, attacker.name, defender.name]

	attacker_anim = showsprite(attacker, false)
	defender_anim = showsprite(defender, true)
	if attacker_anim:
		attacker_marker.add_child(attacker_anim)
	if defender_anim:
		defender_marker.add_child(defender_anim)

	update_stats()
	log_text.append_text("%s entre en combat contre %s !\n" % [attacker.name, defender.name])
	log_text.scroll_to_line(log_text.get_line_count())
	run_combat()


# Probablement la fonction la plus moche du projet, elle gère tout le système de combat une fois l'UI affichée
# La fonction devrait de base être dans combat_manager.gd et il faudrait plutôt faire un système
# qui appelle des fonctions présentes dans les scripts des unités mais je suis limité en temps
# donc on va rester comme ça vu que le jeu n'est pas très gros
func run_combat() -> void:
	var combatants: Array[Dictionary] = [
		{"unit": attacker, "sprite": attacker_anim},
		{"unit": defender, "sprite": defender_anim}
	]
	var turn := 0
	var action_index := 0

	while is_instance_valid(combatants[0].unit) and is_instance_valid(combatants[1].unit):
		var actor: Dictionary = combatants[turn % 2]
		var target: Dictionary = combatants[(turn + 1) % 2]
		var action: Dictionary = {}

		if Net.mode == Net.Mode.CLIENT:
			while is_instance_valid(self) and MultiplayerManager.active_peer_id == 0:
				await get_tree().process_frame
			if not is_instance_valid(self):
				return

			if MultiplayerManager.active_peer_id == Net.my_id:
				if actor.unit.name == "Player2D":
					await wait_for_player_input()
				if not is_instance_valid(self) or not is_instance_valid(actor.unit) or not is_instance_valid(target.unit):
					return
				action = create_combat_action(actor, target, action_index)
				action["authority_peer_id"] = Net.my_id
				Net.send("combat_action", action)
			else:
				action = await m_wait_for_combat_action_or_turn(action_index)
				if action.has("_local_turn"):
					if not is_instance_valid(actor.unit) or not is_instance_valid(target.unit):
						return
					if actor.unit.name == "Player2D":
						await wait_for_player_input()
					if not is_instance_valid(self) or not is_instance_valid(actor.unit) or not is_instance_valid(target.unit):
						return
					action = create_combat_action(actor, target, action_index)
					action["authority_peer_id"] = Net.my_id
					Net.send("combat_action", action)
		else:
			if actor.unit.name == "Player2D":
				await wait_for_player_input()
			if not is_instance_valid(self) or not is_instance_valid(actor.unit) or not is_instance_valid(target.unit):
				return
			action = create_combat_action(actor, target, action_index)

		if action.is_empty():
			return

		if Net.mode == Net.Mode.CLIENT:
			while is_instance_valid(self) and MultiplayerManager.turn_transition_running:
				await get_tree().process_frame

		if not is_instance_valid(self):
			return

		if String(action.get("actor_name", "")) != actor.unit.name or String(action.get("target_name", "")) != target.unit.name:
			push_error("Action de combat désynchronisée : %s contre %s" % [
				str(action.get("actor_name", "?")),
				str(action.get("target_name", "?"))
			])
			return

		var action_type := String(action.get("action_type", "attack"))

		if action_type == "howl":
			anim_manager.play_anim(actor.sprite, "Howl")
			actor.unit.play_attack_howl()
			await anim_manager.await_animation_finished(actor.sprite)

			if not is_instance_valid(actor.unit):
				return

			actor.unit.Bonus_Attack = int(action.get("actor_bonus_after", actor.unit.Bonus_Attack + int(action.get("howl_bonus", 2))))
			update_stats()
			log_text.append_text("%s hurle et gagne +%d en attaque !\n" % [
				actor.unit.name,
				int(action.get("howl_bonus", 2))
			])
			log_text.scroll_to_line(log_text.get_line_count())
		else:
			var attack_anim := String(action.get("attack_anim", "Attack"))
			anim_manager.play_anim(actor.sprite, attack_anim)
			actor.unit.play_attack_sound()
			await anim_manager.await_animation_finished(actor.sprite)

			if not is_instance_valid(actor.unit) or not is_instance_valid(target.unit):
				return

			var die_roll := int(action.get("d20", 1))
			var attack_total := int(action.get("attack_total", die_roll))
			var hit := bool(action.get("hit", false))
			var damage := int(action.get("damage", 0))

			log_text.append_text("%s lance le d20 : %d (+%d) = %d\n" % [
				actor.unit.name,
				die_roll,
				int(action.get("attack_bonus", 0)),
				attack_total
			])
			log_text.scroll_to_line(log_text.get_line_count())

			if hit:
				target.unit.current_HP = int(action.get("target_hp_after", target.unit.current_HP - damage))
				update_stats()

				if target.unit.current_HP <= 0:
					var dead_unit_name: String = target.unit.name
					log_text.append_text("%s meurt.\n" % dead_unit_name)
					log_text.scroll_to_line(log_text.get_line_count())

					if target.sprite != null and target.sprite.sprite_frames.has_animation("Death"):
						anim_manager.play_anim(target.sprite, "Death")
						await anim_manager.await_animation_finished(target.sprite)

					var dead_camera := find_camera(target.unit)
					var dead_position: Vector2 = target.unit.global_position

					combat_manager.add_to_death_list(dead_unit_name)
					target.unit.queue_free()
					combat_finished.emit()

					if dead_unit_name == "Player2D":
						NarratorEvents.combat_ended.emit(false, actor.unit.name)
						if dead_camera != null:
							show_game_over_screen(dead_camera.global_position, dead_camera.zoom)
						else:
							show_game_over_screen(dead_position, Vector2.ONE)
						return

					NarratorEvents.combat_ended.emit(true, dead_unit_name)

					if dead_unit_name == "CorruptedKnight1":
						combat_manager.on_corrupted_knight_death()
					if dead_unit_name == "StoneGolem1":
						combat_manager.on_golem_death()

					queue_free()
					return

				log_text.append_text("%s subit %d dégâts.\n" % [target.unit.name, damage])
				log_text.scroll_to_line(log_text.get_line_count())

				if target.sprite != null and target.sprite.sprite_frames.has_animation("Hurt"):
					anim_manager.play_anim(target.sprite, "Hurt")
					await anim_manager.await_animation_finished(target.sprite)
				elif target.sprite != null:
					anim_manager.play_anim(target.sprite, "Idle")
					await get_tree().create_timer(0.4).timeout
			else:
				log_text.append_text("%s se défend et ne subit aucun dégât.\n" % target.unit.name)
				log_text.scroll_to_line(log_text.get_line_count())
				target.unit.play_defend_sound()

				if target.sprite != null and target.sprite.sprite_frames.has_animation("Defend"):
					anim_manager.play_anim(target.sprite, "Defend")
					await anim_manager.await_animation_finished(target.sprite)
				elif target.sprite != null:
					anim_manager.play_anim(target.sprite, "Idle")
					await get_tree().create_timer(0.15).timeout

		# Seul le client ayant créé l'action peut demander la fin du tour.
		if actor.unit.name == "Player2D" and Net.mode == Net.Mode.CLIENT:
			if int(action.get("authority_peer_id", -1)) == Net.my_id:
				MultiplayerManager.m_finish_multiplayer_turn_after_attack()

		turn += 1
		action_index += 1


func create_combat_action(actor: Dictionary, target: Dictionary, action_index: int) -> Dictionary:
	var action: Dictionary = {
		"combat_id": combat_id,
		"action_index": action_index,
		"actor_name": actor.unit.name,
		"target_name": target.unit.name,
		"action_type": "attack",
		"attack_anim": "Attack",
		"d20": 0,
		"attack_bonus": int(actor.unit.Bonus_Attack),
		"attack_total": 0,
		"target_ac": int(target.unit.Armor_Class),
		"hit": false,
		"damage": 0,
		"target_hp_after": int(target.unit.current_HP),
		"actor_bonus_after": int(actor.unit.Bonus_Attack),
		"howl_bonus": 0
	}

	var wolf_can_howl = actor.unit.name.begins_with("Wolf") and actor.sprite != null and actor.sprite.sprite_frames.has_animation("Howl")

	if wolf_can_howl and randf() < 0.3:
		action["action_type"] = "howl"
		action["attack_anim"] = "Howl"
		action["howl_bonus"] = 2
		action["actor_bonus_after"] = int(actor.unit.Bonus_Attack) + 2
		return action

	if actor.unit.name.begins_with("Player2D") or actor.unit.name.begins_with("CorruptedKnight"):
		action["attack_anim"] = ["Attack1", "Attack2", "Attack3"].pick_random()
	elif actor.unit.name.begins_with("StoneGolem"):
		action["attack_anim"] = ["Attack1", "Attack2"].pick_random()

	var die_roll := randi_range(1, 20)
	var attack_total := die_roll + int(actor.unit.Bonus_Attack)
	var damage = max(0, attack_total - int(target.unit.Armor_Class))

	action["d20"] = die_roll
	action["attack_bonus"] = int(actor.unit.Bonus_Attack)
	action["attack_total"] = attack_total
	action["hit"] = attack_total > int(target.unit.Armor_Class)
	action["damage"] = damage if bool(action["hit"]) else 0

	if bool(action["hit"]):
		action["target_hp_after"] = int(target.unit.current_HP) - damage

	return action


func wait_for_combat_action(action_index: int) -> Dictionary:
	while is_instance_valid(self):
		var action = MultiplayerManager.m_take_pending_combat_action(combat_id, action_index)
		if not action.is_empty():
			return action
		await get_tree().process_frame
	return {}


func update_stats() -> void:
	attacker_hp_text.text = "HP: %d / %d" % [attacker.current_HP, attacker.max_HP]
	attacker_atk_text.text = "ATK: +%d" % attacker.Bonus_Attack
	attacker_ac_text.text = "AC: %d" % attacker.Armor_Class
	defender_hp_text.text = "HP: %d / %d" % [defender.current_HP, defender.max_HP]
	defender_atk_text.text = "ATK: +%d" % defender.Bonus_Attack
	defender_ac_text.text = "AC: %d" % defender.Armor_Class


func showsprite(unit: Node2D, flip_sprite: bool) -> AnimatedSprite2D:
	var visual: Node2D = unit.get_child(0)
	var src: AnimatedSprite2D = visual.get_node("AnimatedSprite2D")

	if src != null:
		var combat_scale := 4.0
		var rel: Transform2D = visual.transform * src.transform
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


func find_camera(unit: Node) -> Camera2D:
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
	if Net.mode == Net.Mode.CLIENT:
		m_game_over_overlay = overlay
		m_frozen_camera = frozen_camera
		if not Net.message_received.is_connected(m_on_restart_message):
			Net.message_received.connect(m_on_restart_message)
		restart_button.pressed.connect(func():
			if m_restart_received:
				return
			restart_button.disabled = true
			Net.send_to_server("request_restart")
		)
	else:
		restart_button.pressed.connect(func():
			overlay.queue_free()
			frozen_camera.queue_free()
			get_tree().change_scene_to_file("res://scenes/Game.tscn")
			queue_free()
		)
	box.add_child(restart_button)
	var quit_button := Button.new()
	quit_button.text = "Quitter"
	quit_button.pressed.connect(func(): get_tree().quit())
	box.add_child(quit_button)
	get_tree().root.add_child(overlay)


# Ajouté pour le multijoueur
var m_game_over_overlay: CanvasLayer
var m_frozen_camera: Camera2D
var m_restart_received: bool = false

# Ajouté pour le multijoueur
func m_create_combat(_attacker: Node2D, _defender: Node2D) -> void:
	create_combat(_attacker, _defender)


# Ajouté pour le multijoueur
func m_wait_for_combat_action_or_turn(action_index: int) -> Dictionary:
	while is_instance_valid(self):
		var action = MultiplayerManager.m_take_pending_combat_action(combat_id, action_index)
		if not action.is_empty():
			return action
		if MultiplayerManager.active_peer_id == Net.my_id:
			return {"_local_turn": true}
		await get_tree().process_frame
	return {}

# Ajouté pour le multijoueur
func m_on_restart_message(type: String, _data: Dictionary, _sender: int) -> void:
	if type != "restart_game" or m_restart_received:
		return
	m_restart_game()


# Ajouté pour le multijoueur
func m_restart_game() -> void:
	m_restart_received = true
	if Net.message_received.is_connected(m_on_restart_message):
		Net.message_received.disconnect(m_on_restart_message)
	if is_instance_valid(m_game_over_overlay):
		m_game_over_overlay.queue_free()
		m_game_over_overlay = null
	if is_instance_valid(m_frozen_camera):
		m_frozen_camera.queue_free()
		m_frozen_camera = null
	queue_free()
	get_tree().change_scene_to_file("res://scenes/Game.tscn")
