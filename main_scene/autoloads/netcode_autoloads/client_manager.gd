extends Node

# Lobby Server

var client_manager_to_lobby_server_tcp: StreamPeerTCP
var is_registered_with_lobby_server_tcp: bool = false
var can_poll_lobby_tcp: bool = false
var lobby_server_tcp_data_buffer: PackedByteArray = PackedByteArray()

# Relay Server

var is_connected_to_relay: bool = false

var client_manager_to_relay_server_tcp: StreamPeerTCP
var is_registered_with_relay_server_tcp: bool = false
var can_poll_relay_tcp: bool = false
var relay_server_tcp_data_buffer: PackedByteArray = PackedByteArray()

var client_manager_to_relay_server_udp: PacketPeerUDP
var is_registered_with_relay_udp: bool = false
var can_poll_relay_udp: bool = false
const UDP_REGISTRATION_RETRY_DELAY: float = 0.25

var client_manager_to_relay_server_ordered_udp: PacketPeerUDP
var is_registered_with_relay_ordered_udp: bool = false
var can_poll_relay_ordered_udp: bool = false
var current_ordered_packet_sequence_number: int = 0
const ORDERED_UDP_REGISTRATION_RETRY_DELAY: float = 0.25

# Lobby

var received_active_lobbies: Array[Dictionary] = []
var is_in_lobby: bool = false
var is_host: bool = false
var client_ids_in_lobby: Array

# Client

var client_id: int = 0
var client_player_node: Node = null

# Host

const MAX_PING_TRANSIT_TIME: float = 1_000
const MAX_PING_HISTORY: int = 30

# Game

var players: Array[Dictionary]
var projectiles: Array[Node]

const MOVEMENT_INTERPOLATION_RATE: float = 0.50




func _ready() -> void:
	
	if OS.has_feature(FeatureManager.DEDICATED_SERVER): 
		queue_free()
	else: 
		UiManager.load_ui_element("main_menu")

func _process(delta: float) -> void:
	
	poll_client_to_lobby_server_tcp()
	decode_lobby_server_tcp_stream()
	
	poll_client_to_relay_server_tcp()
	decode_relay_server_tcp_stream()
	
	poll_client_to_relay_server_udp()
	
	poll_client_to_relay_server_ordered_udp(delta)
	
	if Input.is_action_just_pressed("ui_cancel"):
		
		#pass
		
		MouseManager.toggle_mouse()

func _physics_process(delta: float) -> void:
	
	if is_host == true \
	and is_connected_to_relay == true:
		host_process(delta)
	
	if is_host == false \
	and is_connected_to_relay == true:
		client_process()

func host_process(_delta: float) -> void:
	
	if is_host == false: 
		
		push_warning("This is a peer instance, not the host")
		
		return
	
	if is_connected_to_relay == false: 
		
		push_error("Client is not connected to a relay server.")
		
		breakpoint
		
		return
	
	host_get_new_player_state()
	
	host_ping_peers_for_latency()
	
	erase_old_pings()

func client_process() -> void:
	
	if is_host == true: 
		
		push_warning("This is a host instance, not a peer")
		
		return
	
	if is_connected_to_relay == false: 
		
		push_error("Client is not connected to a relay server.")
		
		breakpoint
		
		return
	
	if client_player_node != null:
		
		send_player_rotation_to_host()
		
		send_movement_input_and_position_to_host()
		
		send_all_button_input_to_host()
	
	#send_untrusted_player_position_to_host()




func create_client_and_connect_to_lobby_server_tcp() -> void:
	
	if OS.has_feature("dedicated_server"): return
	
	if is_registered_with_lobby_server_tcp == true: return
	
	can_poll_lobby_tcp = true
	
	client_manager_to_lobby_server_tcp = StreamPeerTCP.new()
	client_manager_to_lobby_server_tcp.connect_to_host(
		EndpointManager.LOBBY_MANAGER_IPV4, 
		EndpointManager.LOBBY_MANAGER_TCP_PORT)
	
	print("Client Created and Connected to Lobby Server TCP")

