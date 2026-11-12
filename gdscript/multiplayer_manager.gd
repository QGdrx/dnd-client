extends Node

var active_peer_id: int = 0
var turn_number: int = 0
var last_enemy_turn_number: int = 0
var turn_transition_running: bool = false
var remote_move_tween: Tween
var pending_combat_actions: Dictionary = {}
var turn_label: Label

func _ready() -> void:
	if not Net.message_received.is_connected(m_on_network_message):
		Net.message_received.connect(m_on_network_message)
	if not Net.connected_to_server.is_connected(m_on_network_connected):
		Net.connected_to_server.connect(m_on_network_connected)
	if not Net.disconnected_from_server.is_connected(m_on_network_disconnected):
		Net.disconnected_from_server.connect(m_on_network_disconnected)
	if not Net.message_received.is_connected(m_on_map_network_message):
		Net.message_received.connect(m_on_map_network_message)
	if not NarratorEvents.map_entered.is_connected(m_on_local_map_entered):
		NarratorEvents.map_entered.connect(m_on_local_map_entered)


func _input(event: InputEvent) -> void:
	m_handle_input(event)


func m_get_current_scene() -> Node:
	var scene := get_tree().current_scene
	if scene != null and scene.find_child("GridManager", true, false) != null:
		return scene
	var root := get_tree().root
	if root != null:
		var game := root.find_child("Game", true, false)
		if game != null:
			return game
	return scene


func m_get_grid_manager() -> Node:
	var scene := m_get_current_scene()
	if scene == null:
		return null
	return scene.find_child("GridManager", true, false)


func m_get_combat_manager() -> Node:
	var scene := m_get_current_scene()
	if scene == null:
		return null
	return scene.find_child("CombatManager", true, false)


func m_get_local_player() -> Player2D:
	var grid_manager := m_get_grid_manager()
	if grid_manager != null and grid_manager.get("players") != null:
		for player in grid_manager.players.get_children():
			if player.name == "Player2D":
				return player as Player2D
	var scene := m_get_current_scene()
	if scene != null:
		var player := scene.find_child("Player2D", true, false)
		if player is Player2D:
			return player as Player2D
	return null


func m_current_map_path() -> String:
	var grid_manager := m_get_grid_manager()
	if grid_manager == null or grid_manager.get("map_node") == null:
		return ""
	if grid_manager.map_node == null:
		return ""
	return grid_manager.map_node.scene_file_path


func m_handle_input(event: InputEvent) -> void:
	if Net.mode != Net.Mode.CLIENT:
		return
	var player := m_get_local_player()
	var grid_manager := m_get_grid_manager()
	var combat_manager := m_get_combat_manager()
	if player == null or grid_manager == null or combat_manager == null:
		return
	if not player.can_control_turn or player.network_action_pending:
		return
	if combat_manager.in_combat or grid_manager.enemies_moving or player.is_moving:
		return
	if event.is_action_pressed("Move"):
		if not player.is_choosing_tile:
			player.is_choosing_tile = true
			grid_manager.get_reachable_cells(player)
	elif event.is_action_pressed("Interact"):
		grid_manager.try_interact(player)
	elif player.is_choosing_tile and event.is_action_pressed("Confirm"):
		if grid_manager.is_cell_selectable(grid_manager.selected_cell):
			grid_manager.m_move_to_cell(player, grid_manager.selected_cell)
	elif player.is_choosing_tile and event.is_action_pressed("Up"):
		grid_manager.move_selection(Vector2i.UP)
	elif player.is_choosing_tile and event.is_action_pressed("Down"):
		grid_manager.move_selection(Vector2i.DOWN)
	elif player.is_choosing_tile and event.is_action_pressed("Left"):
		grid_manager.move_selection(Vector2i.LEFT)
	elif player.is_choosing_tile and event.is_action_pressed("Right"):
		grid_manager.move_selection(Vector2i.RIGHT)
	if event is InputEventMouseMotion and player.is_choosing_tile:
		var mouse_cell = grid_manager.ground_layer.local_to_map(grid_manager.ground_layer.to_local(grid_manager.get_global_mouse_position()))
		if grid_manager.is_cell_selectable(mouse_cell):
			grid_manager.update_selection_highlight(mouse_cell)


func m_set_local_camera(player: Node2D, enabled: bool) -> void:
	var camera := player.get_node_or_null("Camera2D") as Camera2D
	if camera != null:
		camera.enabled = enabled
		if enabled:
			camera.make_current()


