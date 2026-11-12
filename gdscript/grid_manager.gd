extends Node2D

# References
var map_node: Node2D
var collisions: Node2D
var highlight_layer: TileMapLayer
var ground_layer: TileMapLayer
var players: Node2D
var npcs: Node2D

@onready var anim_manager: Node2D = $"../AnimationManager"
@onready var combat_manager: Node = $"../CombatManager"
@onready var interaction_manager: Node = $"../InteractionManager"
@onready var item_manager: Node = $"../ItemManager"

# Other variables
const tile_size := Vector2i(32, 32)
var tile_layers: Array[TileMapLayer] = []
var highlighted_cells: Array[Vector2i] = []
var reachable_cells: Array[Vector2i] = []
var selected_cell: Vector2i = Vector2i.ZERO
var obstacle_cells: Array[Vector2i] = []

signal interaction_triggered(cell: Vector2i)
var interactable_cells: Array[Vector2i] = []

var enemies_moving: bool = false


# Fonction qui permet de charger correctement tous les détails de la map pour le bon fonctionnement du jeu
# S'occupe de bien connecter les signaux, de placer les unités aux bons endroits et de récolter toutes les données de la map
func setup_for_map(map_content: Node2D, placeplayeratmarker: bool) -> void:
	if map_content == null:
		push_error("grid_manager.setup_for_map : map_content est null")
		return

	map_node = map_content
	collisions = map_content.get_node("Collisions")
	highlight_layer = map_content.get_node("highlight_layer")
	ground_layer = map_content.get_node("Ground")
	var units = map_content.get_node("Units")
	print(units)
	players = units.get_node("Players")
	npcs = units.get_node("NPCs")
	print(players)
	print(npcs)
	var marker = map_content.get_node_or_null("Marker2D")

	tile_layers.clear()
	for child in map_node.get_children():
		if child is TileMapLayer:
			tile_layers.append(child)
	if tile_layers.is_empty():
		push_error("grid_manager : There is no tiles in the map")
		return

	var all_units: Array[Node2D] = []
	all_units.append_array(players.get_children())
	all_units.append_array(npcs.get_children())

	for unit in all_units:
		for layer in tile_layers:
			var cell_position = ground_layer.local_to_map(ground_layer.to_local(unit.global_position))
			if layer.get_cell_source_id(cell_position) != -1:
				var data := layer.get_cell_tile_data(cell_position)
				var has_collision := false
				if data != null and layer.tile_set != null and layer.tile_set.get_physics_layers_count() > 0:
					has_collision = data.get_collision_polygons_count(0) > 0
				if data != null and not has_collision:
					unit.global_position = ground_layer.to_global(ground_layer.map_to_local(cell_position))
					unit.current_cell = cell_position
		anim_manager.play_anim(unit.get_child(0).get_node("AnimatedSprite2D") as AnimatedSprite2D, "Idle")
		if unit.name == "Player2D" and interaction_manager != null:
			if unit.has_signal("moved_finished") and not unit.moved_finished.is_connected(interaction_manager.refresh_prompt):
				unit.moved_finished.connect(interaction_manager.refresh_prompt)
			interaction_manager.refresh_prompt(unit)

	# Cas où l'on charge une map déjà visitée, il faut donc apparaître à un autre endroit
	if placeplayeratmarker and marker != null:
		for p in players.get_children():
			for l in tile_layers:
				var cell_position = ground_layer.local_to_map(ground_layer.to_local(marker.global_position))
				if l.get_cell_source_id(cell_position) != -1:
					var data := l.get_cell_tile_data(cell_position)
					var has_collision := false
					if data != null and l.tile_set != null and l.tile_set.get_physics_layers_count() > 0:
						has_collision = data.get_collision_polygons_count(0) > 0
					if data != null and not has_collision:
						p.global_position = ground_layer.to_global(ground_layer.map_to_local(cell_position))
						p.current_cell = cell_position

	obstacle_cells.clear()
	for body in collisions.get_children():
		if body is StaticBody2D:
			var cell_position = ground_layer.local_to_map(ground_layer.to_local(body.position))
			if cell_position not in obstacle_cells:
				obstacle_cells.append(cell_position)

	interactable_cells.clear()
	for layer in tile_layers:
		for cell in layer.get_used_cells():
			var data := layer.get_cell_tile_data(cell)
			if data != null:
				var metas = data.get_meta_list()
				if metas.size() > 0:
					print("Layer: ", layer.name, " cell: ", cell, " metas: ", metas)
				if data.has_meta("interactable") and data.get_meta("interactable") == true:
					if cell not in interactable_cells:
						interactable_cells.append(cell)
	print("interactable_cells: ", interactable_cells)