func poll_client_to_lobby_server_tcp() -> void:
	
	if can_poll_lobby_tcp == false: return
	
	# Poll Lobby Manager TCP
	client_manager_to_lobby_server_tcp.poll()
	
	var lobby_server_bytes: Variant = client_manager_to_lobby_server_tcp.get_available_bytes()
	
	if lobby_server_bytes > 0:
		
		var data: Variant = client_manager_to_lobby_server_tcp.get_data(
		lobby_server_bytes)[1]
		
		lobby_server_tcp_data_buffer.append_array(data)
		
		#print(data)

func decode_lobby_server_tcp_stream() -> void:
	
	if lobby_server_tcp_data_buffer.is_empty(): return
	
	while lobby_server_tcp_data_buffer.size() >= 4:
		
		var data_size: int = lobby_server_tcp_data_buffer.decode_u32(0)
		
		if lobby_server_tcp_data_buffer.size() < 4 + data_size:
			break
		
		var data: PackedByteArray = lobby_server_tcp_data_buffer.slice(4, 4 + data_size)
		var packet: Variant = JSON.parse_string(data.get_string_from_utf8())
		
		lobby_server_tcp_data_buffer = lobby_server_tcp_data_buffer.slice(4 + data_size)
		
		trigger_lobby_server_tpc_command(packet[&"command"], packet[&"info"])
		
		#print(packet)

func send_tcp_data_to_lobby_server(command: String, info: Variant) -> void:
	
	var packet: Dictionary = {
	&"command": command,
	&"info": info
	}
	
	var data := JSON.stringify(packet).to_utf8_buffer()
	
	client_manager_to_lobby_server_tcp.put_u32(data.size())
	client_manager_to_lobby_server_tcp.put_data(data)

func trigger_lobby_server_tpc_command(command: String, info: Variant) -> void:
	
	# Lobby Server Registration
	
	if command == "confirm_lobby_server_tcp_registration":
		
		is_registered_with_lobby_server_tcp = true
		
		client_id = info
		
		print("Client -> Lobby Manager TCP Registered")
	
	# Relay Server Registration
	
	if command == "client_connect_to_relay":
		connect_to_relay_server(info)
	
	# Lobby Management
	if command == "receive_active_lobby":
		
		received_active_lobbies.append(info)
		
		#print("Lobbies on Client: ", received_active_lobbies)
	
	if command == "join_lobby":
		
		is_in_lobby = true
		
		client_ids_in_lobby.append(client_manager_to_lobby_server_tcp)
		
		UiManager.unload_all_ui_elements()
		
		MapManager.load_map(info[&"map"])









func connect_to_relay_server(relay_to_connect_to: String) -> void:
	
	can_poll_relay_tcp = true
	
	client_manager_to_relay_server_tcp = StreamPeerTCP.new()
	client_manager_to_relay_server_tcp.connect_to_host(
		relay_to_connect_to, 
		EndpointManager.RELAY_MANAGER_TCP_PORT)
	
	await get_tree().create_timer(1).timeout
	
	send_tcp_data_to_relay_server("set_client_id", client_id)

func open_relay_server_udp_channels(relay_to_connect_to: String) -> void:
	
	can_poll_relay_udp = true
	can_poll_relay_ordered_udp = true
	
	client_manager_to_relay_server_udp = PacketPeerUDP.new()
	client_manager_to_relay_server_udp.connect_to_host(
		relay_to_connect_to, 
		EndpointManager.RELAY_MANAGER_UDP_PORT)
	register_to_relay_udp_server()
	
	client_manager_to_relay_server_ordered_udp = PacketPeerUDP.new()
	client_manager_to_relay_server_ordered_udp.connect_to_host(
		relay_to_connect_to, 
		EndpointManager.RELAY_MANAGER_ORDERED_UDP_PORT)
	register_to_relay_ordered_udp_server()

func register_to_relay_udp_server() -> void:
	
	send_udp_packet_to_relay_server("register_to_relay_server_udp", client_id)
	
	confirm_registration_to_relay_udp_server()

func confirm_registration_to_relay_udp_server() -> void:
	
	await get_tree().create_timer(UDP_REGISTRATION_RETRY_DELAY).timeout
	
	if is_registered_with_relay_udp == true: return
	
	register_to_relay_udp_server()