func m_create_turn_label() -> void:
	var existing_layer := get_node_or_null("TurnHUD")
	if existing_layer != null:
		turn_label = existing_layer.get_node_or_null("TurnLabel") as Label
		if turn_label != null:
			m_update_turn_label()
			return
		var new_label := Label.new()
		new_label.name = "TurnLabel"
		existing_layer.add_child(new_label)
		turn_label = new_label
		turn_label.position = Vector2(16, 12)
		turn_label.add_theme_color_override("font_color", Color.WHITE)
		turn_label.add_theme_color_override("font_shadow_color", Color.BLACK)
		turn_label.add_theme_constant_override("shadow_offset_x", 2)
		turn_label.add_theme_constant_override("shadow_offset_y", 2)
		m_update_turn_label()
		return
	var layer := CanvasLayer.new()
	layer.name = "TurnHUD"
	add_child(layer)
	turn_label = Label.new()
	turn_label.name = "TurnLabel"
	turn_label.position = Vector2(16, 12)
	turn_label.add_theme_color_override("font_color", Color.WHITE)
	turn_label.add_theme_color_override("font_shadow_color", Color.BLACK)
	turn_label.add_theme_constant_override("shadow_offset_x", 2)
	turn_label.add_theme_constant_override("shadow_offset_y", 2)
	layer.add_child(turn_label)
	m_update_turn_label()


func m_local_player_state() -> Dictionary:
	var player := m_get_local_player()
	if player == null:
		return {}
	return {
		"map_path": m_current_map_path(),
		"cell_x": player.current_cell.x,
		"cell_y": player.current_cell.y,
		"facing_left": player.facing_left
	}


func m_on_network_connected() -> void:
	m_initialize_level()
	m_update_turn_label()
	NarratorEvents.m_setup_multiplayer_client()
	NarratorTTS.m_setup_multiplayer_client()


func m_announce_local_player() -> void:
	if Net.mode != Net.Mode.CLIENT:
		return
	Net.send_to_server("request_player_list")
	Net.send_to_server("request_turn_state")


func m_finish_multiplayer_turn_after_move() -> void:
	if Net.mode != Net.Mode.CLIENT:
		return
	var player := m_get_local_player()
	var grid_manager := m_get_grid_manager()
	var combat_manager := m_get_combat_manager()
	if player == null or grid_manager == null or combat_manager == null:
		return
	if not player.can_control_turn or player.is_moving:
		return
	if combat_manager.in_combat or grid_manager.enemies_moving:
		return
	player.can_control_turn = false
	player.is_choosing_tile = false
	grid_manager.clear_highlights()
	Net.send_to_server("request_end_turn")
	m_update_turn_label()


func m_finish_multiplayer_turn_after_attack() -> void:
	if Net.mode != Net.Mode.CLIENT:
		return
	var player := m_get_local_player()
	var combat_manager := m_get_combat_manager()
	if player == null or combat_manager == null:
		return
	if not player.can_control_turn or not combat_manager.in_combat:
		return
	player.can_control_turn = false
	active_peer_id = 0
	Net.send_to_server("request_attack_finished")
	m_update_turn_label()


func m_on_network_disconnected() -> void:
	active_peer_id = 0
	turn_transition_running = false
	m_initialize_level()
	m_update_turn_label()


func m_on_network_message(type: String, data: Dictionary, sender: int) -> void:
	var grid_manager := m_get_grid_manager()
	match type:
		"player_list":
			var shared_state: Dictionary = data.get("shared_state", {})
			if shared_state.is_empty():
				var entries: Array = data.get("players", [])
				for entry_variant in entries:
					if entry_variant is Dictionary:
						var entry: Dictionary = entry_variant
						var state: Dictionary = entry.get("state", {})
						if not state.is_empty():
							shared_state = state
							break
			if not shared_state.is_empty():
				m_apply_shared_player_state(shared_state, false)
			else:
				Net.send("player_state", m_local_player_state())
		"player_state":
			if sender != Net.my_id:
				m_apply_shared_player_state(data, false)
		"player_move_path", "unit_move_path":
			if grid_manager != null:
				grid_manager.m_animate_shared_player_path(data)
		"enemy_turn_finished":
			m_finish_enemy_turn(data)
		"player_step":
			if sender != Net.my_id:
				m_apply_shared_player_state(data, true)
		"player_move_finished":
			if sender != Net.my_id:
				m_finish_remote_player_move(data)
		"combat_action":
			var combat_id := String(data.get("combat_id", ""))
			var action_index := int(data.get("action_index", -1))
			if not combat_id.is_empty() and action_index >= 0:
				pending_combat_actions["%s:%d" % [combat_id, action_index]] = data.duplicate(true)
		"turn_started":
			m_handle_turn_started(data)
		"turn_rejected":
			active_peer_id = int(data.get("active_peer_id", 0))
			var player := m_get_local_player()
			if player != null:
				player.can_control_turn = active_peer_id == Net.my_id
			m_update_turn_label()
		"inventory_action_apply", "inventory_action_rejected", "inventory_state_request":
			m_handle_inventory_network_message(type, data, sender)


