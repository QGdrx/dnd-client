extends Node
## Autoload : NarratorTTS
"""
Ce fichier gère la voix du narrateur. La voix est fabriquée par loadTTS_pocket.py, lancé en parallèle du jeu.
Ici, on :
  1. lance ce programme et vérifie qu'il est prêt,
  2. lui envoie le texte à dire,
  3. joue l'audio qu'il renvoie au fur et à mesure qu'il arrive, sans attendre que toute la phrase soit générée

Parcours d'une phrase :
  speak() -> file d'attente -> process_queue_and_request() envoie la demande
     _process(), appelée à chaque image du jeu, fait avancer deux choses :
     poll_http()  : reçoit l'audio
     feed_audio() : le joue
     finish_line() termine la phrase et passe à la suivante.
"""
# 1) RÉGLAGES
# --- Programme Python ---
@export var python_executable_path: String = "C:/Users/quent/AppData/Local/Programs/Python/Python312/python.exe"
var python_file_name: String = "/loadTTS_pocket.py"
var voice_reference_file_name: String = "/voice_reference_fr_15s.wav"
var voice_reference_file_name_2: String = "/voice_reference_fr_15s_2.wav"
const SERVER_SCRIPT_SOURCE := "res://narrator/loadTTS_pocket.py"
const VOICE_REFERENCE_SOURCE := "res://narrator/voice_reference_fr_15s.wav"
const VOICE_REFERENCE_SOURCE_2 := "res://narrator/voice_reference_fr_15s_2.wav"

# true : le programme Python continue de tourner après la fermeture du jeu, false : il est arrêté avec le jeu
# Quand on modifie loadTTS_pocket.py, mettre false, sinon l'ancienne version reste active.
@export var keep_server_alive_after_quit: bool = true

# --- Adresse du programme Python ---
const TTS_HOST := "127.0.0.1"
const TTS_PORT_NUMBER := 8124
const STREAM_PATH := "/tts_stream"  # la fonction du serveur qui renvoie l'audio par morceaux
const HEALTH_RETRY_DELAY: float = 1.0  # secondes entre deux vérifications du serveur
const TTS_RETRY_DELAY: float = 1.0     # secondes avant de réessayer une phrase qui a échoué

# --- Lecture des données ---
const PREBUFFER_S: float = 0.25         # secondes d'audio à avoir reçu dans le tampons suivant avant de commencer à jouer
const GENERATOR_BUFFER_S: float = 1.0  # taille du tampon du lecteur audio, en secondes
const DRAIN_GRACE_MS: int = 100        # attente à la fin pour ne pas couper les derniers sons
const MAX_CHUNK_READS_PER_FRAME: int = 8
const STREAM_STALL_TIMEOUT_S: float = 30.0  # abandon si plus rien n'arrive pendant ce temps

# Étapes de la connexion avec le programme Python (voir poll_http)
enum StreamState {
	IDLE,      
	CONNECTING,  
	WAITING_RESPONSE,
	STREAMING
}

# 2) VARIABLES
# --- Variables générales ---
var pid: int = -1
var server_launch_attempted: bool = false  # pour ne lancer Python qu'une fois
var http_health := HTTPRequest.new()       # sert à demander "le serveur est-il prêt ?"
var narrator_audio_player: AudioStreamPlayer
var is_ready := false
var busy := false
var pending_queue: Array[Dictionary] = []  # phrases en attente
var current_item: Dictionary = {}          # phrase en cours
var request_start_ms: int = 0              # heure à laquelle la phrase en cours a été demandée

# --- Connexion ---
var http_client := HTTPClient.new()
var stream_state: StreamState = StreamState.IDLE
var stream_sample_rate: int = 24000    # frames audio par seconde
var last_activity_ms: int = 0          # dernière réception de données (pour détecter un blocage)
var stream_chunks: int = 0             # nombre de morceaux reçus
var stream_http_done: bool = false

# --- Audio ---
var stream_leftover: PackedByteArray = PackedByteArray()        # octet à recoller au morceau suivant
var stream_pending: PackedVector2Array = PackedVector2Array()   # le tampon de frames audio reçues, pas encore envoyées au lecteur
var stream_pending_offset: int = 0                              # nombre de frames de stream_pending déjà envoyées
var stream_frames_total: int = 0                                # total de frames reçues (donne la durée)
var stream_playback_started: bool = false
var generator_playback: AudioStreamGeneratorPlayback = null  # tampon : sert à envoyer des frames au lecteur
var generator_capacity: int = 0                              # taille totale du tampon du lecteur, en frames
var drained_at_ms: int = 0                                   # heure à laquelle le tampon est devenu vide