func register_to_relay_ordered_udp_server() -> void:
	
	send_ordered_udp_packet_to_relay_server("register_to_relay_server_ordered_udp", client_id)
	
	confirm_registration_to_relay_ordered_udp_server()

func confirm_registration_to_relay_ordered_udp_server() -> void:
	
	await get_tree().create_timer(ORDERED_UDP_REGISTRATION_RETRY_DELAY).timeout
	
	if is_registered_with_relay_ordered_udp == true: return
	
	register_to_relay_ordered_udp_server()









func poll_client_to_relay_server_tcp() -> void:
	
	# Poll Relay Manager TCP
	if can_poll_relay_tcp == false: return
	
	client_manager_to_relay_server_tcp.poll()
	
	var relay_server_bytes: Variant = client_manager_to_relay_server_tcp.get_available_bytes()
	
	if relay_server_bytes > 0:
		
		var data: Variant = client_manager_to_relay_server_tcp.get_data(
		relay_server_bytes)[1]
		
		relay_server_tcp_data_buffer.append_array(data)
		
		#print(data)

func decode_relay_server_tcp_stream() -> void:
	
	if relay_server_tcp_data_buffer.is_empty(): return
	
	while relay_server_tcp_data_buffer.size() >= 4:
		
		var data_size: int = relay_server_tcp_data_buffer.decode_u32(0)
		
		if relay_server_tcp_data_buffer.size() < 4 + data_size:
			break
		
		var data: PackedByteArray = relay_server_tcp_data_buffer.slice(4, 4 + data_size)
		var packet: Variant = JSON.parse_string(data.get_string_from_utf8())
		
		relay_server_tcp_data_buffer = relay_server_tcp_data_buffer.slice(4 + data_size)
		
		trigger_relay_server_tpc_command(packet[&"command"], packet[&"info"])
		
		#print(packet)

func send_tcp_data_to_relay_server(command:String, info:Variant) -> void:
	
	var packet: Dictionary = {
	&"command": command,
	&"info": info
	}
	
	var data := JSON.stringify(packet).to_utf8_buffer()
	
	client_manager_to_relay_server_tcp.put_u32(data.size())
	client_manager_to_relay_server_tcp.put_data(data)

func trigger_relay_server_tpc_command(command:String, info:Variant) -> void:
	
	# Relay Registration Confirmation
	
	if command == "confirm_relay_server_tcp_registration":
		
		is_connected_to_relay = true
		is_registered_with_relay_server_tcp = true
		
		open_relay_server_udp_channels(info)
		
		print("Client -> Relay Manager TCP Registered")
	
	if command == "confirm_relay_server_udp_registration":
		is_registered_with_relay_udp = true
		print("Client -> Relay Manager UDP Registered")
	
	if command == "confirm_relay_server_ordered_udp_registration":
		is_registered_with_relay_ordered_udp = true
		print("Client -> Relay Manager Ordered UDP Registered")
	
	# Game Logic
	
	if command == "add_new_client_id_to_client_instance":
		
		if client_ids_in_lobby.has(info): return
		
		client_ids_in_lobby.append(info)
	
	if command == "load_map":
		MapManager.load_map(info)
	
	if command == "spawn_own_player":
		spawn_own_player()
	
	if command == "spawn_other_player":
		spawn_other_player(str(info))







func poll_client_to_relay_server_udp() -> void:
	
	# Poll Relay Manager UDP
	if can_poll_relay_udp == false: return
	
	while client_manager_to_relay_server_udp.get_available_packet_count() > 0:
		
		var packet: Variant = client_manager_to_relay_server_udp.get_packet()
		var packet_string: Variant = packet.get_string_from_utf8()
		
		#print("Client Recieved Packet: ", packet)
		
		var json_translation: Variant = JSON.new()
		json_translation = JSON.parse_string(packet_string)
		packet = json_translation
		
		var command: String = json_translation[&"command"]
		var info: Variant = json_translation[&"info"]
		
		#print("Client Recieved Packet: ", packet)
		
		trigger_relay_server_udp_command(command, info)