# change_map(): Détruit entièrement la carte actuelle, instancie la nouvelle scene à la même place dans l'arbre
# puis rebranche GridManager dessus via setup_for_map et charge tous les items du joueur ainsi que ses stats
func change_map(new_map_scene_path: String, placeplayeratmarker: bool) -> void:
	var new_map_scene: PackedScene = load(new_map_scene_path)
	if new_map_scene == null:
		push_error("grid_manager.change_map : can't charge new map %s" % new_map_scene_path)
		return

	var saved_hp: int = -1
	if players != null:
		for player in players.get_children():
			if player.name == "Player2D":
				saved_hp = player.current_HP

	NarratorEvents.map_entered.emit(item_manager.has_item("torch"), String(new_map_scene_path))

	var map_container := map_node.get_parent()
	map_node.queue_free()
	var new_map_content := new_map_scene.instantiate()
	map_container.add_child(new_map_content)
	setup_for_map(new_map_content, placeplayeratmarker)

	if saved_hp >= 0:
		for player in players.get_children():
			if player.name == "Player2D":
				player.current_HP = saved_hp

	if item_manager != null:
		for player in players.get_children():
			if player.name == "Player2D":
				item_manager.reapply_equipped_bonuses(player)

	combat_manager.register_map_units()
	if Net.is_online():
		MultiplayerManager.m_on_map_changed()


# Utilisé par InteractionManager pour lire les propriétés personnalisées Tiled
func get_cell_tile_data(cell: Vector2i) -> TileData:
	for layer in tile_layers:
		if layer == highlight_layer:
			continue
		if layer.get_cell_source_id(cell) != -1:
			var data := layer.get_cell_tile_data(cell)
			if data != null and data.has_meta("interactable"):
				print("get_cell_tile_data: trouvé sur layer ", layer.name)
				return data

	# fallback si aucune tuile de la case n'a le paramètre "interactable"
	for layer in tile_layers:
		if layer == highlight_layer:
			continue
		if layer.get_cell_source_id(cell) != -1:
			var data := layer.get_cell_tile_data(cell)
			if data != null:
				return data
	return null


func is_cell_interactable(cell: Vector2i) -> bool:
	return cell in interactable_cells


func get_adjacent_interactable_cell(unit: Node2D) -> Variant:
	print("current_cell du joueur: ", unit.current_cell)
	for dir in [Vector2i.UP, Vector2i.DOWN, Vector2i.RIGHT, Vector2i.LEFT]:
		var neighbor: Vector2i = unit.current_cell + dir
		if is_cell_interactable(neighbor):
			print(neighbor)
			return neighbor
	return null


# Appelé quand le joueur appuie sur la touche d'interaction
func try_interact(unit: Node2D) -> bool:
	if unit.is_moving:
		return false
	var target_cell = get_adjacent_interactable_cell(unit)
	if target_cell == null:
		return false
	interaction_triggered.emit(target_cell)
	return true


func can_move_to(cell: Vector2i) -> bool:
	if cell in obstacle_cells:
		return false

	var has_tile: bool = false
	for layer in tile_layers:
		if layer != highlight_layer:
			if layer.get_cell_source_id(cell) != -1:
				has_tile = true
				var data := layer.get_cell_tile_data(cell)
				if data != null and layer.tile_set != null and layer.tile_set.get_physics_layers_count() > 0:
					if data.get_collision_polygons_count(0) > 0:
						return false
	return has_tile


