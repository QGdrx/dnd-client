#
# https://github.com/marcospb19/godot-enet-packet-server-example/blob/main/src/network.gd# 

extends Node3D

var localid:int
var mbloc=preload("res://assets/bloc02.obj")
var mcase=preload("res://assets/case00.obj")
var mpion=preload("res://assets/pion00.obj")
var map = preload("res://scenes/Game.tscn").instantiate()
var server = preload("res://scenes/server.tscn").instantiate()
var pl:Array
var peerTCP := StreamPeerTCP.new()


var serial: GdSerial
var are_we_connected: bool = false


# Called when the node enters the scene tree for the first time.
func _ready() -> void:
	localid=1
	pl=[null,null,null,null]
	#create_tile(0,4)
	# La connexion est déclenchée par le bouton Connect, pas au démarrage.
	# Cela permet aussi au bouton Server de démarrer Net dans ce processus.
	
	#var err = peerTCP.connect_to_host("127.0.0.1", 5000)
	#print("connect:", err)
	serial = GdSerial.new()
	
	var ports = serial.list_ports()
	print("Available ports: ", ports) # affiche les ports disponible
	
	# Configuration et connexion unique
	#serial.set_port("/dev/ttyACM0")  # Ajustez selon votre système
	#serial.set_baud_rate(9600)
	serial.set_port("COM7")
	print("Connecté sur COM6")
	serial.set_baud_rate(9600)
	serial.set_timeout(1000)
	serial.open()


# ---------- Setup server or client ----------
func setup_network_for_client():
	# Utilise le singleton Net partagé avec le jeu 2D. Ne crée pas un second
	# MultiplayerPeer ici, sinon il remplacerait la connexion utilisée par Net.
	if Net.mode != Net.Mode.SOLO:
		return
	var ip := "127.0.0.1" # Test sur le même PC ; remplacer par l’IP du serveur pour un test LAN.
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--ip="):
			ip = arg.get_slice("=", 1)
	var err := Net.join_server(ip, Net.DEFAULT_PORT)
	if err != OK:
		push_warning("Client : connexion réseau non démarrée (code %d). Le jeu pourra être lancé en solo." % err)
	
# ---------- Network signal callbacks ----------
func received_message_callback(serverid: int, packet: PackedByteArray):
	var msg=packet.get_string_from_utf8()
	print(
		"peer %d: received msg from peer %d: '%s'"
			% [localid, serverid, msg]
	)
	match msg[0]:
		'P':
			var id=int(msg[1])
			print (id)
			var d=int(msg[2])
			var u=int(msg[3])
			var vy=d*10+u
			print(vy)
			d=int(msg[4])
			u=int(msg[5])
			var vx=d*10+u
			print(vx)
			if (pl[id]==null):
				create_pion((vy-4)*2,(vx-4)*2,id)
			else:
				pl[id].position.z=(vy-4)*2
				pl[id].position.x=(vx-4)*2
				
		'M':
			var d=int(msg[1])
			var u=int(msg[2])
			var vy=d*10+u
			print(vy)
			d=int(msg[3])
			u=int(msg[4])
			var vx=d*10+u
			print(vx)
			var index=0
			for yy in range(vy):
				for xx in range(vx):
					d=int(msg[5+index*2])
					u=int(msg[6+index*2])
					var v=d*10+u
					print (yy," ",xx," ",v," ",index)
					match v:
						0:
							create_case((yy-4)*2,(xx-4)*2)
						1:
							create_tile((yy-4)*2,(xx-4)*2)
					index=index+1
					
func peer_connected_callback(connected_peer_id: int):
	print('peer %d: connected to peer %d' % [localid, connected_peer_id])


func create_tile(pz:int,px:int):
	var mi = MeshInstance3D.new()
	mi.position.x=px
	mi.position.y=0
	mi.position.z=pz
	mi.mesh=mbloc
	add_child(mi)
	
func create_case(pz:int,px:int):
	var mi = MeshInstance3D.new()
	mi.position.x=px
	mi.position.y=0
	mi.position.z=pz
	mi.mesh=mcase
	add_child(mi)

func create_pion(pz:int,px:int,v:int):
	var mi = MeshInstance3D.new()
	mi.position.x=px
	mi.position.y=0
	mi.position.z=pz
	mi.mesh=mpion
	add_child(mi)
	pl[v]=mi
	
func _on_button_connect_pressed() -> void:
	if Net.mode == Net.Mode.SOLO:
		setup_network_for_client()
	else:
		Net.send("hello", {"name": "legacy-client"})

func send_to_server(msg: String) -> void:
	# Les boutons de déplacement appartiennent à l'ancien prototype 3D ; ils
	# passent maintenant par Net et ne remplacent plus le peer ENet du jeu.
	Net.send_to_server("legacy_message", {"message": msg})

func _on_button_right_pressed() -> void:
	var msg = "m%d1" % localid
	send_to_server(msg)
	pass # Replace with function body.


func _on_button_down_pressed() -> void:
	var msg = "m%d2" % localid
	send_to_server(msg)
	pass # Replace with function body.


func _on_button_up_pressed() -> void:
	var msg = "m%d0" % localid
	send_to_server(msg)
	pass # Replace with function body.


func _on_button_left_pressed() -> void:
	var msg = "m%d3" % localid
	send_to_server(msg)
	pass # Replace with function body.


func _on_button_pressed() -> void:
	# Check si la connection est ouverte
	if serial.is_open():
		are_we_connected = true
		serial.writeline("1")   # envoie "on" + saut de ligne
		#serial.write_string("off") # Si tu ne veux PAS de saut de ligne, remplace par :
	else:
		print("Échec de la connexion D:")


func _on_button_pico_2w_off_pressed() -> void:
	serial.writeline("-")
	pass


func _on_button_pico_2w_clignote_pressed() -> void:
	#OS.execute("C:/Users/quent/AppData/Local/Microsoft/WindowsApps/python.exe",["C:/Users/quent/Documents/Travail/Stage5a/Pico 2w/Godot_communication/send_pico_clignote.py"])
	serial.writeline("+")
	pass


func _on_button_pico_2w_test_pressed() -> void:
	OS.create_process("C:/Users/quent/AppData/Local/Microsoft/WindowsApps/python.exe",["C:/Users/quent/Documents/Travail/Stage5a/Pico 2w/Godot_communication/TCPCommunication.py"],false)
	await get_tree().create_timer(0.8).timeout
	peerTCP.put_data("off\n".to_utf8_buffer())
	pass

func _process(_delta):
	#peerTCP.poll()
	# --- read from Python ---
	#if peerTCP.get_status() == StreamPeerTCP.STATUS_CONNECTED:
	#	if peerTCP.get_available_bytes() > 0:
	#		var msg = peerTCP.get_utf8_string(peerTCP.get_available_bytes())
	#		print(msg)
	if are_we_connected:
		monitor_serial()
	pass
	
func monitor_serial():
	# Vérifie si des données sont disponibles avant d'essayer de lire
	var bytes_count = serial.bytes_available()
	if bytes_count > 0:
		var data = serial.readline()
		if data != "":
			print("Monitor: ", data)
			# Traite vos données ici
	serial.clear_buffer()

func _exit_tree():
	# Nettoie les ressources à la fermeture
	if are_we_connected:
		serial.close()


func _on_button_getplayerhealth_pressed() -> void:
	print($player.HP)


func _on_button_change_scene_pressed() -> void:
	get_tree().root.add_child(map)
	get_tree().current_scene = map
	queue_free()


func _on_button_server_pressed() -> void:
	get_tree().root.add_child(server)
	get_tree().current_scene = server
	queue_free()
