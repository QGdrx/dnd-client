extends Node
## Autoload : NarratorLLM
# URL de l'API Ollama (port par défaut : 11434)
@export var ollama_url: String = "http://127.0.0.1:11434/api/chat"
# URL pour vérifier qu'Ollama tourne
@export var ollama_health_url: String = "http://127.0.0.1:11434/"
# Modèle utilisé
@export var model_name: String = "gemma3:4b"

var http_tts := HTTPRequest.new()

# --- Réglages du LLM ---
const NUM_CTX: int = 8192
const NUM_PREDICT: int = 80 # cap dur : garantit une réponse courte quoi qu'il arrive
const TEMPERATURE: float = 0.65 # plus bas = moins de risque de dérive vers l'anglais
const REPEAT_PENALTY: float = 1.05
const KEEP_ALIVE: String = "30m"

# Historique de conversation envoyé à chaque requête pour garder le contexte
# Je pourrais rajouter un nombre maximal pour l'historique plus tard pour des raisons d'optimisations
var conversation_history: Array[Dictionary] = []
var is_busy: bool = false
var pending_queue: Array[String] = []

# Pour le Health check
var http_health := HTTPRequest.new()
const HEALTH_RETRY_DELAY: float = 2.0
var is_ready: bool = false

signal response_received (text: String)
signal request_failed (error_message: String)
signal ollama_ready

func _on_response(text: String) -> void:
	print ("Narrateur : ", text)

func _on_failed(error: String) -> void:
	print ("Erreur : ", error)

## Réinitialise l'historique de conversation en ne gardant que le fichier comportemental
func reset_conversation() -> void:
	conversation_history.clear()
	var prompt : String
	var file := FileAccess.open("res://narrator/narrator_persona.txt", FileAccess.READ)
	if file:
		prompt = file.get_as_text()
		file.close()
	conversation_history.append({"role": "system", "content": prompt})


## Vérifie qu'Ollama répond. Si non, retente toutes les HEALTH_RETRY_DELAY secondes.
func check_ollama_ready() -> void:
	http_health.request_completed.connect(_on_health_response, CONNECT_ONE_SHOT)
	var error: Error = http_health.request(ollama_health_url)
	if error != OK:
		request_failed.emit("Impossible de contacter Ollama (code erreur Godot : %d)." % error)
		await get_tree().create_timer(HEALTH_RETRY_DELAY).timeout
		check_ollama_ready()


func _on_health_response(_result: int, response_code: int, _headers: PackedStringArray, _body: PackedByteArray) -> void:
	if response_code == 200:
		is_ready = true
		ollama_ready.emit()
		print("Ollama est disponible.")
		process_queue_and_request()
	else:
		request_failed.emit("Ollama ne répond pas (code %d). Est-il bien lancé sur %s ?" % [response_code, ollama_url])
		await get_tree().create_timer(HEALTH_RETRY_DELAY).timeout
		check_ollama_ready()


func _ready() -> void:
	http_tts.request_completed.connect(on_request_completed)
	http_tts.timeout = 60.0 # Temps maximum avec que la requête échoue
	reset_conversation()
	self.response_received.connect(_on_response)
	self.request_failed.connect(_on_failed)
	add_child(http_tts)
	add_child(http_health)
	check_ollama_ready()

	#self.ask("""FAITS :- Tu viens de faire apparaître le héros dans une forêt mourante entourée de ruines de pierre.- Il doit rejoindre la grotte proche au bout du chemin de pierre pour continuer.- Un loup hostile rôde près de l'entrée de la grotte. Le joueur ne l'a pas remarqué.""")
	self.ask("""FAITS :- Le joueur vient de mourir contre un loup sans même lui faire la moitié de sa vie. -Il était devant la grotte et n'a pas encore pu entrer dedans. -C'est la première fois qu'il meurt contre le loup.""")


func on_request_completed(result: int, response_code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	is_busy = false
	if result != HTTPRequest.RESULT_SUCCESS:
		request_failed.emit("Échec du réseau (result = %d). Est-ce qu'Ollama tourne bien sur %s." % [result, ollama_url])
		process_queue_and_request()
		return
	if response_code != 200:
		request_failed.emit("Code erreur HTTP : %d. Le modèle '%s' est-il bien téléchargé ?" % [response_code, model_name])
		process_queue_and_request()
		return
	var json_text: String = body.get_string_from_utf8()
	var parsed = JSON.parse_string(json_text)
	if parsed == null or not parsed.has("message"):
		request_failed.emit("Réponse Ollama invalide ou vide, message ignoré.")
		process_queue_and_request()
		return
	var narrator_message: String = parsed["message"]["content"]
	conversation_history.append({"role": "assistant", "content": narrator_message})
	response_received.emit(narrator_message)
	# Fonction pour lire le message du narrateur à voix haute
	#NarratorTTS.speak(narrator_message)
	#NarratorTTS.speak("Ok bon, là je suis entrain de réciter un message très long dans le but de vérifier si ma voix n'a pas des bugs bizarres lors de la génération. C'est un peu bizarre non ? Après ça peut aussi rendre parfaitement bien... Il faut dire que ça dépendra du rendu ! Moi je pense que ça rendra bien donc je suis assez confiant ! Mais aller, je pense qu'avec ça on a assez de données pour savoir si le TTS est bien ou non.")
	NarratorTTS.speak("Ceci est dit avec la première voix.")          # voice1 par défaut, pas besoin de le préciser
	NarratorTTS.speak("Ceci est dit avec la deuxième voix.", "voice2")
	process_queue_and_request()


## Met un message en file d'attente
func ask(message: String) -> void:
	pending_queue.append(message)
	process_queue_and_request()


## Traite le prochain message en attente et l'envoie au TTS
func process_queue_and_request() -> void:
	if not is_ready or is_busy or pending_queue.is_empty():
		return
	var message: String = pending_queue.pop_front()
	conversation_history.append({"role": "user", "content": message})
	var body: Dictionary = {
		"model": model_name,
		"messages": conversation_history,
		"stream": false,
		"keep_alive": KEEP_ALIVE,
		"options": {
			"num_predict": NUM_PREDICT,
			"num_ctx": NUM_CTX,
			"temperature": TEMPERATURE,
			"repeat_penalty": REPEAT_PENALTY,
			"stop": ["\n\n"]
		}
	}
	var json_body: String = JSON.stringify(body)
	var headers: PackedStringArray = ["Content-Type: application/json"]

	# C'est ici que l'on envoie la requête. Pas besoin de lancer l'IA sur un terminal.
	var error: Error = http_tts.request(ollama_url, headers, HTTPClient.METHOD_POST, json_body)
	if error != OK:
		request_failed.emit("Impossible d'envoyer la requête (code erreur Godot : %d). Ollama est-il bien lancé ?" % error)
		# On remet le message en tête de file pour ne pas le perdre, et on annule l'ajout à l'historique fait juste au-dessus.
		pending_queue.push_front(message)
		conversation_history.pop_back()
		return
	is_busy = true

# Si jamais on veut supprimer les anciens messages pour optimiser un jour (ou pour d'autres raisons)
func delete_messages() -> void:
	pass
