extends RefCounted
## Writes lines to files so that a full disk or a crash does not damage what is already stored.

## Set in tests: like on a full disk, only this many bytes of each write are stored.
static var capacity := -1


## Replaces the file, or leaves it as it was and returns false.
static func replace(path: String, lines: PackedStringArray) -> bool:
	# Written to a second file first, so there is always a complete one.
	var temporary := path + ".tmp"
	var file := FileAccess.open(temporary, FileAccess.WRITE)
	if file == null:
		return false
	var expected := _store(file, lines)
	file.close()
	if _size(temporary) == expected and DirAccess.rename_absolute(temporary, path) == OK:
		return true
	DirAccess.remove_absolute(temporary)
	return false


## Adds the lines to the end of the file, or leaves it as it was and returns false.
static func append(path: String, lines: PackedStringArray) -> bool:
	if not FileAccess.file_exists(path):
		return replace(path, lines)
	var file := FileAccess.open(path, FileAccess.READ_WRITE)
	if file == null:
		return false
	var before := file.get_length()
	file.seek_end()
	var expected := before + _store(file, lines)
	file.close()
	if _size(path) == expected:
		return true
	# Otherwise, the next line would continue the incomplete one.
	file = FileAccess.open(path, FileAccess.READ_WRITE)
	if file != null:
		file.resize(before)
	return false


## Also deletes the second file, which is left behind if the game crashed while replacing the first.
static func remove(path: String) -> void:
	for file_path: String in [path, path + ".tmp"]:
		if FileAccess.file_exists(file_path):
			DirAccess.remove_absolute(file_path)


## Returns the number of bytes that the file should have received.
static func _store(file: FileAccess, lines: PackedStringArray) -> int:
	var total := 0
	for line in lines:
		var bytes := (line + "\n").to_utf8_buffer()
		if capacity < 0:
			file.store_buffer(bytes)
		elif total < capacity:
			file.store_buffer(bytes.slice(0, capacity - total))
		total += bytes.size()
	return total


## Opens the file again, because errors may only show up when it is closed.
static func _size(path: String) -> int:
	var file := FileAccess.open(path, FileAccess.READ)
	return file.get_length() if file != null else -1