func m_apply_shared_player_state(data: Dictionary, animate: bool) -> void:
	var map_path := String(data.get("map_path", ""))
	if not map_path.is_empty() and map_path != m_current_map_path():
		return
	var player := m_get_local_player()
	var grid_manager := m_get_grid_manager()
	if player == null or grid_manager == null or grid_manager.ground_layer == null:
		return
	var target_cell := Vector2i(int(data.get("cell_x", player.current_cell.x)), int(data.get("cell_y", player.current_cell.y)))
	player.facing_left = bool(data.get("facing_left", player.facing_left))
	var target_position: Vector2 = grid_manager.ground_layer.to_global(grid_manager.ground_layer.map_to_local(target_cell))
	var sprite := player.get_child(0).get_node("AnimatedSprite2D") as AnimatedSprite2D
	grid_manager.anim_manager.apply_facing(sprite, player.facing_left)
	if animate and player.current_cell != target_cell:
		player.is_moving = true
		if sprite.animation != "Walk":
			grid_manager.anim_manager.play_anim(sprite, "Walk")
		if remote_move_tween != null and remote_move_tween.is_running():
			remote_move_tween.kill()
		remote_move_tween = create_tween()
		remote_move_tween.tween_property(player, "global_position", target_position, 0.30)
		player.current_cell = target_cell
	else:
		if remote_move_tween != null and remote_move_tween.is_running():
			remote_move_tween.kill()
		player.global_position = target_position
		player.current_cell = target_cell
	if grid_manager.interaction_manager != null:
		grid_manager.interaction_manager.refresh_prompt(player)


func m_finish_remote_player_move(data: Dictionary) -> void:
	var map_path := String(data.get("map_path", ""))
	if not map_path.is_empty() and map_path != m_current_map_path():
		return
	var player := m_get_local_player()
	var grid_manager := m_get_grid_manager()
	if player == null or grid_manager == null or grid_manager.ground_layer == null:
		return
	if remote_move_tween != null and remote_move_tween.is_running():
		remote_move_tween.kill()
	var target_cell := Vector2i(int(data.get("cell_x", player.current_cell.x)), int(data.get("cell_y", player.current_cell.y)))
	player.facing_left = bool(data.get("facing_left", player.facing_left))
	player.global_position = grid_manager.ground_layer.to_global(grid_manager.ground_layer.map_to_local(target_cell))
	player.current_cell = target_cell
	player.is_moving = false
	var sprite := player.get_child(0).get_node("AnimatedSprite2D") as AnimatedSprite2D
	grid_manager.anim_manager.apply_facing(sprite, player.facing_left)
	grid_manager.anim_manager.play_anim(sprite, "Idle")
	player.emit_signal("moved_finished", player)
	if grid_manager.interaction_manager != null:
		grid_manager.interaction_manager.refresh_prompt(player)


func m_take_pending_combat_action(combat_id: String, action_index: int) -> Dictionary:
	var key := "%s:%d" % [combat_id, action_index]
	if not pending_combat_actions.has(key):
		return {}
	var action: Dictionary = pending_combat_actions[key]
	pending_combat_actions.erase(key)
	return action


func m_handle_turn_started(data: Dictionary) -> void:
	var received_turn_number := int(data.get("turn_number", turn_number))
	active_peer_id = int(data.get("active_peer_id", 0))
	turn_number = max(turn_number, received_turn_number)
	var player := m_get_local_player()
	if player != null:
		player.can_control_turn = false
	m_update_turn_label()
	var should_run_enemy_turn := bool(data.get("run_enemy_turn", false))
	var grid_manager := m_get_grid_manager()
	if should_run_enemy_turn and received_turn_number > last_enemy_turn_number and not turn_transition_running and grid_manager != null:
		last_enemy_turn_number = received_turn_number
		turn_transition_running = true
		grid_manager.enemies_moving = true
		while player != null and player.is_moving:
			await get_tree().process_frame
		if Net.mode == Net.Mode.CLIENT:
			if active_peer_id == Net.my_id:
				await grid_manager.m_enemy_turn()
				Net.send("enemy_turn_finished", {"turn_number": received_turn_number})
			while turn_transition_running:
				await get_tree().process_frame
		else:
			await grid_manager.enemy_turn()
			grid_manager.enemies_moving = false
			turn_transition_running = false
	player = m_get_local_player()
	if player != null:
		player.can_control_turn = active_peer_id == Net.my_id and not turn_transition_running
	m_update_turn_label()