func send_udp_packet_to_relay_server(command:String, info:Variant) -> void:
	
	if is_connected_to_relay == false: return
	
	var packet: Dictionary = {&"command": command, &"info": info}
	
	var packet_to_send: Variant = JSON.stringify(packet)
	
	client_manager_to_relay_server_udp.put_packet(packet_to_send.to_utf8_buffer())

func trigger_relay_server_udp_command(command:String, info:Variant) -> void:
	
	if command == "host_ping_all_peers_for_latency":
		
		peer_respond_to_host_ping_for_latency(info)
		
		#print("Peer ", client_id, " Got Ping From Host")
	
	if command == "peer_reply_to_ping_from_host":
		
		host_calculate_peer_latency(info)
		
		#print("Host Got Pinged Back")







func poll_client_to_relay_server_ordered_udp(delta:float) -> void:
	
	# Poll Relay Manager Ordered UDP
	if can_poll_relay_ordered_udp == false: return
	
	while client_manager_to_relay_server_ordered_udp.get_available_packet_count() > 0:
		
		var packet: Variant = client_manager_to_relay_server_ordered_udp.get_packet()
		var packet_string: Variant = packet.get_string_from_utf8()
		
		#print("Client Recieved Ordered Packet: ", packet)
		
		var json_translation: Variant = JSON.new()
		json_translation = JSON.parse_string(packet_string)
		packet = json_translation
		
		var command: String = json_translation[&"command"]
		var info: Variant = json_translation[&"info"]
		var id: int = int(json_translation[&"client_id"])
		var sequence_number: int = json_translation[&"sequence_number"]
		var last_sequence_number: int = json_translation[&"last_sequence_number"]
		
		#print("Client Received Ordered Packet: ", packet)
		
		var sequence_difference: int = \
		sequence_number - last_sequence_number
		
		if sequence_difference <= 0:
			
			return
			
		else:
			
			trigger_relay_server_ordered_udp_command(command, info, id, delta)

func send_ordered_udp_packet_to_relay_server(command:String, info:Variant) -> void:
	
	var packet: Dictionary = {
		&"command": command, 
		&"info": info,
		&"sequence_number": increment_ordered_packet_sequence_number()
		}
	
	var packet_to_send: Variant = JSON.stringify(packet)
	
	client_manager_to_relay_server_ordered_udp.put_packet(packet_to_send.to_utf8_buffer())

func increment_ordered_packet_sequence_number() -> int:
	
	current_ordered_packet_sequence_number = \
	current_ordered_packet_sequence_number + 1
	
	return current_ordered_packet_sequence_number

func trigger_relay_server_ordered_udp_command(command:String, info:Variant, id:int, delta:float) -> void:
	
	if command == "apply_new_player_state":
		
		apply_new_player_state_from_host(info)
		
		#print("Got Player State")
	
	if command == "apply_peer_player_rotation":
		apply_new_player_rotation_on_host(info, id)
	
	if command == "apply_peer_player_movement_input":
		apply_new_player_movement_input_on_host(info, id, delta)






func request_active_lobbies_from_server() -> void:
	
	reset_active_lobby_data()
	
	send_tcp_data_to_lobby_server("request_active_lobby", null)

func reset_active_lobby_data() -> void:
	received_active_lobbies.clear()

func request_to_join_lobby(lobby_id:int) -> void:
	
	send_tcp_data_to_lobby_server("request_to_join_lobby", lobby_id)
	
	#print("CLIENT ATTEMPTED TO JOIN LOBBY")







func create_lobby(lobby_name:String) -> void:
	
	send_tcp_data_to_lobby_server("create_lobby", lobby_name)
	
	is_host = true

func spawn_own_player() -> void:
	
	var own_player: Node = SpawnManager.spawn_local("player", 0,0,0)
	
	own_player.name = "OwnPlayer"
	
	own_player.camera.current = true
	
	client_player_node = own_player
	
	players.append({
		
		&"player_node": own_player,
		&"player_node_name": str(client_id)
		
		})
	
	#print("Own player spawned")

