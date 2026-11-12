extends Node
## Autoload "Net" : res://gdscript/net.gd
#
# Seul point d'entrée du réseau : le reste du jeu n'appelle jamais ENet ni
# `multiplayer` directement, seulement Net.
#
# Trois rôles possibles :
#   SOLO   : aucune connexion. Les messages envoyés reviennent directement vers nous,
#            donc on peut jouer seul avec exactement le même code.
#   CLIENT : connecté à un serveur.
#   SERVER : écoute les clients et relaie leurs messages. Il ne fait pas tourner le jeu.
#
# Trois façons d'envoyer un message :
#   Net.send(type, data)            -> à tous les joueurs (expéditeur compris), via le serveur
#   Net.send(type, data, peer_id)   -> à un seul joueur
#   Net.send_to_server(type, data)  -> au serveur seulement (il ne le relaie pas)
#
# Un message = un `type` (texte, ex. "moved") + un `data` (dictionnaire de valeurs).
# À la réception : signal message_received (clients) ou server_message_received (serveur).

const DEFAULT_PORT := 55556

# Dans Godot, chaque machine du réseau (le serveur compris) a un identifiant numérique.
# Celui du serveur vaut toujours 1 : c'est ce qui permet de lui envoyer un message
# (rpc_id(1, ...)) et de reconnaître qu'un message vient de lui.
const SERVER_ID := 1

enum Mode { SOLO, CONNECTING, CLIENT, SERVER }

var mode: Mode = Mode.SOLO
var my_id: int = SERVER_ID       # identifiant réseau de cette instance
var log_traffic: bool = true     # mettre false pour couper les prints du réseau

var _peer: ENetMultiplayerPeer = null

# --- Signaux côté client (et en solo) ---
# sender = identifiant réseau de l'expéditeur (1 = le serveur)
signal message_received(type: String, data: Dictionary, sender: int)
signal connected_to_server
signal connection_failed
signal disconnected_from_server

# --- Signaux côté serveur ---
signal server_message_received(sender: int, type: String, data: Dictionary)
# Tous les messages relayés passent aussi par ce signal côté serveur.
# Il sert uniquement à mémoriser le dernier état annoncé par chaque joueur,
# sans valider ni recalculer ses déplacements.
signal message_relayed(sender: int, type: String, data: Dictionary)
signal client_connected(peer_id: int)
signal client_disconnected(peer_id: int)


func _ready() -> void:
	multiplayer.connected_to_server.connect(_on_connected_to_server)
	multiplayer.connection_failed.connect(_on_connection_failed)
	multiplayer.server_disconnected.connect(_on_server_disconnected)
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)


# ======================================================================
# Connexion
# ======================================================================

# Démarre le serveur (utilisé uniquement par la scène serveur).
func start_server(port: int = DEFAULT_PORT) -> Error:
	if mode != Mode.SOLO:
		push_warning("Net : déjà en réseau, appelle leave() d'abord.")
		return ERR_ALREADY_IN_USE
	var peer := ENetMultiplayerPeer.new()
	# ENet demande un nombre maximum de clients : 4095 est le plus haut qu'il accepte,
	# donc pas de limite en pratique.
	var err := peer.create_server(port, 4095)
	if err != OK:
		push_error("Net : impossible de créer le serveur sur le port %d (erreur %d). Port déjà utilisé ?" % [port, err])
		return err
	_peer = peer
	multiplayer.multiplayer_peer = peer
	mode = Mode.SERVER
	my_id = SERVER_ID
	_log("serveur démarré sur le port %d" % port)
	return OK


# Se connecte à un serveur. La réponse arrive plus tard par les signaux
# connected_to_server ou connection_failed.
func join_server(ip: String, port: int = DEFAULT_PORT) -> Error:
	if mode != Mode.SOLO:
		push_warning("Net : déjà en réseau, appelle leave() d'abord.")
		return ERR_ALREADY_IN_USE
	if ip.is_empty():
		push_error("Net : adresse IP vide.")
		return ERR_INVALID_PARAMETER
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_client(ip, port)
	if err != OK:
		push_error("Net : impossible de se connecter à %s:%d (erreur %d)." % [ip, port, err])
		return err
	_peer = peer
	multiplayer.multiplayer_peer = peer
	mode = Mode.CONNECTING
	_log("connexion à %s:%d..." % [ip, port])
	return OK


# Se déconnecte et repasse en mode solo.
func leave() -> void:
	_reset_to_solo()


func is_online() -> bool:
	return mode == Mode.CLIENT or mode == Mode.SERVER


# Adresses IPv4 de cette machine (pour dire aux joueurs où se connecter).
func get_local_ipv4_addresses() -> PackedStringArray:
	var result := PackedStringArray()
	for address in IP.get_local_addresses():
		if address.count(".") == 3 and not address.begins_with("127.") and not address.begins_with("169.254."):
			result.append(address)
	return result


func _reset_to_solo() -> void:
	if _peer != null:
		_peer.close()
		_peer = null
	multiplayer.multiplayer_peer = null
	mode = Mode.SOLO
	my_id = SERVER_ID


