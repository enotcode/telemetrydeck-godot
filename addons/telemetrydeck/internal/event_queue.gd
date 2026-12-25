extends RefCounted
## FIFO queue of encoded events, mirrored to a file with one event per line.
##
## New events are appended to the file, which is only rewritten once events have been removed.
## Events that are being sent stay in the file until the server has confirmed them.

const Ingest := preload("ingest.gd")
const SafeFile := preload("safe_file.gd")

const BATCH_SIZE := 100

var limit := 10_000

var _path: String
var _events: PackedStringArray = []
var _in_flight: PackedStringArray = []
var _unsaved: PackedStringArray = []
var _needs_rewrite := false
## How many events at the front of the queue may be damaged.
var _unchecked := 0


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


## Damaged events are dropped, because the server would reject the whole batch.
## The batch is empty if nothing is left, or if the first event is larger than [param max_bytes].
func take_batch(max_bytes: int = 0) -> PackedStringArray:
	assert(_in_flight.is_empty())
	while _in_flight.is_empty():
		var count := _batch_count(max_bytes)
		if count == 0:
			break
		_in_flight = _events.slice(0, count)
		_events = _events.slice(count)
		_drop_damaged()
	return _in_flight


func _batch_count(max_bytes: int) -> int:
	var count := mini(_events.size(), BATCH_SIZE)
	if max_bytes > 0:
		var bytes := 0
		for i in count:
			bytes += _events[i].to_utf8_buffer().size() + 1
			if bytes > max_bytes:
				return i
	return count


## Only events from the file can be damaged. They are checked here and not when they are loaded,
## because parsing a long queue at once would freeze the game.
func _drop_damaged() -> void:
	if _unchecked == 0:
		return
	_unchecked = maxi(0, _unchecked - _in_flight.size())
	var intact: PackedStringArray = []
	for line in _in_flight:
		if not Ingest.parse_dictionary(line).is_empty():
			intact.append(line)
	if intact.size() < _in_flight.size():
		_in_flight = intact
		_needs_rewrite = true


## The batch was accepted, or rejected for good.
func settle_batch() -> void:
	_in_flight = []
	_needs_rewrite = true
	save()


## The batch could not be delivered and goes back to the front of the queue.
func return_batch() -> void:
	if _unchecked > 0:
		_unchecked += _in_flight.size()
	_in_flight.append_array(_events)
	_events = _in_flight
	_in_flight = []
	_trim()


func clear() -> void:
	_events = []
	_in_flight = []
	_unsaved = []
	_needs_rewrite = false
	_unchecked = 0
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
	_unchecked = loaded.size()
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
		_unchecked = maxi(0, _unchecked - overflow)
		_needs_rewrite = true


func _append() -> void:
	if SafeFile.append(_path, _unsaved):
		_unsaved = []


func _rewrite() -> void:
	if size() == 0:
		clear()
		return
	if SafeFile.replace(_path, _in_flight + _events):
		_unsaved = []
		_needs_rewrite = false