func spawn_other_player(node_name:String) -> void:
	
	var new_player: Node = SpawnManager.spawn_local("player", 0,0,0)
	
	new_player.name = str(int(node_name))
	
	players.append({
		
		&"player_node": new_player,
		&"player_node_name": new_player.name,
		&"ping": 0,
		&"pings_in_transit": [],
		&"recent_ping_history": [],
		&"last_valid_position": Vector3(0,0,0)
		
		})
	
	#INFO Prevents player state from stuttering on peer instances
	# Stuttering is from client-side movement calculations interacting with-
	# host playerstate updates.
	if is_host == false:
		new_player.can_trigger_move_and_slide = false
		new_player.can_apply_gravity = false
	
	#INFO Prevents duplicate physics ticks on host player instances
	if is_host == true:
		new_player.can_trigger_move_and_slide = false
	
	#print(client_players)





func host_get_new_player_state() -> void:
	
	var new_player_state: Array[Dictionary] = []
	
	# Get the state of all connected players
	for player in players:
		
		var player_node: Node = player[&"player_node"]
		
		# Triggers move_and_slide for all host-side players, except for the host
		# This line is required for host-side players to move
		if player[&"player_node_name"] != str(client_id):
			player_node.trigger_move_and_slide()
		
		# Player info for server reference
		new_player_state.append({
			
			&"node_name": player[&"player_node_name"],
			
			&"position_x": player_node.global_position.x,
			&"position_y": player_node.global_position.y,
			&"position_z": player_node.global_position.z,
			
			&"rotation_y": player_node.body_parts.rotation.y
			
			})
	
	send_ordered_udp_packet_to_relay_server("apply_new_player_state", new_player_state)
	
	#print(new_player_state)

func get_player_node_from_node_name(node_name:StringName) -> Node:
	
	for player in players:
		
		if player[&"player_node_name"] == node_name:
			
			return player[&"player_node"]
	
	push_warning("No player node found with the provided node name")
	
	return null

func apply_new_player_state_from_host(new_player_state:Array) -> void:
	
	for player_state: Variant in new_player_state:
		
		var player_node: Node = \
		get_player_node_from_node_name(player_state[&"node_name"])
		
		if player_node == client_player_node: continue
		if player_node == null: continue
		
		var unified_position: Vector3 = Vector3(
			player_state[&"position_x"],
			player_state[&"position_y"],
			player_state[&"position_z"])
		
		var previous_position: Vector3 = \
		get_last_player_position_from_player_node_name(player_state[&"node_name"])
		
		# Sync movement (With interpolation)
		player_node.global_position = lerp(
			previous_position, 
			unified_position, 
			MOVEMENT_INTERPOLATION_RATE)
		
		# Update previous movement state
		set_last_player_position_from_player_node_name(
			player_state[&"node_name"], 
			unified_position)
		
		# Sync rotation
		player_node.body_parts.rotation.y = player_state[&"rotation_y"]
	
	#print("Applied New Player State")






func host_ping_peers_for_latency() -> void:
	
	if is_host == false: 
		
		push_error("Client is a peer. Peers do not send the initial ping.")
		
		breakpoint
		
		return
	
	for peer in players:
		
		if peer[&"player_node_name"] == str(client_id): continue
		if peer[&"player_node"] == null: continue
		
		var host_timestamp: float = Time.get_ticks_msec()
		
		peer[&"pings_in_transit"].append(host_timestamp)
		
		send_udp_packet_to_relay_server("host_ping_all_peers_for_latency", host_timestamp)

func peer_respond_to_host_ping_for_latency(host_timestamp: float) -> void:
	
	if is_host == true: 
		
		push_error("Client is the host. Hosts do not send reply pings.")
		
		breakpoint
		
		return
	
	var info_to_send: Dictionary = {
		
		&"previous_host_timestamp": host_timestamp,
		&"peer_id": str(client_id)
		}
	
	send_udp_packet_to_relay_server("peer_reply_to_ping_from_host", info_to_send)

func host_calculate_peer_latency(info: Dictionary) -> void:
	
	for peer in players:
		
		if peer[&"player_node_name"] == str(client_id): continue
		if peer[&"player_node"] == null: continue
		
		if peer[&"player_node_name"] == info[&"peer_id"]:
			
			if peer[&"pings_in_transit"].has(info[&"previous_host_timestamp"]):
				
				var previous_ping_attempt_time: float = info[&"previous_host_timestamp"]
				
				var current_time: float = Time.get_ticks_msec()
				
				var time_difference: float = current_time - previous_ping_attempt_time 
				
				#print(time_difference)
				
				peer[&"pings_in_transit"].erase(info[&"previous_host_timestamp"])
				
				peer[&"recent_ping_history"].append(time_difference)
				
				peer[&"ping"] = calculate_ping(peer[&"recent_ping_history"])

