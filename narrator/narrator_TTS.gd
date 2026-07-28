extends Node
## Autoload : NarratorTTS

@export var python_executable_path: String = "C:/Users/quent/AppData/Local/Programs/Python/Python312/python.exe"
var python_file_name: String = "/loadTTS_pocket.py"
var voice_reference_file_name: String = "/voice_reference_fr_15s.wav"
var voice_reference_file_name_2: String = "/voice_reference_fr_15s_2.wav"
const SERVER_SCRIPT_SOURCE := "res://narrator/loadTTS_pocket.py"
const VOICE_REFERENCE_SOURCE := "res://narrator/voice_reference_fr_15s.wav"
const VOICE_REFERENCE_SOURCE_2 := "res://narrator/voice_reference_fr_15s_2.wav"
const PORT := "8123"
# Changer cette variable si je veux fermer le TTS à la fermeture du jeu
@export var keep_server_alive_after_quit: bool = true
var pid: int = -1
# Empêche de relancer un nouveau sous-processus à chaque tentative de health
var server_launch_attempted: bool = false

# --- Communication avec le serveur et lecture audio ---
const TTS_URL := "http://127.0.0.1:8123/tts"
const HEALTH_URL := "http://127.0.0.1:8123/health"
const HEALTH_RETRY_DELAY: float = 1.0
const TTS_RETRY_DELAY: float = 2.0  # délai avant de retenter une réplique après un échec

var http_tts := HTTPRequest.new()
var http_health := HTTPRequest.new()
var audio_player: AudioStreamPlayer
var is_ready := false
var busy := false
var pending_queue: Array[Dictionary] = []
var current_item: Dictionary = {}  # item en cours, gardé pour pouvoir le remettre en file en cas d'échec
var request_start_ms: int = 0

signal narrator_speech_started
signal narrator_speech_finished
signal narrator_server_ready


func _ready() -> void:
	add_child(http_tts)
	add_child(http_health)
	http_tts.timeout = 30.0  # évite un blocage indéfini si le serveur Pocket TTS se fige
	http_tts.request_completed.connect(on_tts_completed)
	audio_player = AudioStreamPlayer.new()
	add_child(audio_player)
	audio_player.finished.connect(on_playback_finished)
	check_server_ready()


func check_server_ready() -> void:
	http_health.request_completed.connect(_on_health_response, CONNECT_ONE_SHOT)
	http_health.request(HEALTH_URL)


func _on_health_response(_result: int, response_code: int, _headers: PackedStringArray, _body: PackedByteArray) -> void:
	print("NarratorTTS : health check -> result: ", _result, " code: ", response_code)
	if response_code == 200:
		is_ready = true
		narrator_server_ready.emit()
		process_queue_and_request()
		return
	if not server_launch_attempted:
		server_launch_attempted = true
		start_TTS()
	await get_tree().create_timer(HEALTH_RETRY_DELAY).timeout
	check_server_ready()


# Lance le serveur Pocket TTS comme sous-processus Python, en lui passant les deux échantillons de voix et le port.
func start_TTS() -> void:
	var python_path: String = ProjectSettings.globalize_path(python_executable_path)
	if not FileAccess.file_exists(python_path):
		push_error("NarratorTTS : python introuvable a '%s'." % python_path)
		return
	if not FileAccess.file_exists(VOICE_REFERENCE_SOURCE):
		push_error("NarratorTTS : échantillon de voix 1 introuvable a '%s'." % VOICE_REFERENCE_SOURCE)
		return
	if not FileAccess.file_exists(VOICE_REFERENCE_SOURCE_2):
		push_error("NarratorTTS : échantillon de voix 2 introuvable a '%s'." % VOICE_REFERENCE_SOURCE_2)
		return
	# On copie localement les fichiers utilisés par le script .py, sinon Python
	# (processus externe) ne pourrait pas les trouver une fois le jeu exporté.
	var local_script_path: String = OS.get_user_data_dir() + python_file_name
	if not copy_file_locally(SERVER_SCRIPT_SOURCE, local_script_path):
		return
	var local_voice_path: String = OS.get_user_data_dir() + voice_reference_file_name
	if not copy_file_locally(VOICE_REFERENCE_SOURCE, local_voice_path):
		return
	var local_voice_path_2: String = OS.get_user_data_dir() + voice_reference_file_name_2
	if not copy_file_locally(VOICE_REFERENCE_SOURCE_2, local_voice_path_2):
		return
	pid = OS.create_process(python_path, [local_script_path, local_voice_path, local_voice_path_2, PORT], false)
	if pid <= 0:
		push_error("NarratorTTS : echec du lancement du serveur Pocket TTS.")
	else:
		print("NarratorTTS : serveur Pocket TTS lance (PID %d)." % pid)


