extends Node3D

var map = preload("res://scenes/Game.tscn").instantiate()
var server = preload("res://scenes/server.tscn").instantiate()
# Variables Pico 2 W
var serial: GdSerial
var serial_connected: bool = false


#func _ready() -> void:
	# Initialisation Pico 2 W
	#serial = GdSerial.new()
	
	#var ports = serial.list_ports()
	#print("Available ports: ", ports) # affiche les ports disponibles
	# Configuration et connexion unique (à changer selon le système)
	#serial.set_port("COM7")
	#serial.set_baud_rate(9600)
	#serial.set_timeout(1000)
	#serial.open()


func _process(_delta):
	# Surveillance Pico 2 W
	# if serial_connected:
	# 	monitor_serial()
	pass


func _exit_tree():
	if serial_connected:
		serial.close()
	pass


func setup_network_for_client():
	# Code prévu pour héberger le serveur et les clients sur une même machine
	# Il faut remplacer par l’IP du serveur pour un test LAN
	var ip := "127.0.0.1"
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--ip="):
			ip = arg.get_slice("=", 1)
	var err := Net.join_server(ip, Net.DEFAULT_PORT)
	if err != OK:
		push_warning("Client : connexion réseau non démarrée (code %d)" % err)


# À décommenter pour réactiver la lecture série de la Pico2W
# func monitor_serial():
# 	# Vérifie si des données sont disponibles avant d'essayer de lire
# 	var bytes_count = serial.bytes_available()
# 	if bytes_count > 0:
# 		var data = serial.readline()
# 		if data != "":
# 			print("Monitor: ", data)
# 			# Traite les données ici
# 	serial.clear_buffer()


func _on_button_change_scene_pressed() -> void:
	get_tree().root.add_child(map)
	get_tree().current_scene = map
	queue_free()


func _on_button_connect_pressed() -> void:
	if Net.mode == Net.Mode.SOLO:
		setup_network_for_client()
	else:
		Net.send("hello", {"name": "legacy-client"})
	_on_button_change_scene_pressed()


func _on_button_server_pressed() -> void:
	get_tree().root.add_child(server)
	get_tree().current_scene = server
	queue_free()