func calculate_ping(ping_history: Array) -> int:
	
	if ping_history.is_empty():
		return 0
	
	var total_ping: float = 0.0
	
	for ping: float in ping_history:
		
		total_ping += ping
	
	var average_ping: int = roundi(total_ping / ping_history.size())
	
	#print(average_ping)
	
	return average_ping

func erase_old_pings() -> void:
	
	if is_host == false: 
		
		push_error("Client is a peer. Peers do not store ping data.")
		
		breakpoint
		
		return
	
	for peer in players:
		
		if peer[&"player_node_name"] == str(client_id): continue
		if peer[&"player_node"] == null: continue
		
		var current_host_time: float = Time.get_ticks_msec()
		
		var pings_in_transit: Array = peer[&"pings_in_transit"]
		
		# Checks and erases old pings in transit. Iterates backwards
		for ping in range(pings_in_transit.size() - 1, -1, -1):
			
			var ping_time_difference: float = current_host_time - float(pings_in_transit[ping])
			
			if ping_time_difference >= MAX_PING_TRANSIT_TIME:
				
				pings_in_transit.remove_at(ping)
				
				#print(ping_time_difference)
		
		# Checks and erases recent pings
		while peer[&"recent_ping_history"].size() >= MAX_PING_HISTORY:
			
			peer[&"recent_ping_history"].pop_front()

func get_ping_from_node_name(peer_node_name: String) -> int:
	
	for player in players:
		
		if player[&"player_node_name"] == peer_node_name:
			
			return player[&"ping"]
	
	push_warning("No player node found with the provided node name")
	
	return 0







func send_movement_input_and_position_to_host() -> void:
	
	if is_host == true: 
		
		push_error("Client is the host and should not send rotation data to itself.")
		
		breakpoint
		
		return
	
	if client_player_node == null:
		
		push_error("Cannot get player node. \
		No local client player spawned or not assigned to `client_player_node` variable.") 
		
		breakpoint
		
		return
	
	var input: Vector2 = Input.get_vector(
	"walk_right", "walk_left", "walk_backward", "walk_forward")
	
	var position: Vector3 = client_player_node.global_position
	
	#print(position)
	
	#print(input)
	
	var player_movement_data: Dictionary = {
		
		&"movement_input_x": input.x,
		&"movement_input_y": input.y,
		&"position_x": position.x,
		&"position_y": position.y,
		&"position_z": position.z
		}
	
	send_ordered_udp_packet_to_relay_server("apply_peer_player_movement_input", player_movement_data)