# --- Mesures pour les prints ---
var stream_first_chunk_ms: int = 0
var stream_end_ms: int = 0
var stream_audio_s: float = 0.0
var first_sound_total_ms: int = 0
var playback_start_ms: int = 0
var peak_pending_frames: int = 0
var skips_already_recorded: bool = false
var stream_skips: int = 0   # nombre de "trous" dans le son

# --- Signaux ---
signal narrator_speech_started
signal narrator_speech_finished
signal narrator_server_ready


# 3) DÉMARRAGE ET PROGRAMME PYTHON
func _ready() -> void:
	if OS.get_cmdline_user_args().has("--no-narrator"):
		return
	process_mode = Node.PROCESS_MODE_ALWAYS  # obligatoire pour que le narrateur continue de parler même si le jeu est en pause
	add_child(http_health)
	narrator_audio_player = AudioStreamPlayer.new()
	add_child(narrator_audio_player)
	set_process(false)  # pour que _process() ne tourne que pendant une phrase
	check_server_ready()


# Demande au serveur s'il est prêt. La réponse arrive dans _on_health_response
func check_server_ready() -> void:
	var health_url := "http://%s:%d/health" % [TTS_HOST, TTS_PORT_NUMBER]
	http_health.request_completed.connect(on_health_response, CONNECT_ONE_SHOT)
	http_health.request(health_url)


func on_health_response(_result: int, response_code: int, _headers: PackedStringArray, _body: PackedByteArray) -> void:
	print("[narrator_TTS.g] [on_health_response()] : health check -> result: ", _result, " code: ", response_code)
	if response_code == 200:
		is_ready = true
		narrator_server_ready.emit()
		queue_warm_up()
		process_queue_and_request()
		return
	# Pas de réponse : on essaye de lancer le serveur puis on revérifie
	if not server_launch_attempted:
		server_launch_attempted = true
		start_TTS()
	await get_tree().create_timer(HEALTH_RETRY_DELAY).timeout
	check_server_ready()


# Lance loadTTS_pocket.py avec 2 voix et le port
func start_TTS() -> void:
	var python_path: String = ProjectSettings.globalize_path(python_executable_path)
	if not FileAccess.file_exists(python_path):
		push_error("[narrator_TTS.gd] [start_TTS()] : python introuvable a '%s'." % python_path)
		return
	if not FileAccess.file_exists(VOICE_REFERENCE_SOURCE):
		push_error("[narrator_TTS.gd] [start_TTS()] : échantillon de voix 1 introuvable a '%s'." % VOICE_REFERENCE_SOURCE)
		return
	if not FileAccess.file_exists(VOICE_REFERENCE_SOURCE_2):
		push_error("[narrator_TTS.gd] [start_TTS()] : échantillon de voix 2 introuvable a '%s'." % VOICE_REFERENCE_SOURCE_2)
		return
	# Python ne peut pas lire les fichiers res:// car ils sont interne à Godot, je les copie dans un dossier de l'ordinateur pour qu'il puisse les lire
	var local_script_path: String = OS.get_user_data_dir() + python_file_name
	if not copy_file_locally(SERVER_SCRIPT_SOURCE, local_script_path):
		return
	var local_voice_path: String = OS.get_user_data_dir() + voice_reference_file_name
	if not copy_file_locally(VOICE_REFERENCE_SOURCE, local_voice_path):
		return
	var local_voice_path_2: String = OS.get_user_data_dir() + voice_reference_file_name_2
	if not copy_file_locally(VOICE_REFERENCE_SOURCE_2, local_voice_path_2):
		return
	pid = OS.create_process(python_path, [local_script_path, local_voice_path, local_voice_path_2, str(TTS_PORT_NUMBER)], false)
	if pid <= 0:
		push_error("[narrator_TTS.gd] [start_TTS()] : echec du lancement du serveur Pocket TTS.")
	else:
		print("[narrator_TTS.gd] [start_TTS()] : serveur Pocket TTS lance (PID %d)." % pid)


