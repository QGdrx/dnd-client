extends Node

signal combat_started(attacking: String, defending: String)
signal combat_ended(victory: bool, attacking: String, defending: String)
signal item_picked_up(crafted: bool, item_name: String)
signal map_entered(has_torch: bool, map_name: String)
signal empty_chest_opened
signal game_launch

var has_narrated_launch : bool = false

const DISPLAY_NAMES := {
	"Wolf": "un loup",
	"CorruptedKnight": "le chevalier corrompu",
	"StoneGolem": "le golem de pierre",
	"Player2D": "le joueur",
	"shield": "le bouclier renforcé",
	"torch": "la torche",
	"magic_sword": "l'épée magique",
	"Cavern": "le premier niveau des cavernes",
	"Cave2": "le deuxième niveau des cavernes",
	"Cave3": "le troisième niveau des cavernes",
	"ExteriorMapTest": "la forêt",
	"Game": "la forêt",
	"gamewomanagers": "la forêt",
}

func _ready() -> void:
	combat_started.connect(on_combat_started)
	combat_ended.connect(on_combat_ended)
	item_picked_up.connect(on_item_picked_up)
	map_entered.connect(on_map_entered)
	game_launch.connect(on_game_launch)
	empty_chest_opened.connect(on_empty_chest_opened)


func display_name(node_name: String) -> String:
	for prefix in DISPLAY_NAMES:
		if node_name.begins_with(prefix):
			return DISPLAY_NAMES[prefix]
	return node_name

func on_combat_started (attacking: String, defending: String) -> void:
	narrate(["Un combat a lieu entre %s et %s." % [display_name(attacking), display_name(defending)]])

func on_combat_ended (victory: bool, enemy_name: String) -> void:
	if victory:
		narrate(["Le joueur vient de vaincre %s." % display_name(enemy_name)])
	else:
		narrate(["Le joueur vient de mourir contre %s." % display_name(enemy_name)])

func on_item_picked_up (crafted: bool, item_name: String) -> void:
	if crafted :
		narrate(["Le joueur vient de fabriquer : %s." % display_name(item_name)])
	else :
		narrate(["Le joueur vient de ramasser : %s." % display_name(item_name)])

func on_map_entered (has_torch: bool, map_name : String) -> void :
	if has_torch :
		narrate(["Le joueur vient d'entrer dans %s." % display_name(map_name)])
	else :
		narrate(["Le joueur vient d'entrer dans %s. Il n'a pas de torche." % display_name(map_name)])

func on_empty_chest_opened() -> void:
	narrate(["Le joueur vient d'ouvrir un coffre, mais il est vide."])

func on_game_launch () -> void:
	narrate(["Le joueur entre dans la forêt, il vient de commencer le jeu, explique lui la situation."])

func narrate(facts: Array[String]) -> void:
	print(facts)
	var text := "FAITS :\n" + "\n".join(facts.map(func(f): return "- " + f))
	NarratorLLM.ask(text)



# Ajouté pour le multijoueur
var m_multiplayer_client_enabled: bool = false


func m_setup_multiplayer_client() -> void:
	if Net.mode != Net.Mode.CLIENT:
		return
	if m_multiplayer_client_enabled:
		return
	m_multiplayer_client_enabled = true
	# Déconnecte les handlers locaux de narration.
	if combat_started.is_connected(on_combat_started):
		combat_started.disconnect(on_combat_started)
	if combat_ended.is_connected(on_combat_ended):
		combat_ended.disconnect(on_combat_ended)
	if item_picked_up.is_connected(on_item_picked_up):
		item_picked_up.disconnect(on_item_picked_up)
	if map_entered.is_connected(on_map_entered):
		map_entered.disconnect(on_map_entered)
	if empty_chest_opened.is_connected(on_empty_chest_opened):
		empty_chest_opened.disconnect(on_empty_chest_opened)
	if game_launch.is_connected(on_game_launch):
		game_launch.disconnect(on_game_launch)
	# Connecte les handlers réservés au multijoueur.
	combat_started.connect(m_on_combat_started)
	combat_ended.connect(m_on_combat_ended)
	item_picked_up.connect(m_on_item_picked_up)
	map_entered.connect(m_on_map_entered)
	empty_chest_opened.connect(m_on_empty_chest_opened)
	game_launch.connect(m_on_game_launch)


# Ajouté pour le multijoueur
func m_narrate(facts: String) -> void:
	if Net.mode != Net.Mode.CLIENT:
		return
	if facts.strip_edges().is_empty():
		return
	Net.send_to_server("narrator_request", {"message": "FAITS :\n" + facts})


func m_on_combat_started(attacking: String, defending: String) -> void:
	m_narrate("Un combat commence entre %s et %s." % [display_name(attacking), display_name(defending)])


func m_on_combat_ended (victory: bool, enemy_name: String) -> void:
	if victory:
		narrate(["Le joueur vient de vaincre %s." % display_name(enemy_name)])
	else:
		narrate(["Le joueur vient de mourir contre %s." % display_name(enemy_name)])

func m_on_item_picked_up(crafted: bool, item_name: String) -> void:
	var action := "fabriqué" if crafted else "ramassé"
	m_narrate("Le joueur a %s l'objet : %s." % [action, item_name])


func m_on_map_entered(has_torch: bool, map_name: String) -> void:
	var torch_status := "possède une torche" if has_torch else "ne possède pas de torche"
	m_narrate("Le joueur entre dans la zone %s et %s." % [map_name, torch_status])


func m_on_empty_chest_opened() -> void:
	m_narrate("Le joueur ouvre un coffre vide.")


func m_on_game_launch() -> void:
	m_narrate("Le jeu vient de commencer.")
