extends RefCounted
## Sends a request without the main loop, which stops as soon as a mobile game is in the background.

const POLL_INTERVAL_MSEC := 5


## Blocks until there is a response or a deadline is reached. Deadlines are in ticks. Nothing is sent
## if there is no connection by [param connect_deadline_msec].
## Returns the arguments of [signal HTTPRequest.request_completed].
static func post(
	url: String, headers: PackedStringArray, body: String, connect_deadline_msec: int, deadline_msec: int
) -> Array:
	var target := parse_url(url)
	var client := HTTPClient.new()
	var tls: TLSOptions = TLSOptions.client() if target["tls"] else null
	if client.connect_to_host(target["host"], target["port"], tls) != OK:
		return _failure(HTTPRequest.RESULT_CANT_CONNECT)
	if not _wait_while(client, [HTTPClient.STATUS_RESOLVING, HTTPClient.STATUS_CONNECTING], connect_deadline_msec):
		return _failure(HTTPRequest.RESULT_TIMEOUT)
	if client.get_status() != HTTPClient.STATUS_CONNECTED:
		return _failure(HTTPRequest.RESULT_CANT_CONNECT)

	if client.request(HTTPClient.METHOD_POST, target["path"], headers, body) != OK:
		return _failure(HTTPRequest.RESULT_CONNECTION_ERROR)
	if not _wait_while(client, [HTTPClient.STATUS_REQUESTING], deadline_msec):
		return _failure(HTTPRequest.RESULT_TIMEOUT)
	if not client.has_response():
		return _failure(HTTPRequest.RESULT_NO_RESPONSE)

	# The status decides what happens to the events. The text is only needed to explain an error.
	var status := client.get_response_code()
	var response_headers := client.get_response_headers()
	var response := PackedByteArray()
	while status >= 300 and client.get_status() == HTTPClient.STATUS_BODY and Time.get_ticks_msec() < deadline_msec:
		client.poll()
		var chunk := client.read_response_body_chunk()
		if chunk.is_empty():
			OS.delay_msec(POLL_INTERVAL_MSEC)
		response.append_array(chunk)
	client.close()
	return [HTTPRequest.RESULT_SUCCESS, status, response_headers, response]


## [param url] must start with http:// or https:// and contain a path.
static func parse_url(url: String) -> Dictionary:
	var tls := url.begins_with("https://")
	var host_start := url.find("://") + 3
	var path_start := url.find("/", host_start)
	var host := url.substr(host_start, path_start - host_start)
	var port := 443 if tls else 80
	var colon := host.rfind(":")
	# An IPv6 address contains colons too, but in brackets.
	if colon > host.rfind("]"):
		port = host.substr(colon + 1).to_int()
		host = host.left(colon)
	host = host.trim_prefix("[").trim_suffix("]")
	return {"tls": tls, "host": host, "port": port, "path": url.substr(path_start)}


## Returns false if the deadline was reached.
static func _wait_while(client: HTTPClient, statuses: Array, deadline_msec: int) -> bool:
	client.poll()
	while client.get_status() in statuses:
		if Time.get_ticks_msec() >= deadline_msec:
			return false
		OS.delay_msec(POLL_INTERVAL_MSEC)
		client.poll()
	return true


static func _failure(result: int) -> Array:
	return [result, 0, PackedStringArray(), PackedByteArray()]