# Copie un fichier octet par octet
func copy_file_locally(source_path: String, dest_path: String) -> bool:
	var src := FileAccess.open(source_path, FileAccess.READ)
	if src == null:
		push_error("[narrator_TTS.gd] [copy_file_locally()] : lecture impossible de %s (erreur %d)." % [source_path, FileAccess.get_open_error()])
		return false
	var content: PackedByteArray = src.get_buffer(src.get_length())
	src.close()
	var dst := FileAccess.open(dest_path, FileAccess.WRITE)
	if dst == null:
		push_error("[narrator_TTS.gd] [copy_file_locally()] : écriture impossible dans %s (erreur %d)." % [dest_path, FileAccess.get_open_error()])
		return false
	dst.store_buffer(content)
	dst.close()
	return true


# 4) FILE D'ATTENTE
# C'est la fonction que les autres scripts appellent pour faire parler le narrateur
#   voice_id     : "voice1" ou "voice2"
#   _language_id : inutilisé pour l'instant, gardé pour ne pas casser les anciens appels
#   timing       : mesures envoyées par NarratorLLM (pour calculer "évènement -> son")
func speak(text: String, voice_id: String = "voice2", _language_id: String = "fr", timing: Dictionary = {}) -> void:
	if Net.mode == Net.Mode.CLIENT:
		print("[Narrateur multi] Lecture locale refusée : l'audio doit venir du serveur.")
		return
	pending_queue.append({"text": text, "voice_id": voice_id, "timing": timing, "queued_ms": Time.get_ticks_msec()})
	if not is_ready:
		print("[narrator_TTS.gd] [speak()] : serveur pas encore prêt, message ", text, " mis en attente.")
	process_queue_and_request()


# Génère une courte phrase par voix mais jamais jouée afin de préchauffer le modèle
func queue_warm_up() -> void:
	for voice in ["voice1", "voice2"]:
		pending_queue.push_front({
			"text": "Prêt.", "voice_id": voice,
			"timing": {}, "queued_ms": Time.get_ticks_msec(), "warmup": true,
		})


func is_warmup() -> bool:
	return current_item.get("warmup", false)


# Prend la prochaine phrase de la file et envoie la demande au serveur.
# Ne fait rien si une phrase est déjà en cours (finish_line() la rappellera à la fin de la voiceline actuelle)
func process_queue_and_request() -> void:
	if not is_ready or busy or pending_queue.is_empty():
		return
	current_item = pending_queue.pop_front()
	busy = true
	request_start_ms = Time.get_ticks_msec()
	current_item["tts_queue_ms"] = request_start_ms - current_item["queued_ms"]
	reset_stream_state()
	print("[narrator_TTS.gd] [process_queue_and_request()] %s : %d caractères (attente file %d ms)" % [
		"warm-up" if is_warmup() else "ligne", String(current_item["text"]).length(), current_item["tts_queue_ms"]])
	# Nouvelle connexion à chaque phrase 
	http_client = HTTPClient.new()
	var err := http_client.connect_to_host(TTS_HOST, TTS_PORT_NUMBER)
	if err != OK:
		stream_failed("connect_to_host a échoué (code %d)" % err)
		return
	stream_state = StreamState.CONNECTING
	last_activity_ms = request_start_ms
	set_process(true)  # _process fait avancer la phrase à chaque frame


# Remet à zéro les variables de la phrase en cours.
func reset_stream_state() -> void:
	stream_state = StreamState.IDLE
	stream_sample_rate = 24000
	stream_leftover = PackedByteArray()
	stream_pending = PackedVector2Array()
	stream_pending_offset = 0
	stream_chunks = 0
	stream_frames_total = 0
	stream_http_done = false
	stream_playback_started = false
	generator_playback = null
	generator_capacity = 0
	drained_at_ms = 0
	skips_already_recorded = false
	stream_skips = 0
	peak_pending_frames = 0
	stream_first_chunk_ms = 0
	stream_end_ms = 0
	stream_audio_s = 0.0
	first_sound_total_ms = 0
	playback_start_ms = 0


# Nombre de frames reçues mais pas encore envoyées au lecteur audio.
func pending_frame_count() -> int:
	return stream_pending.size() - stream_pending_offset