# Donne toutes les cases atteignables depuis une case
# Fonction appelée par le joueur lorsqu'il veut se déplacer (appuie sur Move)
func get_reachable_cells(unit: Node2D) -> Array[Vector2i]:
	reachable_cells.clear()

	var visited_cells: Array[Vector2i] = [unit.current_cell]
	var next_cells_to_check: Array[Vector2i] = [unit.current_cell]

	for i in range(unit.movement_speed):
		var new_cells_to_check: Array[Vector2i] = []
		for cell in next_cells_to_check:
			for dir in [Vector2i.UP, Vector2i.DOWN, Vector2i.RIGHT, Vector2i.LEFT]:
				var cell_analyzed: Vector2i = cell + dir
				if cell_analyzed not in visited_cells:
					visited_cells.append(cell_analyzed)
					if can_move_to(cell_analyzed):
						reachable_cells.append(cell_analyzed)
						new_cells_to_check.append(cell_analyzed)
		next_cells_to_check = new_cells_to_check

	refresh_highlights()
	if reachable_cells.size() > 0:
		update_selection_highlight(reachable_cells[0])
	return reachable_cells


func is_cell_occupied(cell: Vector2i) -> bool:
	for unit in get_tree().get_nodes_in_group("units"):
		if unit != self and unit.current_cell == cell:
			return true
	return false


func is_cell_selectable(cell: Vector2i) -> bool:
	return cell in reachable_cells and not is_cell_occupied(cell)


func is_cell_on_map(cell: Vector2i) -> bool:
	for layer in tile_layers:
		if layer.get_cell_source_id(cell) != -1:
			return true
	return false


func get_the_path(start_cell: Vector2i, end_cell: Vector2i) -> Array[Vector2i]:
	var visited_cells: Array[Vector2i] = [start_cell]
	var parent_cells: Array[Vector2i] = [start_cell]
	var queue: Array[Vector2i] = [start_cell]
	var found_end := false
	var i := 0

	while i < queue.size() and not found_end:
		var cell := queue[i]
		i += 1
		if cell == end_cell:
			found_end = true
		else:
			for dir in [Vector2i.UP, Vector2i.DOWN, Vector2i.RIGHT, Vector2i.LEFT]:
				var next_cell = cell + dir
				var already_visited := false
				for visited_cell in visited_cells:
					if visited_cell == next_cell:
						already_visited = true
				if not already_visited:
					if can_move_to(next_cell):
						visited_cells.append(next_cell)
						parent_cells.append(cell)
						queue.append(next_cell)

	if not found_end:
		return []

	var path: Array[Vector2i] = []
	var current := end_cell
	while current != start_cell:
		path.append(current)
		var parent_found := false
		var index := 0
		while index < visited_cells.size() and not parent_found:
			if visited_cells[index] == current:
				current = parent_cells[index]
				parent_found = true
			index += 1
		if not parent_found:
			return []

	path.reverse()
	return path


# Gestion des highlights lors du déplacement du joueur
func refresh_highlights() -> void:
	clear_highlights()
	for cell in reachable_cells:
		highlight_layer.set_cell(cell, 0, Vector2i(0, 0), 0)
		highlighted_cells.append(cell)
	for cell in reachable_cells:
		if is_cell_occupied(cell):
			highlight_layer.set_cell(cell, 2, Vector2i(0, 0), 0)
			highlighted_cells.append(cell)
	if is_cell_selectable(selected_cell):
		highlight_layer.set_cell(selected_cell, 1, Vector2i(0, 0), 0)
		highlighted_cells.append(selected_cell)


func clear_highlights() -> void:
	for cell in highlighted_cells:
		highlight_layer.erase_cell(cell)
	highlighted_cells.clear()


func update_selection_highlight(cell: Vector2i) -> void:
	selected_cell = cell
	refresh_highlights()


func confirm_selection(unit: Node2D) -> void:
	if not is_cell_selectable(selected_cell):
		return
	move_to_cell(unit, selected_cell)


