extends Node2D


func apply_facing(anim_player: AnimatedSprite2D, facing_left: bool) -> void:
	if anim_player:
		anim_player.flip_h = facing_left


func play_anim(anim_player: AnimatedSprite2D, anim_name: String) -> void:
	if anim_player == null or anim_player.sprite_frames == null:
		return
	if not anim_player.sprite_frames.has_animation(anim_name):
		push_warning("animation_manager : '%s' introuvable sur %s, animations disponibles : %s" % [anim_name, anim_player.get_path(), anim_player.sprite_frames.get_animation_names()])
		return
	anim_player.play(anim_name)

	if anim_name != "Idle" and anim_name != "Death":
		var finished_callable := Callable(self, "_on_anim_finished").bind(anim_player)
		if not anim_player.animation_finished.is_connected(finished_callable):
			anim_player.animation_finished.connect(finished_callable, CONNECT_ONE_SHOT)


func _on_anim_finished(anim_player: Node2D) -> void:
	play_anim(anim_player, "Idle")


func await_animation_finished(anim_player: AnimatedSprite2D) -> void:
	if not anim_player:
		push_error("animation_manager : Can't await animation of inexistent animation player")
		return

	var anim_name = anim_player.animation
	var unit = anim_player.get_meta("unit", null)
	var duration : float = 0.45 # Valeur si le perso n'a pas la méthode / variable de temps définies
	if unit and unit.has_method("get_anim_duration"):
		duration = unit.get_anim_duration(anim_name)
	await get_tree().create_timer(duration).timeout