# 5) RÉCEPTION DE L'AUDIO
# Appelée à chaque image du jeu pendant une phrase.
func _process(_delta: float) -> void:
	if not busy:
		return
	if stream_state != StreamState.IDLE:
		if Time.get_ticks_msec() - last_activity_ms > STREAM_STALL_TIMEOUT_S * 1000.0:
			stream_failed("aucune donnée reçue depuis %d s" % int(STREAM_STALL_TIMEOUT_S))
			return
		poll_http()
	if busy:  # poll_http a pu arrêter la phrase en cas d'erreur
		feed_audio()


# Fait avancer la conversation avec le serveur. L'action dépend de l'étape (stream_state) :
#   CONNECTING       : connexion établie -> on envoie la demande
#   WAITING_RESPONSE : le serveur répond -> on lit son en-tête
#   STREAMING        : on lit les morceaux d'audio qui arrivent
func poll_http() -> void:
	var err := http_client.poll()
	if err != OK:
		stream_failed("poll() a échoué (code %d)" % err)
		return
	var status := http_client.get_status()
	match stream_state:
		StreamState.CONNECTING:
			if status == HTTPClient.STATUS_CONNECTED:
				print("[narrator_TTS.gd] [pool_http()] connecté en %d ms, envoi de la requête" % (Time.get_ticks_msec() - request_start_ms))
				var headers := PackedStringArray(["Content-Type: application/json"])
				var body := JSON.stringify({"text": current_item["text"], "voice_id": current_item["voice_id"]})
				var req_err := http_client.request(HTTPClient.METHOD_POST, STREAM_PATH, headers, body)
				if req_err != OK:
					stream_failed("request() a échoué (code %d)" % req_err)
					return
				stream_state = StreamState.WAITING_RESPONSE
				last_activity_ms = Time.get_ticks_msec()
			elif status_is_error(status):
				stream_failed("connexion impossible (statut HTTPClient %d). Le serveur Pocket TTS tourne-t-il ?" % status)
		StreamState.WAITING_RESPONSE:
			if status == HTTPClient.STATUS_BODY:  # le serveur a répondu, l'audio va arriver
				on_response_headers()
			elif status == HTTPClient.STATUS_CONNECTED or status == HTTPClient.STATUS_DISCONNECTED or status_is_error(status):
				stream_failed("réponse sans contenu (statut HTTPClient %d)" % status)
		StreamState.STREAMING:
			if status == HTTPClient.STATUS_BODY:
				for _i in range(MAX_CHUNK_READS_PER_FRAME):
					var chunk := http_client.read_response_body_chunk()
					if chunk.is_empty():
						break  # rien de disponible pour l'instant
					on_audio_chunk(chunk)
			elif status == HTTPClient.STATUS_CONNECTED or status == HTTPClient.STATUS_DISCONNECTED:
				# Le serveur n'envoie plus rien la phrase est doncentièrement reçue
				if stream_chunks == 0:
					stream_failed("connexion fermée avant le premier morceau")
				else:
					on_http_finished()
			elif status_is_error(status):
				stream_failed("erreur réseau pendant le flux (statut HTTPClient %d)" % status)


func status_is_error(status: int) -> bool:
	var error_statuses := [HTTPClient.STATUS_CANT_CONNECT, HTTPClient.STATUS_CANT_RESOLVE, HTTPClient.STATUS_CONNECTION_ERROR, HTTPClient.STATUS_TLS_HANDSHAKE_ERROR]
	return status in error_statuses


# Le serveur a répondu, l'en-tête indique si tout va bien (code 200) et la fréquence de l'audio.
func on_response_headers() -> void:
	var headers_ms := Time.get_ticks_msec() - request_start_ms
	last_activity_ms = Time.get_ticks_msec()
	var code := http_client.get_response_code()
	if code != 200:
		stream_failed("code HTTP %d" % code)
		return
	var headers := http_client.get_response_headers_as_dictionary()
	for key in headers:
		if String(key).to_lower() == "x-sample-rate":
			stream_sample_rate = int(headers[key])
	stream_state = StreamState.STREAMING
	print("[narrator_TTS.gd] [on_response_headers()] en-têtes reçus après %d ms (code %d, %d Hz)" % [headers_ms, code, stream_sample_rate])
	m_broadcast_audio_start()


