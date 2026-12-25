extends Node
## Minimal HTTP server that records batches and answers with prepared responses.

var port := 0
var requests: Array[Dictionary] = []
## Responses to give before falling back to 200, e.g. {"status": 503, "headers": ["Retry-After: 1"]}.
var responses: Array[Dictionary] = []
## Never answer.
var silent := false

var _server := TCPServer.new()
var _clients: Array[Dictionary] = []
var _thread: Thread
var _stop_thread := false


func _ready() -> void:
	assert(_server.listen(0, "127.0.0.1") == OK)
	port = _server.get_local_port()


func events() -> Array:
	var result := []
	for request in requests:
		result.append_array(request["events"])
	return result


## Answers from a thread, for requests that block the main loop.
func start_thread() -> void:
	set_process(false)
	_thread = Thread.new()
	_thread.start(func() -> void:
		while not _stop_thread:
			_serve()
			OS.delay_msec(1)
	)


func stop_thread() -> void:
	_stop_thread = true
	_thread.wait_to_finish()
	_stop_thread = false
	set_process(true)


func _process(_delta: float) -> void:
	_serve()


func _serve() -> void:
	while _server.is_connection_available():
		_clients.append({"peer": _server.take_connection(), "data": PackedByteArray()})
	for client in _clients.duplicate():
		var peer: StreamPeerTCP = client["peer"]
		peer.poll()
		if peer.get_status() != StreamPeerTCP.STATUS_CONNECTED:
			_clients.erase(client)
			continue
		var available := peer.get_available_bytes()
		if available > 0 and not silent:
			client["data"].append_array(peer.get_data(available)[1])
			_try_answer(client)


func _try_answer(client: Dictionary) -> void:
	var data: PackedByteArray = client["data"]
	var text := data.get_string_from_utf8()
	var split := text.find("\r\n\r\n")
	if split < 0:
		return
	var head := text.left(split)
	var length := 0
	for line in head.split("\r\n"):
		if line.to_lower().begins_with("content-length:"):
			length = line.get_slice(":", 1).to_int()
	var header_size := head.to_utf8_buffer().size() + 4
	if data.size() < header_size + length:
		return
	var body := data.slice(header_size, header_size + length).get_string_from_utf8()
	var parsed: Variant = JSON.parse_string(body)
	requests.append({"head": head, "body": body, "events": parsed if parsed is Array else []})

	var response: Dictionary = responses.pop_front() if not responses.is_empty() else {"status": 200}
	var reply := "HTTP/1.1 %d Status\r\nContent-Length: 2\r\nConnection: close\r\n" % response["status"]
	for header: String in response.get("headers", []):
		reply += header + "\r\n"
	client["peer"].put_data((reply + "\r\nOK").to_utf8_buffer())
	client["data"] = PackedByteArray()
