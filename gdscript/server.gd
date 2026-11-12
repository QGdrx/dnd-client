extends Node
## Scène du serveur : res://scenes/server.tscn
# Pour l'instant elle démarre le serveur et affiche ce qui se passe.
# Le relais des messages est fait par Net. Les tours, la liste des joueurs
# et le narrateur seront ajoutés ici dans les parties suivantes.

func _ready() -> void:
	Net.client_connected.connect(_on_client_connected)
	Net.client_disconnected.connect(_on_client_disconnected)
	Net.server_message_received.connect(_on_server_message_received)
	var port := int(_get_arg("port", str(Net.DEFAULT_PORT)))
	if Net.start_server(port) != OK:
		get_tree().quit(1)
		return
		
	NarratorLLM.m_setup_multiplayer_server()
	NarratorTTS.m_setup_multiplayer_server()
	print("=== SERVEUR PRET ===")
	
	print("Port (UDP) : %d" % port)
	print("Adresses a donner aux joueurs : ", ", ".join(Net.get_local_ipv4_addresses()))


func _on_client_connected(peer_id: int) -> void:
	print("Joueur connecte : %d (%d connecte(s))" % [peer_id, multiplayer.get_peers().size()])


func _on_client_disconnected(peer_id: int) -> void:
	print("Joueur parti : %d (%d connecte(s))" % [peer_id, multiplayer.get_peers().size()])


# Messages destinés au serveur seulement.
func _on_server_message_received(sender: int, type: String, data: Dictionary) -> void:
	print("Message pour le serveur : '%s' de %d : %s" % [type, sender, str(data)])
	if type == "ping":
		Net.send("pong", data, sender)


# Lit un argument de la forme --nom=valeur donné après "--" en ligne de commande.
func _get_arg(key: String, default_value: String) -> String:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--%s=" % key):
			return arg.get_slice("=", 1)
	return default_value


# Ajouté pour le multijoueur
var m_connected_players: Array[int] = []
var m_current_player_id: int = 0
var m_turn_number: int = 0
var m_shared_player_state: Dictionary = {}
var m_shared_inventory_state: Dictionary = {}


# Ajouté pour le multijoueur
func _enter_tree() -> void:
	call_deferred("m_connect_multiplayer_signals")


# Ajouté pour le multijoueur
func m_connect_multiplayer_signals() -> void:
	if not Net.client_connected.is_connected(m_on_client_connected):
		Net.client_connected.connect(m_on_client_connected)

	if not Net.client_disconnected.is_connected(m_on_client_disconnected):
		Net.client_disconnected.connect(m_on_client_disconnected)

	if not Net.server_message_received.is_connected(m_on_server_message_received):
		Net.server_message_received.connect(m_on_server_message_received)

	if not Net.message_relayed.is_connected(m_on_message_relayed):
		Net.message_relayed.connect(m_on_message_relayed)

	if not Net.server_message_received.is_connected(m_on_map_change_request):
		Net.server_message_received.connect(m_on_map_change_request)


# Ajouté pour le multijoueur
func m_on_client_connected(peer_id: int) -> void:
	if not m_connected_players.has(peer_id):
		m_connected_players.append(peer_id)

	if m_current_player_id == 0:
		m_current_player_id = peer_id
		m_turn_number = 1

	Net.send("player_joined", {"peer_id": peer_id})
	m_broadcast_turn_state(false)


# Ajouté pour le multijoueur
func m_on_client_disconnected(peer_id: int) -> void:
	m_connected_players.erase(peer_id)
	Net.send("player_left", {"peer_id": peer_id})

	if m_connected_players.is_empty():
		m_current_player_id = 0
		m_turn_number = 0
	elif m_current_player_id == peer_id:
		m_current_player_id = m_connected_players[0]
		m_turn_number += 1

	m_broadcast_turn_state(false)