# Un morceau d'audio vient d'arriver sous forme d'octets, on le convertit en frames audio et on l'ajoute à stream_pending
func on_audio_chunk(chunk: PackedByteArray) -> void:
	last_activity_ms = Time.get_ticks_msec()
	stream_chunks += 1
	if stream_chunks == 1:
		stream_first_chunk_ms = last_activity_ms - request_start_ms
		print("[narrator_TTS.gd] [on_audio_chunk()] premier morceau reçu après %d ms (%d octets)" % [stream_first_chunk_ms, chunk.size()])

	# Un échantillon fait 2 octets, mais un morceau peut s'arrêter au milieu d'un
	# échantillon. L'octet en trop est gardé dans stream_leftover pour le morceau suivant.
	var data := stream_leftover + chunk
	var usable_data := data.size() - (data.size() % 2)  # plus grand nombre pair d'octets
	stream_leftover = data.slice(usable_data)
	if usable_data == 0:
		return

	var frame_count := int(usable_data / 2.0)
	stream_frames_total += frame_count
	if is_warmup():
		return
	m_broadcast_audio_bytes(data.slice(0, usable_data))

	# Chaque paire d'octets est un entier entre -32768 et 32767
	# Godot attend un nombre entre -1 et 1 donc on divise par 32768. La voix est mono donc on met la même valeur à gauche et à droite
	var frames := PackedVector2Array()
	frames.resize(frame_count)
	for i in frame_count:
		var s: float = data.decode_s16(i * 2) / 32768.0
		frames[i] = Vector2(s, s)
	stream_pending.append_array(frames)
	peak_pending_frames = maxi(peak_pending_frames, pending_frame_count())


# Le serveur a fini d'envoyer la phrase
func on_http_finished() -> void:
	stream_http_done = true
	stream_state = StreamState.IDLE
	http_client.close()
	stream_end_ms = Time.get_ticks_msec() - request_start_ms
	stream_audio_s = float(stream_frames_total) / float(stream_sample_rate)
	var realtime_factor: float = float(stream_end_ms) / 1000.0 / stream_audio_s if stream_audio_s > 0.0 else 0.0
	m_broadcast_audio_end()
	if is_warmup():
		print("[narrator_TTS.gd] [on_http_finished()] %s prête : premier morceau %d ms, flux complet %d ms" % [
			current_item["voice_id"], stream_first_chunk_ms, stream_end_ms])
		finish_line()
		return
	print("[narrator_TTS.gd] [on_http_finished()] flux terminé après %d ms : %d morceaux, %.2f s d'audio, génération = %.2fx la durée de l'audio" % [
		stream_end_ms, stream_chunks, stream_audio_s, realtime_factor])
	if not stream_playback_started and pending_frame_count() == 0:
		push_error("NarratorTTS : le serveur n'a renvoyé aucun audio.")
		finish_line()


# 6) LECTURE DE L'AUDIO
# Crée le lecteur audio et commence à jouer.
func start_playback() -> void:
	var generator := AudioStreamGenerator.new()  # un flux audio qu'on remplit nous-mêmes
	generator.mix_rate = stream_sample_rate
	generator.buffer_length = GENERATOR_BUFFER_S
	narrator_audio_player.stream = generator
	narrator_audio_player.play()
	generator_playback = narrator_audio_player.get_stream_playback() as AudioStreamGeneratorPlayback
	if generator_playback == null:
		push_error("[narrator_TTS.gd] [start_playback()] : impossible d'obtenir le lecteur du générateur audio.")
		finish_line()
		return
	# Le tampon est vide à cet instant : sa place libre est donc sa taille totale
	# On la note pour reconnaître plus tard quand il est de nouveau vide
	generator_capacity = generator_playback.get_frames_available()
	stream_playback_started = true
	playback_start_ms = Time.get_ticks_msec()
	# Temps entre l'évènement du jeu et le premier son
	var t: Dictionary = current_item.get("timing", {})
	var event_ms: int = int(t.get("event_ms", current_item["queued_ms"]))
	first_sound_total_ms = playback_start_ms - event_ms
	print("[narrator_TTS.gd] [start_playback()] lecture démarrée %d ms après la requête (%.2f s d'audio déjà reçus, tampon du lecteur : %d frames)" % [
		playback_start_ms - request_start_ms, float(pending_frame_count()) / float(stream_sample_rate), generator_capacity])
	print("[narrator_TTS.gd] [start_playback()] évènement -> début du son : %d ms" % first_sound_total_ms)
	narrator_speech_started.emit()