func move_to_cell(unit: Node2D, cell: Vector2i) -> void:
	if not is_cell_selectable(cell):
		return
	var path = get_the_path(unit.current_cell, cell)
	print(path)
	if path.is_empty():
		return

	unit.is_moving = true
	unit.is_choosing_tile = false
	if unit.is_in_group("players") and interaction_manager != null:
		interaction_manager.refresh_prompt(unit)
	clear_highlights()

	anim_manager.play_anim(unit.get_child(0).get_node("AnimatedSprite2D") as AnimatedSprite2D, "Walk")
	for step_cell in path:
		if step_cell.x > unit.current_cell.x:
			unit.facing_left = false
		elif step_cell.x < unit.current_cell.x:
			unit.facing_left = true
		anim_manager.apply_facing(unit.get_child(0).get_node("AnimatedSprite2D") as AnimatedSprite2D, unit.facing_left)

		var tween = create_tween()
		tween.tween_property(unit, "global_position", ground_layer.to_global(ground_layer.map_to_local(step_cell)), 0.34)
		await tween.finished
		unit.current_cell = step_cell
		print(unit.current_cell)

	unit.is_moving = false
	unit.emit_signal("moved_finished", unit)
	anim_manager.play_anim(unit.get_child(0).get_node("AnimatedSprite2D") as AnimatedSprite2D, "Idle")
	if unit.is_in_group("players"):
		await enemy_turn()


func move_selection(dir: Vector2i) -> void:
	var target := selected_cell + dir
	while is_cell_on_map(target) and not is_cell_selectable(target):
		target += dir
	if is_cell_selectable(target):
		update_selection_highlight(target)


func is_current_map_dark() -> bool:
	if map_node == null:
		return false
	return map_node.has_node("CanvasModulate")


func get_background_node() -> Node:
	if map_node == null:
		return null
	return map_node.get_node_or_null("Background")


func get_canvas_modulate() -> CanvasModulate:
	if map_node == null:
		return null
	return map_node.get_node_or_null("CanvasModulate")


## Fonctions pour les ennemis
func select_enemy_target(enemy: Node2D, player: Node2D) -> void:
	reachable_cells = get_reachable_cells(enemy)
	if reachable_cells.is_empty():
		return
	var best_cell: Vector2i
	var best_distance := INF
	for cell in reachable_cells:
		var distance = abs(cell.x - player.current_cell.x) + abs(cell.y - player.current_cell.y)
		if not is_cell_occupied(cell) and distance < best_distance:
			best_distance = distance
			best_cell = cell
	selected_cell = best_cell
	confirm_selection(enemy)
	selected_cell = Vector2i.ZERO
	reachable_cells.clear()
	clear_highlights()


func enemy_turn() -> void:
	enemies_moving = true
	for enemy in get_tree().get_nodes_in_group("enemies"):
		if combat_manager.in_combat:
			break
		await move_towards_player(enemy)
	enemies_moving = false


func move_towards_player(unit: Node2D) -> void:
	var ps := get_tree().get_nodes_in_group("players")
	if ps.is_empty():
		return
	var p: Node2D = ps[0]
	var distance = abs(unit.current_cell.x - p.current_cell.x) + abs(unit.current_cell.y - p.current_cell.y)
	if distance > unit.detection_range:
		return
	select_enemy_target(unit, p)
	if unit.is_moving:
		await unit.moved_finished


# Ajouté pour le multijoueur
func m_move_to_cell(unit: Node2D, cell: Vector2i) -> void:
	if not is_cell_selectable(cell) or unit.is_moving:
		return
	var path: Array = get_the_path(unit.current_cell, cell)
	if path.is_empty():
		return
	if Net.mode == Net.Mode.CLIENT:
		if not unit.is_in_group("players") or not unit.get("is_local_player") or not unit.get("can_control_turn"):
			return
		unit.network_action_pending = true
		unit.is_choosing_tile = false
		var serialized_path: Array[Dictionary] = []
		for path_cell in path:
			serialized_path.append({"x": path_cell.x, "y": path_cell.y})
		Net.send("player_move_path", {"map_path": map_node.scene_file_path, "unit_name": unit.name, "start_x": unit.current_cell.x, "start_y": unit.current_cell.y, "path": serialized_path})
		return
	if Net.mode == Net.Mode.SOLO:
		move_to_cell(unit, cell)


func m_enemy_turn() -> void:
	enemies_moving = true
	for enemy in get_tree().get_nodes_in_group("enemies"):
		if combat_manager.in_combat:
			break
		await m_move_enemy_towards_player(enemy)
	enemies_moving = false