func apply_new_player_movement_input_on_host(movement_input_data: Dictionary, peer_id: int, delta: float) -> void:
	
	var player_node: Node = get_player_node_from_node_name(str(peer_id))
	
	if player_node == null: 
		
		push_error("No player node found for peer id: (", peer_id, "). Could not apply sent rotation")
		
		breakpoint
		
		return
	
	player_node.apply_movement_input_remotely_to_dummy_pill(
		movement_input_data[&"movement_input_x"], movement_input_data[&"movement_input_y"], delta)
	
	var input_dummy_position: Vector3 = player_node.dummy_movement_tester.global_position
	
	var unified_position: Vector3 = Vector3(
		movement_input_data[&"position_x"],
		movement_input_data[&"position_y"],
		movement_input_data[&"position_z"])
	
	var _last_player_position: Vector3 = get_last_player_position_from_player_node_name(str(peer_id))
	
	var _player_latency: int = get_ping_from_node_name(str(peer_id))
	
	const MAX_POSITION_TOLERANCE: float = 2.0
	
	var _is_position_valid: bool = (
	absf(input_dummy_position.x - unified_position.x) <= MAX_POSITION_TOLERANCE
	and absf(input_dummy_position.y - unified_position.y) <= MAX_POSITION_TOLERANCE
	and absf(input_dummy_position.z - unified_position.z) <= MAX_POSITION_TOLERANCE
	)
	
	
	#INFO (Temp Code)
	#-------------------
	
	var current_position: Vector3 = player_node.global_position
	
	player_node.global_position = lerp(
		current_position,
		unified_position,
		MOVEMENT_INTERPOLATION_RATE)
	
	player_node.dummy_movement_tester.global_position = lerp(
		current_position, 
		unified_position,
		MOVEMENT_INTERPOLATION_RATE)
	
	set_last_player_position_from_player_node_name(str(peer_id), unified_position)
	
	#-------------------
	#INFO (Temp Code)
	
	
	
	#TODO Add peer-side movement correction
	#TODO Add interpolation
	
	#if is_position_valid == true:
		
		#var current_position: Vector3 = player_node.global_position
		#
		#player_node.global_position = lerp(
		#	current_position, 
		#	unified_position,
		#	MOVEMENT_INTERPOLATION_RATE)
		#
		##player_node.global_position = unified_position
		#
		#player_node.dummy_movement_tester.global_position = lerp(
		#	current_position, 
		#	unified_position,
		#	MOVEMENT_INTERPOLATION_RATE)
		#
		##player_node.dummy_movement_tester.global_position = unified_position
		#
		#set_last_player_position_from_player_node_name(str(peer_id), unified_position)
		
	#if is_position_valid == false:
	#	
	#	pass
		
		#var current_position: Vector3 = player_node.global_position
		
		#player_node.global_position = lerp(
		#	current_position, 
		#	last_player_position,
		#	MOVEMENT_INTERPOLATION_RATE)
		#
		#player_node.dummy_movement_tester.global_position = lerp(
		#	current_position, 
		#	last_player_position,
		#	MOVEMENT_INTERPOLATION_RATE)
		
		#set_last_player_position_from_player_node_name(str(peer_id), last_player_position)
	
	#print("Is Peer Position Valid: ", is_position_valid)
	#print("True Position: ", unified_position)
	#print("Input Dummy Position: ", input_dummy_position)
	#print("Peer Latency (ms): ", player_latency)

func get_last_player_position_from_player_node_name(player_node_name: String) -> Vector3:
	
	for player in players:
		
		if player_node_name == player[&"player_node_name"]:
			
			return player[&"last_valid_position"]
	
	push_error("No player node found with node name provided")
	
	return Vector3(0,0,0)

func set_last_player_position_from_player_node_name(player_node_name: String, new_last_position: Vector3) -> void:
	
	for player in players:
		
		if player_node_name == player[&"player_node_name"]:
			
			player[&"last_valid_position"] = new_last_position
			
			return
	
	push_error("No player node found with node name provided")
	
	return



func send_player_rotation_to_host() -> void:
	
	if is_host == true: 
		
		push_error("Client is the host and should not send rotation data to itself.")
		
		breakpoint
		
		return
	
	if client_player_node == null:
		
		push_error("Cannot get player node. \
		No local client player spawned or not assigned to `client_player_node` variable.") 
		
		breakpoint
		
		return
	
	var rotation_data_to_send: Dictionary = {
		
		&"rotation_y": client_player_node.body_parts.rotation.y
		
		}
	
	send_ordered_udp_packet_to_relay_server("apply_peer_player_rotation", rotation_data_to_send)

func apply_new_player_rotation_on_host(rotation_data: Dictionary, peer_id: int) -> void:
	
	var player_node: Node = get_player_node_from_node_name(str(peer_id))
	
	if player_node == null: 
		
		push_warning("No player node found for peer id: (", peer_id, "). Could not apply sent rotation")
		
		breakpoint
		
		return
	
	player_node.body_parts.rotation.y = rotation_data[&"rotation_y"]

func send_all_button_input_to_host() -> void:
	
	if is_host == true: 
		
		push_error("Client is the host and should not send rotation data to itself.")
		
		breakpoint
		
		return
	
	if client_player_node == null:
		
		push_error("Cannot get player node. \
		No local client player spawned or not assigned to `client_player_node` variable.") 
		
		breakpoint
		
		return
	
	#var jump_input: bool = InputManager.is_pressing_jump_input
	
	#print(jump_input)