# Appelée à chaque frame : envoie l'audio reçu au lecteur, puis regarde si la phrase est finie
func feed_audio() -> void:
	if is_warmup():
		return

	var pending_frames := pending_frame_count()

	# A) Démarrer la lecture
	# On attend d'avoir un peu d'avance avec PREBUFFER_S car si le morceau suivant arrivait en retard, le tampon se viderait et le son serait haché
	# Si tout est déjà arrivé, on démarre immédiatement
	if not stream_playback_started:
		var prebuffer_frames := int(PREBUFFER_S * stream_sample_rate)
		if pending_frames >= prebuffer_frames or (stream_http_done and pending_frames > 0):
			start_playback()
			if not busy or generator_playback == null:
				return  # le démarrage a échoué
		else:
			return  # pas encore assez d'avance, on attend

	# B) On envoye au lecteur autant de frames que son tampon peut en accepter.
	var available := generator_playback.get_frames_available()
	var to_push := mini(available, pending_frames)
	if to_push > 0:
		generator_playback.push_buffer(stream_pending.slice(stream_pending_offset, stream_pending_offset + to_push))
		stream_pending_offset += to_push
		if stream_pending_offset >= stream_pending.size():
			stream_pending = PackedVector2Array()
			stream_pending_offset = 0

	# C) La phrase est finie quand le serveur a tout envoyé, que tout a été transmis au lecteur
	# et que le tampon du lecteur est vide
	if stream_http_done and pending_frame_count() == 0:
		if not skips_already_recorded:
			# On relève les "trous" dans le son une fois le tampon vide, sinon le silence final serait compté à tort
			stream_skips = generator_playback.get_skips()
			skips_already_recorded = true
		if generator_playback.get_frames_available() >= generator_capacity:
			# Tampon vide : on attend un court instant que les derniers sons sortent.
			if drained_at_ms == 0:
				drained_at_ms = Time.get_ticks_msec()
			elif Time.get_ticks_msec() - drained_at_ms >= DRAIN_GRACE_MS:
				finish_line()
		else:
			drained_at_ms = 0


# 7) FIN DE PHRASE ET PANNES
# La phrase est terminée (ou abandonnée) : on range tout et on passe à la suivante.
func finish_line() -> void:
	set_process(false)
	stream_state = StreamState.IDLE
	http_client.close()
	if not is_warmup():
		narrator_audio_player.stop()
		print("[narrator_TTS.gd] [finish_line()] lecture terminée : %d ms de lecture, %d coupure(s) du tampon, pic de %.2f s d'audio en attente" % [
			Time.get_ticks_msec() - playback_start_ms, stream_skips, float(peak_pending_frames) / float(stream_sample_rate)])
		narrator_speech_finished.emit()
	generator_playback = null
	busy = false
	process_queue_and_request()


# S'il y a une erreur
func stream_failed(reason: String) -> void:
	stream_state = StreamState.IDLE
	http_client.close()
	if stream_playback_started:
		# La phrase est déjà en cours de lecture donc on joue ce qui est déjà reçu plutôt que de la recommencer
		push_error("[narrator_TTS.gd] [stream_failed()] : flux interrompu pendant la lecture (%s)" % reason)
		stream_http_done = true
		return
	set_process(false)
	generator_playback = null
	fail_current_and_retry("streaming TTS : " + reason)


# Remet la phrase en tête de la file et réessaie après TTS_RETRY_DELAY.
# Un préchauffage raté est simplement abandonné
func fail_current_and_retry(reason: String) -> void:
	push_error("[narrator_TTS.gd] [fail_current_and_retry()] : " + reason)
	if not is_warmup():
		pending_queue.push_front(current_item)
	busy = false
	is_ready = false
	server_launch_attempted = false  # autorise on_health_response() à relancer Python s'il est mort
	await get_tree().create_timer(TTS_RETRY_DELAY).timeout
	check_server_ready()


# 8) FERMETURE DU JEU
func _notification(notif: int) -> void:
	if notif == NOTIFICATION_WM_CLOSE_REQUEST:
		if not keep_server_alive_after_quit:
			kill_server()
		get_tree().quit()