# Ajouté pour le multijoueur
func m_on_server_message_received(sender: int, type: String, data: Dictionary) -> void:
	match type:
		"request_player_list":
			Net.send("player_list", {
				"players": m_connected_players.duplicate(),
				"shared_state": m_shared_player_state.duplicate(true),
				"active_peer_id": m_current_player_id,
				"turn_number": m_turn_number
			}, sender)

		"request_turn_state":
			m_send_turn_state(sender, false)

		"request_end_turn", "request_attack_finished":
			if sender != m_current_player_id or m_connected_players.is_empty():
				Net.send("turn_rejected", {
					"active_peer_id": m_current_player_id
				}, sender)
				return

			var current_index := m_connected_players.find(m_current_player_id)
			if current_index < 0:
				current_index = 0

			m_current_player_id = m_connected_players[
				(current_index + 1) % m_connected_players.size()
			]
			m_turn_number += 1
			m_broadcast_turn_state(type == "request_end_turn")

		"inventory_action_request":
			m_handle_inventory_request(sender, data)

		"inventory_state_request":
			m_handle_inventory_state_request(sender)
		"request_restart":
			if m_connected_players.has(sender):
				Net.send("restart_game")


# Ajouté pour le multijoueur
func m_broadcast_turn_state(run_enemy_turn: bool) -> void:
	Net.send("turn_started", {
		"active_peer_id": m_current_player_id,
		"turn_number": m_turn_number,
		"run_enemy_turn": run_enemy_turn
	})


# Ajouté pour le multijoueur
func m_send_turn_state(peer_id: int, run_enemy_turn: bool) -> void:
	Net.send("turn_started", {
		"active_peer_id": m_current_player_id,
		"turn_number": m_turn_number,
		"run_enemy_turn": run_enemy_turn
	}, peer_id)


# Ajouté pour le multijoueur
func m_on_message_relayed(sender: int, type: String, data: Dictionary) -> void:
	if type == "player_state":
		m_shared_player_state = data.duplicate(true)

	elif type == "inventory_state":
		m_shared_inventory_state = data.duplicate(true)


# Ajouté pour le multijoueur
func m_on_map_change_request(sender: int, type: String, data: Dictionary) -> void:
	if type != "request_map_change":
		return

	if sender != m_current_player_id:
		Net.send("turn_rejected", {
			"active_peer_id": m_current_player_id
		}, sender)
		return

	var map_path := String(data.get("map_path", ""))
	if map_path.is_empty():
		return

	var map_data := {
		"map_path": map_path,
		"placeplayeratmarker": bool(data.get("placeplayeratmarker", false)),
		"sender": sender
	}

	Net.send("map_change", map_data)


# Ajouté pour le multijoueur
func m_handle_inventory_request(sender: int, data: Dictionary) -> void:
	if not m_connected_players.has(sender):
		Net.send("inventory_action_rejected", {"reason": "invalid_sender"}, sender)
		return

	if sender != m_current_player_id:
		Net.send("inventory_action_rejected", {
			"reason": "not_your_turn",
			"active_peer_id": m_current_player_id
		}, sender)
		return

	var action := String(data.get("action", ""))
	var item_id := String(data.get("item_id", ""))
	var slot := String(data.get("slot", ""))
	var extra_data: Dictionary = data.get("extra_data", {})

	if action not in ["use", "equip", "unequip", "open_chest"]:
		Net.send("inventory_action_rejected", {"reason": "invalid_action"}, sender)
		return

	if action in ["use", "equip"] and item_id.is_empty():
		Net.send("inventory_action_rejected", {"reason": "missing_item"}, sender)
		return

	if action == "unequip" and slot.is_empty():
		Net.send("inventory_action_rejected", {"reason": "missing_slot"}, sender)
		return

	if action == "open_chest" and String(extra_data.get("chest_id", "")).is_empty():
		Net.send("inventory_action_rejected", {"reason": "missing_chest_id"}, sender)
		return

	var payload := data.duplicate(true)
	payload["sender_peer_id"] = sender

	# Le serveur relaie l'action validée à tous les clients, expéditeur compris.
	Net.send("inventory_action_apply", payload)


# Ajouté pour le multijoueur
func m_handle_inventory_state_request(sender: int) -> void:
	if not m_connected_players.has(sender):
		return

	if m_shared_inventory_state.is_empty():
		return

	# Répond avec le dernier état d'inventaire reçu et mémorisé par le serveur.
	Net.send("inventory_state", m_shared_inventory_state.duplicate(true), sender)
