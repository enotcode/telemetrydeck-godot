extends RefCounted
## FIFO queue of encoded events, mirrored to a file with one event per line.
##
## New events are appended to the file, which is only rewritten once events have been removed.
## Events that are being sent stay in the file until the server has confirmed them.

const Ingest := preload("ingest.gd")

const BATCH_SIZE := 100

var limit := 10_000

var _path: String
var _events: PackedStringArray = []
var _in_flight: PackedStringArray = []
var _unsaved: PackedStringArray = []
var _needs_rewrite := false


func _init(path: String) -> void:
	_path = path


func size() -> int:
	return _events.size() + _in_flight.size()


func has_waiting() -> bool:
	return not _events.is_empty()


func add(line: String) -> void:
	_events.append(line)
	_unsaved.append(line)
	_trim()


## With [param max_bytes], the batch is empty if even the first event is larger.
func take_batch(max_bytes: int = 0) -> PackedStringArray:
	assert(_in_flight.is_empty())
	var count := mini(_events.size(), BATCH_SIZE)
	if max_bytes > 0:
		var bytes := 0
		for i in count:
			bytes += _events[i].to_utf8_buffer().size() + 1
			if bytes > max_bytes:
				count = i
				break
	_in_flight = _events.slice(0, count)
	_events = _events.slice(count)
	return _in_flight


## The batch was accepted, or rejected for good.
func settle_batch() -> void:
	_in_flight = []
	_needs_rewrite = true
	save()


## The batch could not be delivered and goes back to the front of the queue.
func return_batch() -> void:
	_in_flight.append_array(_events)
	_events = _in_flight
	_in_flight = []
	_trim()


func clear() -> void:
	_events = []
	_in_flight = []
	_unsaved = []
	_needs_rewrite = false
	if FileAccess.file_exists(_path):
		DirAccess.remove_absolute(_path)


func load_from_disk() -> void:
	if not FileAccess.file_exists(_path):
		return
	# Reading or parsing line by line would freeze the game for a second if the queue is long.
	var bytes := FileAccess.get_file_as_bytes(_path)
	var complete := bytes.rfind(10) + 1
	var loaded: PackedStringArray = []
	for line in bytes.slice(0, complete).get_string_from_utf8().split("\n", false):
		if line.begins_with("{") and line.ends_with("}"):
			loaded.append(line)
		else:
			_needs_rewrite = true
	# The last line has no line break if the game was killed while writing.
	if complete < bytes.size():
		_needs_rewrite = true
		var rest := bytes.slice(complete).get_string_from_utf8()
		if not Ingest.parse_dictionary(rest).is_empty():
			loaded.append(rest)
	loaded.append_array(_events)
	_events = loaded
	_trim()


func save() -> void:
	if _needs_rewrite:
		_rewrite()
	elif not _unsaved.is_empty():
		_append()


func _trim() -> void:
	var overflow := _events.size() - limit
	if overflow > 0:
		_events = _events.slice(overflow)
		_needs_rewrite = true


func _append() -> void:
	var mode := FileAccess.READ_WRITE if FileAccess.file_exists(_path) else FileAccess.WRITE
	var file := FileAccess.open(_path, mode)
	if file == null:
		return
	file.seek_end()
	for line in _unsaved:
		file.store_line(line)
	file.close()
	_unsaved = []


func _rewrite() -> void:
	if size() == 0:
		clear()
		return
	var temporary := _path + ".tmp"
	var file := FileAccess.open(temporary, FileAccess.WRITE)
	if file == null:
		return
	for line in _in_flight:
		file.store_line(line)
	for line in _events:
		file.store_line(line)
	file.close()
	if DirAccess.rename_absolute(temporary, _path) == OK:
		_unsaved = []
		_needs_rewrite = false