func m_move_enemy_towards_player(unit: Node2D) -> void:
	var player_units := get_tree().get_nodes_in_group("players")
	if player_units.is_empty():
		return
	var player: Node2D = player_units[0]
	var distance = abs(unit.current_cell.x - player.current_cell.x) + abs(unit.current_cell.y - player.current_cell.y)
	if distance > unit.detection_range:
		return
	var cells: Array[Vector2i] = get_reachable_cells(unit)
	if cells.is_empty():
		return
	var best_cell = unit.current_cell
	var best_distance := INF
	for cell in cells:
		var target_distance = abs(cell.x - player.current_cell.x) + abs(cell.y - player.current_cell.y)
		if not is_cell_occupied(cell) and target_distance < best_distance:
			best_distance = target_distance
			best_cell = cell
	if best_cell == unit.current_cell:
		return
	var path: Array = get_the_path(unit.current_cell, best_cell)
	if path.is_empty():
		return
	var serialized_path: Array[Dictionary] = []
	for path_cell in path:
		serialized_path.append({"x": path_cell.x, "y": path_cell.y})
	var path_data := {"map_path": map_node.scene_file_path, "unit_name": unit.name, "start_x": unit.current_cell.x, "start_y": unit.current_cell.y, "path": serialized_path}
	Net.send("unit_move_path", path_data)
	await m_animate_shared_player_path(path_data)


func m_animate_shared_player_path(data: Dictionary) -> void:
	var path_map := String(data.get("map_path", ""))
	if not path_map.is_empty() and path_map != map_node.scene_file_path:
		return
	var unit: Node2D = null
	var unit_name := String(data.get("unit_name", "Player2D"))
	for candidate in get_tree().get_nodes_in_group("units"):
		if candidate.name == unit_name:
			unit = candidate as Node2D
			break
	if unit == null:
		return
	var pending_network_move := unit.has_meta("network_action_pending") and bool(unit.get_meta("network_action_pending"))
	if unit.is_moving and not pending_network_move:
		return
	if pending_network_move:
		unit.remove_meta("network_action_pending")
	var path_data: Array = data.get("path", [])
	if path_data.is_empty():
		return
	if unit is Player2D:
		unit.network_action_pending = false
	unit.is_moving = true
	unit.is_choosing_tile = false
	if unit.is_in_group("players") and interaction_manager != null:
		interaction_manager.refresh_prompt(unit)
	clear_highlights()
	var sprite := unit.get_child(0).get_node("AnimatedSprite2D") as AnimatedSprite2D
	anim_manager.play_anim(sprite, "Walk")
	for cell_data_variant in path_data:
		if not is_instance_valid(unit):
			return
		if cell_data_variant is Dictionary:
			var cell_data: Dictionary = cell_data_variant
			var step_cell := Vector2i(int(cell_data.get("x", unit.current_cell.x)), int(cell_data.get("y", unit.current_cell.y)))
			if step_cell.x > unit.current_cell.x:
				unit.facing_left = false
			elif step_cell.x < unit.current_cell.x:
				unit.facing_left = true
			anim_manager.apply_facing(sprite, unit.facing_left)
			var step_tween := create_tween()
			step_tween.tween_property(unit, "global_position", ground_layer.to_global(ground_layer.map_to_local(step_cell)), 0.34)
			await step_tween.finished
			unit.current_cell = step_cell
	if not is_instance_valid(unit):
		return
	unit.is_moving = false
	anim_manager.play_anim(sprite, "Idle")
	unit.emit_signal("moved_finished", unit)
	clear_highlights()
	reachable_cells.clear()
	selected_cell = Vector2i.ZERO
	if unit is Player2D:
		unit.network_action_pending = false
	if unit.is_in_group("players") and not Net.is_online():
		await enemy_turn()
	elif Net.mode == Net.Mode.CLIENT and unit.is_in_group("players"):
		await get_tree().process_frame
		if not combat_manager.in_combat:
			MultiplayerManager.m_finish_multiplayer_turn_after_move()


# Ajouté pour le multijoueur
func m_apply_remote_map_change(map_path: String, placeplayeratmarker: bool) -> void:
	if map_node != null and map_node.scene_file_path == map_path:
		return
	change_map(map_path, placeplayeratmarker)