func kill_server() -> void:
	if pid > 0 and OS.is_process_running(pid):
		OS.kill(pid)
		print("[narrator_TTS.gd] [kill_server()] : serveur Pocket TTS arrêté (PID %d)." % pid)


# Ajouté pour le multijoueur
var m_multiplayer_server_enabled: bool = false
var m_multiplayer_client_enabled: bool = false

var m_audio_stream_id: int = 0
var m_remote_stream_id: int = -1
var m_remote_sample_rate: int = 24000
var m_remote_audio_data: PackedByteArray = PackedByteArray()


func m_setup_multiplayer_server() -> void:
	if Net.mode != Net.Mode.SERVER:
		return
	m_multiplayer_server_enabled = true
	print("[Narrateur TTS multi] Le serveur diffusera l'audio généré.")

# Ajouté pour le multijoueur
func m_setup_multiplayer_client() -> void:
	if Net.mode != Net.Mode.CLIENT:
		return
	if m_multiplayer_client_enabled:
		return
	m_multiplayer_client_enabled = true
	if not is_instance_valid(narrator_audio_player):
		narrator_audio_player = AudioStreamPlayer.new()
		narrator_audio_player.name = "NarratorAudioPlayer"
		add_child(narrator_audio_player)
	if not Net.message_received.is_connected(m_on_network_message):
		Net.message_received.connect(m_on_network_message)
	print("[Narrateur TTS multi] Client prêt à recevoir l'audio.")

# Ajouté pour le multijoueur
func m_broadcast_audio_start() -> void:
	if Net.mode != Net.Mode.SERVER:
		return
	if not m_multiplayer_server_enabled or is_warmup():
		return
	m_audio_stream_id += 1
	Net.send("narrator_audio_start", { "id": m_audio_stream_id, "sample_rate": stream_sample_rate})


# Ajouté pour le multijoueur
func m_broadcast_audio_bytes(bytes: PackedByteArray) -> void:
	if Net.mode != Net.Mode.SERVER:
		return
	if not m_multiplayer_server_enabled or is_warmup():
		return
	const CHUNK_SIZE: int = 8192
	for offset in range(0, bytes.size(), CHUNK_SIZE):
		var end_offset: int = mini(offset + CHUNK_SIZE, bytes.size())
		var chunk: PackedByteArray = bytes.slice(offset, end_offset)
		Net.send("narrator_audio_chunk", { "id": m_audio_stream_id, "bytes": chunk})


# Ajouté pour le multijoueur
func m_broadcast_audio_end() -> void:
	if Net.mode != Net.Mode.SERVER:
		return
	if not m_multiplayer_server_enabled or is_warmup():
		return
	Net.send("narrator_audio_end", { "id": m_audio_stream_id})


# Ajouté pour le multijoueur
func m_on_network_message(message_type: String, data: Variant, _sender_id: int) -> void:
	if Net.mode != Net.Mode.CLIENT:
		return
	if not m_multiplayer_client_enabled:
		return
	if not data is Dictionary:
		return
	match message_type:
		"narrator_audio_start":
			m_remote_stream_id = int(data.get("id", -1))
			m_remote_sample_rate = int(data.get("sample_rate", 24000))
			m_remote_audio_data = PackedByteArray()
			if is_instance_valid(narrator_audio_player):
				narrator_audio_player.stop()
		"narrator_audio_chunk":
			if int(data.get("id", -1)) != m_remote_stream_id:
				return
			var chunk: Variant = data.get("bytes", PackedByteArray())
			if chunk is PackedByteArray:
				m_remote_audio_data.append_array(chunk)
		"narrator_audio_end":
			if int(data.get("id", -1)) != m_remote_stream_id:
				return
			m_play_received_audio()


# Ajouté pour le multijoueur
func m_play_received_audio() -> void:
	if m_remote_audio_data.is_empty():
		return
	if not is_instance_valid(narrator_audio_player):
		return
	var audio := AudioStreamWAV.new()
	audio.format = AudioStreamWAV.FORMAT_16_BITS
	audio.mix_rate = m_remote_sample_rate
	audio.stereo = false
	audio.data = m_remote_audio_data
	narrator_audio_player.stream = audio
	narrator_audio_player.play()
	m_remote_audio_data = PackedByteArray()
