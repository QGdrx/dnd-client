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

# --- Mesures de temps ---
var pending_ask_ms: Array[int] = []   # même ordre que pending_queue : instant où chaque message a été demandé
var current_ask_ms: int = 0
var request_sent_ms: int = 0

# --- Préchauffage au lancement ---
var http_warmup := HTTPRequest.new()
var warmup_start_ms: int = 0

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

func ns_to_ms(ns) -> int:
	return roundi(float(ns) / 1000000.0)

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
		warm_up()
		process_queue_and_request()
	else:
		request_failed.emit("Ollama ne répond pas (code %d). Est-il bien lancé sur %s ?" % [response_code, ollama_url])
		await get_tree().create_timer(HEALTH_RETRY_DELAY).timeout
		check_ollama_ready()


## Préchauffage : charge le modèle en VRAM et fait lire la persona (system prompt) à Ollama
## avant le premier évènement. Les options (surtout num_ctx) doivent rester identiques
## aux vraies requêtes, sinon Ollama recharge le modèle. L'historique n'est pas modifié.
func warm_up() -> void:
	var body: Dictionary = {
		"model": model_name,
		"messages": [conversation_history[0], {"role": "user", "content": "Prêt ?"}],
		"stream": false,
		"keep_alive": KEEP_ALIVE,
		"options": {
			"num_predict": 1,
			"num_ctx": NUM_CTX,
			"temperature": TEMPERATURE,
			"repeat_penalty": REPEAT_PENALTY,
			"stop": ["\n\n"]
		}
	}
	var headers: PackedStringArray = ["Content-Type: application/json"]
	warmup_start_ms = Time.get_ticks_msec()
	var error: Error = http_warmup.request(ollama_url, headers, HTTPClient.METHOD_POST, JSON.stringify(body))
	if error != OK:
		print("[LLM warm-up] impossible d'envoyer la requête (code %d), on continue sans." % error)
		return
	# Les vraies requêtes attendent la fin du préchauffage (voir process_queue_and_request)
	is_busy = true
	print("[LLM warm-up] démarrage...")


func on_warmup_completed(result: int, response_code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	is_busy = false
	if result != HTTPRequest.RESULT_SUCCESS or response_code != 200:
		print("[LLM warm-up] échec (result %d, code %d), on continue sans." % [result, response_code])
	else:
		var parsed = JSON.parse_string(body.get_string_from_utf8())
		if parsed is Dictionary:
			print("[LLM warm-up] terminé en %d ms (chargement modèle %d ms, lecture du prompt %d ms / %d tok)" % [
				Time.get_ticks_msec() - warmup_start_ms,
				ns_to_ms(parsed.get("load_duration", 0)),
				ns_to_ms(parsed.get("prompt_eval_duration", 0)),
				int(parsed.get("prompt_eval_count", 0))])
	process_queue_and_request()


func _ready() -> void:
	http_tts.request_completed.connect(on_request_completed)
	http_tts.timeout = 60.0 # Temps maximum avec que la requête échoue
	http_warmup.request_completed.connect(on_warmup_completed)
	http_warmup.timeout = 180.0 # Le premier chargement du modèle peut être long
	reset_conversation()
	self.response_received.connect(_on_response)
	self.request_failed.connect(_on_failed)
	add_child(http_tts)
	add_child(http_warmup)
	add_child(http_health)
	check_ollama_ready()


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
	var narrator_message: String = String(parsed["message"]["content"]).strip_edges()
	conversation_history.append({"role": "assistant", "content": narrator_message})
	response_received.emit(narrator_message)

	# Mesures de temps (les durées d'Ollama sont en nanosecondes)
	var gen_ms := ns_to_ms(parsed.get("eval_duration", 0))
	var gen_tokens: int = int(parsed.get("eval_count", 0))
	var tokens_per_s: float = float(gen_tokens) / (gen_ms / 1000.0) if gen_ms > 0 else 0.0
	var timing := {
		"event_ms": current_ask_ms,
		"llm_queue_ms": request_sent_ms - current_ask_ms,
		"llm_total_ms": Time.get_ticks_msec() - request_sent_ms,
		"llm_load_ms": ns_to_ms(parsed.get("load_duration", 0)),
		"llm_prompt_ms": ns_to_ms(parsed.get("prompt_eval_duration", 0)),
		"llm_prompt_tokens": int(parsed.get("prompt_eval_count", 0)),
		"llm_gen_ms": gen_ms,
		"llm_gen_tokens": gen_tokens,
		"llm_tps": snappedf(tokens_per_s, 0.1),
		"history_msgs": conversation_history.size(),
	}
	print("[LLM] attente file %d ms | total %d ms (chargement modèle %d ms, lecture du prompt %d ms / %d tok, génération %d ms / %d tok = %.1f tok/s) | historique %d msgs" % [
		timing["llm_queue_ms"], timing["llm_total_ms"], timing["llm_load_ms"],
		timing["llm_prompt_ms"], timing["llm_prompt_tokens"],
		gen_ms, gen_tokens, tokens_per_s, timing["history_msgs"]])

	# Fonction pour lire le message du narrateur à voix haute
	NarratorTTS.speak(narrator_message, "voice1", "fr", timing)
	process_queue_and_request()


## Met un message en file d'attente
func ask(message: String) -> void:
	pending_queue.append(message)
	pending_ask_ms.append(Time.get_ticks_msec())
	process_queue_and_request()


## Traite le prochain message en attente et l'envoie au TTS
func process_queue_and_request() -> void:
	if not is_ready or is_busy or pending_queue.is_empty():
		return
	var message: String = pending_queue.pop_front()
	current_ask_ms = pending_ask_ms.pop_front()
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
	request_sent_ms = Time.get_ticks_msec()
	var error: Error = http_tts.request(ollama_url, headers, HTTPClient.METHOD_POST, json_body)
	if error != OK:
		request_failed.emit("Impossible d'envoyer la requête (code erreur Godot : %d). Ollama est-il bien lancé ?" % error)
		# On remet le message en tête de file pour ne pas le perdre, et on annule l'ajout à l'historique fait juste au-dessus.
		pending_queue.push_front(message)
		pending_ask_ms.push_front(current_ask_ms)
		conversation_history.pop_back()
		return
	is_busy = true

# Si jamais on veut supprimer les anciens messages pour optimiser un jour (ou pour d'autres raisons)
func delete_messages() -> void:
	pass
