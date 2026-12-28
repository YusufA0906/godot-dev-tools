class_name DevLog
extends Logger
## Keeps the last lines of the game's log (prints, warnings, errors) in memory,
## for bug reports and the like. DevState installs it in dev runs.
## Any thread may log: the buffer is behind a mutex.

static var max_lines := 500
static var _lines := PackedStringArray()
static var _mutex := Mutex.new()
static var _installed: DevLog

const KINDS := ["ERROR", "WARNING", "SCRIPT ERROR", "SHADER ERROR"]


static func install(keep := 500) -> void:
	max_lines = keep
	if _installed == null:
		_installed = DevLog.new()
		OS.add_logger(_installed)


static func uninstall() -> void:
	if _installed:
		OS.remove_logger(_installed)
		_installed = null


## The last `n` lines (all kept when n <= 0), oldest first.
static func lines(n := 0) -> PackedStringArray:
	_mutex.lock()
	var out := _lines.duplicate() if n <= 0 or n >= _lines.size() else _lines.slice(_lines.size() - n)
	_mutex.unlock()
	return out


static func text(n := 0) -> String:
	return "\n".join(lines(n))


static func clear() -> void:
	_mutex.lock()
	_lines.clear()
	_mutex.unlock()


static func _add(line: String) -> void:
	_mutex.lock()
	for l in line.split("\n"):
		if l.strip_edges() != "":
			_lines.append(l.strip_edges(false, true))
	if _lines.size() > max_lines:
		_lines = _lines.slice(_lines.size() - max_lines)
	_mutex.unlock()


func _log_message(message: String, error: bool) -> void:
	_add(("[stderr] " if error else "") + message)


func _log_error(function: String, file: String, line: int, code: String, rationale: String, _editor_notify: bool,
		error_type: int, _script_backtraces: Array[ScriptBacktrace]) -> void:
	var kind: String = KINDS[error_type] if error_type >= 0 and error_type < KINDS.size() else "ERROR"
	_add("%s: %s\n   at: %s (%s:%d)" % [kind, rationale if rationale != "" else code, function, file, line])
