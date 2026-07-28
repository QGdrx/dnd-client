extends Node2D

# References 
@onready var map_node : Node2D = $"../ExteriorMapTest"
@onready var collisions : Node2D = $"../ExteriorMapTest/Collisions"
@onready var highlight_layer: TileMapLayer = $"../ExteriorMapTest/highlight_layer"
@onready var ground_layer : TileMapLayer = $"../ExteriorMapTest/Ground"
@onready var players : Node2D = $"../Units/Players"
@onready var npcs : Node2D = $"../Units/NPCs"
@onready var anim_manager : Node2D = $"../AnimationManager"

# Other variables
const tile_size := Vector2i(32, 32)
var tile_layers: Array[TileMapLayer] = []
var highlighted_cells: Array[Vector2i] = []
var reachable_cells: Array[Vector2i] = []
var selected_cell: Vector2i = Vector2i.ZERO
var obstacle_cells: Array[Vector2i] = []


func _ready() -> void:
	if map_node == null:
		push_error("Map reference is incorrect")
		return
	for child in map_node.get_children():
		if child is TileMapLayer:
			tile_layers.append(child)
	if tile_layers.is_empty():
		push_error("There is no tiles in the map")
		return
		
	var all_units : Array[Node2D] = []
	all_units.append_array(players.get_children())
	all_units.append_array(npcs.get_children())
	
	for unit in all_units :
		for layer in tile_layers:
			var cell_position = ground_layer.local_to_map(ground_layer.to_local(unit.position))
			if layer.get_cell_source_id(cell_position) != -1:
				var data := layer.get_cell_tile_data(cell_position)
				if data != null and data.get_collision_polygons_count(0) == 0:
					unit.global_position = cell_position * tile_size[0]
					unit.current_cell = cell_position
		anim_manager.play_anim(unit.get_child(0).get_node("AnimatedSprite2D") as AnimatedSprite2D, "Idle")
	
	obstacle_cells.clear()
	for body in collisions.get_children():
		if body is StaticBody2D:
			var cell_position = ground_layer.local_to_map(ground_layer.to_local(body.position))
			if cell_position not in obstacle_cells:
				obstacle_cells.append(cell_position)


func can_move_to(cell: Vector2i) -> bool:
	if cell in obstacle_cells:
		return false
	
	var has_tile : bool = false
	for layer in tile_layers:
		if layer != highlight_layer:
			if layer.get_cell_source_id(cell) != -1:
				has_tile = true
				var data := layer.get_cell_tile_data(cell)
				if data != null and layer.tile_set != null and layer.tile_set.get_physics_layers_count() > 0:
					if data.get_collision_polygons_count(0) > 0:
						return false
	return has_tile


# Get all reachable cells from a unit
func get_reachable_cells(unit : Node2D) -> Array[Vector2i] :
	reachable_cells.clear()

	var visited_cells: Array[Vector2i] = [unit.current_cell]
	var next_cells_to_check: Array[Vector2i] = [unit.current_cell]

	for i in range(unit.movement_speed) :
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


func update_selection_highlight(cell : Vector2i) -> void:
	selected_cell = cell
	refresh_highlights()


func confirm_selection(unit : Node2D) -> void:
	if not is_cell_selectable(selected_cell):
		return
	move_to_cell(unit, selected_cell)


func move_to_cell(unit : Node2D, cell: Vector2i) -> void:
	if not is_cell_selectable(cell):
		return
	var path = get_the_path(unit.current_cell, cell)
	print(path)
	if path.is_empty():
		return
	unit.is_moving = true
	unit.is_choosing_tile = false
	clear_highlights()
	anim_manager.play_anim(unit.get_child(0).get_node("AnimatedSprite2D") as AnimatedSprite2D, "Walk")
	for step_cell in path:
		if step_cell.x > unit.current_cell.x:
			unit.facing_left = false
		elif step_cell.x < unit.current_cell.x:
			unit.facing_left = true
		anim_manager.apply_facing(unit.get_child(0).get_node("AnimatedSprite2D") as AnimatedSprite2D, unit.facing_left)
		
		var tween = create_tween()
		tween.tween_property(unit, "global_position", Vector2(step_cell * tile_size), 0.26)
		await tween.finished
		unit.current_cell = step_cell
		print(unit.current_cell)
	unit.is_moving = false
	unit.emit_signal("moved_finished", unit)
	anim_manager.play_anim(unit.get_child(0).get_node("AnimatedSprite2D") as AnimatedSprite2D, "Idle")


func move_selection(dir: Vector2i) -> void:
	var target := selected_cell + dir
	while is_cell_on_map(target) and not is_cell_selectable(target):
		target += dir
	if is_cell_selectable(target):
		update_selection_highlight(target)