# Copie un fichier octet par octet (texte ou binaire) vers un chemin disque que Python peut ouvrir directement.
func copy_file_locally(source_path: String, dest_path: String) -> bool:
	var src := FileAccess.open(source_path, FileAccess.READ)
	if src == null:
		push_error("NarratorTTS : lecture impossible de %s (erreur %d)." % [source_path, FileAccess.get_open_error()])
		return false
	var content: PackedByteArray = src.get_buffer(src.get_length())
	src.close()
	var dst := FileAccess.open(dest_path, FileAccess.WRITE)
	if dst == null:
		push_error("NarratorTTS : écriture impossible dans %s (erreur %d)." % [dest_path, FileAccess.get_open_error()])
		return false
	dst.store_buffer(content)
	dst.close()
	return true


## --- File d'attente et génération audio ---
# Met le texte en file d'attente si le serveur n'est pas encore prêt.
# voice_id détermine quelle voix utiliser ("voice1" ou "voice2") ; à préciser
# explicitement à l'appel selon le message que l'on veut faire dire.
func speak(text: String, voice_id: String = "voice1", language_id: String = "fr") -> void:
	pending_queue.append({"text": text, "voice_id": voice_id, "language_id": language_id})
	if not is_ready:
		print("NarratorTTS : serveur pas encore prêt, message ", text, " mis en attente.")
	process_queue_and_request()


func process_queue_and_request() -> void:
	if not is_ready or busy or pending_queue.is_empty():
		return
	current_item = pending_queue.pop_front()
	busy = true
	var headers := ["Content-Type: application/json"]
	var body := JSON.stringify({
		"text": current_item["text"],
		"voice_id": current_item["voice_id"],
		"language_id": current_item["language_id"],
	})
	request_start_ms = Time.get_ticks_msec()
	http_tts.request(TTS_URL, headers, HTTPClient.METHOD_POST, body)


# Remet current_item en tête de file et retente après un court délai
func _fail_current_and_retry(reason: String) -> void:
	push_error("NarratorTTS : " + reason)
	pending_queue.push_front(current_item)
	busy = false
	await get_tree().create_timer(TTS_RETRY_DELAY).timeout
	process_queue_and_request()


func on_tts_completed(result: int, response_code: int, headers: PackedStringArray, body: PackedByteArray) -> void:
	if result != HTTPRequest.RESULT_SUCCESS:
		_fail_current_and_retry("échec réseau (result = %d). Le serveur Pocket TTS répond-il bien sur %s ?" % [result, TTS_URL])
		return
	var elapsed_ms := Time.get_ticks_msec() - request_start_ms
	print("L'IA a généré le .wav en %d ms" % elapsed_ms)
	if response_code != 200:
		_fail_current_and_retry("erreur lors de la génération (code %d)" % response_code)
		return
	var sample_rate := 24000
	for h in headers:
		if h.to_lower().begins_with("x-sample-rate:"):
			sample_rate = int(h.get_slice(":", 1).strip_edges())
	var stream := AudioStreamWAV.new()
	stream.data = body
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = sample_rate
	stream.stereo = false
	audio_player.stream = stream
	# On joue le fichier généré par l'IA ici
	audio_player.play()
	narrator_speech_started.emit()


func on_playback_finished() -> void:
	narrator_speech_finished.emit()
	busy = false
	process_queue_and_request()


func _notification(notif: int) -> void:
	if notif == NOTIFICATION_WM_CLOSE_REQUEST:
		if not keep_server_alive_after_quit:
			_kill_server()
		get_tree().quit()


func _kill_server() -> void:
	if pid > 0 and OS.is_process_running(pid):
		OS.kill(pid)
		print("NarratorTTS : serveur Pocket TTS arrêté (PID %d)." % pid)