# ======================================================================
# Envoi
# ======================================================================

# Envoie un message à tout le monde (target_peer = 0) ou à un seul joueur.
# Sur un client, le message passe par le serveur et REVIENT aussi à l'expéditeur :
# c'est voulu, pour que tout le monde applique l'action au même moment.
# Sur le serveur, send() sert à parler aux clients.
func send(type: String, data: Dictionary = {}, target_peer: int = 0) -> void:
	match mode:
		Mode.SOLO:
			# Pas de réseau : le message revient vers nous, mais à la frame suivante,
			# comme sur un vrai réseau, pour que le comportement reste identique.
			if target_peer == 0 or target_peer == my_id:
				_log("(solo) '%s' renvoyé à moi-même" % type)
				call_deferred("emit_signal", "message_received", type, data, my_id)
		Mode.CLIENT:
			_log("envoi '%s' -> serveur (cible : %s)" % [type, "tous" if target_peer == 0 else str(target_peer)])
			rpc_relay.rpc_id(SERVER_ID, type, data, target_peer)
		Mode.SERVER:
			_deliver(type, data, SERVER_ID, target_peer)
		_:
			push_warning("Net.send('%s') ignoré : connexion pas encore établie." % type)


# Envoie un message au serveur seulement (il ne le relaie à personne).
# Exemples futurs : join (nom du joueur), end_turn, narrator_event.
func send_to_server(type: String, data: Dictionary = {}) -> void:
	match mode:
		Mode.CLIENT:
			_log("envoi '%s' -> serveur seulement" % type)
			rpc_to_server.rpc_id(SERVER_ID, type, data)
		Mode.CONNECTING:
			push_warning("Net.send_to_server('%s') ignoré : connexion pas encore établie." % type)
		_:
			pass  # solo : pas de serveur, rien à faire


# ======================================================================
# Fonctions appelées à distance (@rpc)
# Une fonction @rpc s'exécute sur l'AUTRE machine quand on l'appelle avec .rpc_id().
# Elle doit exister, avec le même nom, sur toutes les machines : c'est le cas puisque
# Net est le même autoload partout.
# ======================================================================

# Client -> serveur : "relaie ce message".
@rpc("any_peer", "call_remote", "reliable")
func rpc_relay(type: String, data: Dictionary, target_peer: int) -> void:
	if mode != Mode.SERVER:
		return
	var sender := multiplayer.get_remote_sender_id()  # le serveur lit lui-même qui a envoyé
	_log("relais '%s' de %d (cible : %s)" % [type, sender, "tous" if target_peer == 0 else str(target_peer)])
	message_relayed.emit(sender, type, data)
	_deliver(type, data, sender, target_peer)


# Client -> serveur : message destiné au serveur seulement.
@rpc("any_peer", "call_remote", "reliable")
func rpc_to_server(type: String, data: Dictionary) -> void:
	if mode != Mode.SERVER:
		return
	var sender := multiplayer.get_remote_sender_id()
	_log("reçu '%s' de %d" % [type, sender])
	server_message_received.emit(sender, type, data)


# Serveur -> client(s) : livraison d'un message. Seul le serveur peut l'appeler ("authority").
@rpc("authority", "call_remote", "reliable")
func rpc_deliver(type: String, data: Dictionary, sender: int) -> void:
	_log("reçu '%s' de %d" % [type, sender])
	message_received.emit(type, data, sender)


# Côté serveur : envoie un message à tous les clients ou à un seul.
func _deliver(type: String, data: Dictionary, sender: int, target_peer: int) -> void:
	if target_peer == 0:
		rpc_deliver.rpc(type, data, sender)
	elif multiplayer.get_peers().has(target_peer):
		rpc_deliver.rpc_id(target_peer, type, data, sender)
	else:
		_log("destinataire %d introuvable (déjà parti ?), message '%s' abandonné" % [target_peer, type])


# ======================================================================
# Réactions aux évènements de connexion
# ======================================================================

func _on_connected_to_server() -> void:
	mode = Mode.CLIENT
	my_id = multiplayer.get_unique_id()
	_log("connecté, mon identifiant : %d" % my_id)
	connected_to_server.emit()


func _on_connection_failed() -> void:
	_log("connexion impossible")
	_reset_to_solo()
	connection_failed.emit()


func _on_server_disconnected() -> void:
	_log("le serveur s'est arrêté ou la connexion est perdue")
	_reset_to_solo()
	disconnected_from_server.emit()


func _on_peer_connected(peer_id: int) -> void:
	if mode == Mode.SERVER:
		_log("client %d connecté" % peer_id)
		client_connected.emit(peer_id)


func _on_peer_disconnected(peer_id: int) -> void:
	if mode == Mode.SERVER:
		_log("client %d déconnecté" % peer_id)
		client_disconnected.emit(peer_id)


func _log(text: String) -> void:
	if log_traffic:
		print("[Net/%s] %s" % [Mode.keys()[mode], text])
