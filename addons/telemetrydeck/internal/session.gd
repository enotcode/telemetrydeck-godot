extends RefCounted
## Session identity, retention metrics and new install detection.

const Ingest := preload("ingest.gd")
const Params := preload("../params.gd")

## A session continues if the game returns from the background within this time.
const BACKGROUND_THRESHOLD := 5.0 * 60.0
const DAY := 24.0 * 3600.0
const HISTORY := 90.0 * DAY

var id := ""
var is_new_install := false
var is_tracking := false

## Persisted by the owner of this object.
var state: Dictionary

var _now: Callable
var _foreground_since := -1.0
var _background_since := -1.0
var _foreground_time := 0.0


func _init(stored_state: Dictionary, now: Callable) -> void:
	_now = now
	state = {
		"sessions": [],
		"deleted_sessions": int(stored_state.get("deleted_sessions", 0)),
		"first_session_date": str(stored_state.get("first_session_date", "")),
		"installed": bool(stored_state.get("installed", false)),
		"resumable": {},
	}
	var sessions: Variant = stored_state.get("sessions")
	if sessions is Array:
		for session: Variant in sessions:
			if session is Dictionary and session.has("start"):
				state["sessions"].append({"start": float(session["start"]), "seconds": int(session.get("seconds", 0))})
	if stored_state.get("resumable") is Dictionary:
		state["resumable"] = stored_state["resumable"]


## Returns true if a new session was started, false if the previous one continues.
func begin(may_resume: bool) -> bool:
	is_tracking = true
	_forget_old_sessions()
	if not state["installed"]:
		state["installed"] = true
		is_new_install = true

	var now: float = _now.call()
	var resumable: Dictionary = state["resumable"]
	state["resumable"] = {}
	if may_resume and resumable.has("id") and not state["sessions"].is_empty():
		var away := now - float(resumable.get("at", 0.0))
		if away >= 0.0 and away <= BACKGROUND_THRESHOLD:
			id = str(resumable["id"])
			_foreground_time = state["sessions"][-1]["seconds"]
			_foreground_since = now
			return false
	start_new()
	return true


func start_new() -> void:
	checkpoint()
	var now: float = _now.call()
	id = Ingest.uuid_v4()
	_foreground_time = 0.0
	_foreground_since = now
	_background_since = -1.0
	if state["first_session_date"] == "":
		state["first_session_date"] = _date(now)
	state["sessions"].append({"start": now, "seconds": 0})


## Records the time played so far, so it is not lost if the game crashes.
func checkpoint() -> void:
	if _foreground_since < 0.0 or state["sessions"].is_empty():
		return
	var now: float = _now.call()
	_foreground_time += maxf(0.0, now - _foreground_since)
	_foreground_since = now
	state["sessions"][-1]["seconds"] = int(_foreground_time)


func enter_background() -> void:
	if not is_tracking or _background_since >= 0.0:
		return
	checkpoint()
	_foreground_since = -1.0
	_background_since = _now.call()
	state["resumable"] = {"id": id, "at": _background_since}


## Returns true if a new session was started.
func enter_foreground() -> bool:
	if not is_tracking or _background_since < 0.0:
		return false
	var now: float = _now.call()
	var away := now - _background_since
	_background_since = -1.0
	state["resumable"] = {}
	if away > BACKGROUND_THRESHOLD:
		start_new()
		return true
	_foreground_since = now
	return false


## Stops tracking when analytics is disabled.
func end() -> void:
	checkpoint()
	is_tracking = false
	is_new_install = false
	id = ""
	_foreground_since = -1.0
	_background_since = -1.0
	state["resumable"] = {}


func parameters() -> Dictionary:
	var sessions: Array = state["sessions"]
	var days := {}
	var recent_days := {}
	var recent_start := _date(_now.call() - 30.0 * DAY)
	for session: Dictionary in sessions:
		var day := _date(session["start"])
		days[day] = true
		if day >= recent_start:
			recent_days[day] = true

	var result := {
		Params.ACQUISITION_FIRST_SESSION_DATE: state["first_session_date"],
		Params.RETENTION_TOTAL_SESSIONS_COUNT: sessions.size() + int(state["deleted_sessions"]),
		Params.RETENTION_DISTINCT_DAYS_USED: days.size(),
		Params.RETENTION_DISTINCT_DAYS_USED_LAST_MONTH: recent_days.size(),
	}
	var completed := sessions.size() - 1
	if completed > 0:
		var total := 0
		for i in completed:
			total += int(sessions[i]["seconds"])
		@warning_ignore("integer_division")
		result[Params.RETENTION_AVERAGE_SESSION_SECONDS] = total / completed
		result[Params.RETENTION_PREVIOUS_SESSION_SECONDS] = int(sessions[completed - 1]["seconds"])
	if is_new_install:
		result[Params.ACQUISITION_IS_NEW_INSTALL] = true
	return result


func _forget_old_sessions() -> void:
	var cutoff: float = _now.call() - HISTORY
	var kept: Array = state["sessions"].filter(func(session: Dictionary) -> bool: return session["start"] >= cutoff)
	state["deleted_sessions"] += state["sessions"].size() - kept.size()
	state["sessions"] = kept


func _date(unix_time: float) -> String:
	return Time.get_date_string_from_unix_time(int(unix_time))