func m_finish_enemy_turn(data: Dictionary) -> void:
	if int(data.get("turn_number", -1)) != turn_number:
		return
	while true:
		var enemy_is_moving := false
		for enemy in get_tree().get_nodes_in_group("enemies"):
			if enemy.is_moving:
				enemy_is_moving = true
				break
		if not enemy_is_moving:
			break
		await get_tree().process_frame
	var grid_manager := m_get_grid_manager()
	if grid_manager != null:
		grid_manager.enemies_moving = false
	turn_transition_running = false
	var player := m_get_local_player()
	if player != null:
		player.can_control_turn = active_peer_id == Net.my_id
	m_update_turn_label()


func m_initialize_level() -> void:
	var player := m_get_local_player()
	var grid_manager := m_get_grid_manager()
	var combat_manager := m_get_combat_manager()
	if player == null or grid_manager == null or combat_manager == null:
		return
	if Net.is_online():
		player.set_process_input(false)
		player.network_peer_id = Net.my_id
		player.can_control_turn = false
		player.is_local_player = true
		if combat_manager.has_method("m_register_map_units"):
			combat_manager.m_register_map_units()
	else:
		player.set_process_input(true)
		player.can_control_turn = true
		if combat_manager.has_method("register_map_units"):
			combat_manager.register_map_units()
	m_set_local_camera(player, true)
	if turn_label == null or not is_instance_valid(turn_label):
		m_create_turn_label()
	else:
		m_update_turn_label()
	if Net.mode == Net.Mode.CLIENT:
		m_announce_local_player()
		var state := m_local_player_state()
		if not state.is_empty():
			Net.send("player_state", state)


func m_on_map_changed() -> void:
	m_initialize_level()


func m_update_turn_label() -> void:
	if turn_label == null:
		return
	if not Net.is_online():
		turn_label.text = "Mode solo"
	elif active_peer_id == 0:
		turn_label.text = "Connecté — récupération du tour..."
	elif active_peer_id == Net.my_id:
		turn_label.text = "À ton tour"
	else:
		turn_label.text = "Tour du joueur %d" % active_peer_id


# Ajouté pour le multijoueur
var m_applying_remote_map_change: bool = false


# Ajouté pour le multijoueur
func m_on_local_map_entered(has_torch: bool, map_path: String) -> void:
	# Les changements de carte initiés par InteractionManager transmettent déjà
	# la destination et le sens exact du déplacement au serveur.
	# Ne pas envoyer ici une seconde demande avec placeplayeratmarker=true :
	# cela écrasait le sens réel du déplacement.
	pass


# Ajouté pour le multijoueur
func m_on_map_network_message(type: String, data: Dictionary, sender: int) -> void:
	if type != "map_change":
		return
	var map_path := String(data.get("map_path", ""))
	if map_path.is_empty() or map_path == m_current_map_path():
		return
	var grid_manager := m_get_grid_manager()
	if grid_manager == null or not grid_manager.has_method("m_apply_remote_map_change"):
		return
	m_applying_remote_map_change = true
	grid_manager.m_apply_remote_map_change(map_path, bool(data.get("placeplayeratmarker", false)))
	m_applying_remote_map_change = false
	m_on_map_changed()

# Ajouté pour le multijoueur
func m_handle_inventory_network_message(type: String, data: Dictionary, sender: int) -> void:
	if type == "inventory_action_apply":
		var item_manager := m_get_item_manager()
		if item_manager == null:
			return
		item_manager.m_apply_network_inventory_action(data)
	elif type == "inventory_action_rejected":
		var player := m_get_local_player()
		if player != null:
			player.can_control_turn = false
		var item_manager := m_get_item_manager()
		if item_manager != null:
			item_manager.m_close_inventory_if_needed()
	elif type == "inventory_state_request":
		var item_manager := m_get_item_manager()
		if item_manager != null:
			item_manager.m_send_inventory_state()


# Ajouté pour le multijoueur
func m_get_item_manager() -> Node:
	var scene := m_get_current_scene()
	if scene == null:
		return null
	return scene.find_child("ItemManager", true, false)


# Ajouté pour le multijoueur
func m_can_use_inventory() -> bool:
	if not Net.is_online():
		return true
	var player := m_get_local_player()
	if player == null:
		return false
	return player.can_control_turn and not player.network_action_pending
