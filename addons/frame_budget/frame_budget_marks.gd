@tool
class_name FrameBudget
extends RefCounted
## The markers games call: FrameBudget.begin(&"name") / FrameBudget.end(&"name")
## (static, so any script can use them, even one compiled before the
## autoloads exist, and @tool scripts in the editor). While the BudgetOverlay
## autoload isn't collecting, both return at once (one bool test).
## The same name may run many times a frame: the times add up. Markers on
## worker threads (WorkerThreadPool jobs) are kept per thread: they go in
## traces (Ctrl+Shift+F10) on their own lane, not in the overlay's rows.
## FrameBudget.event("text") notes something in a trace (a weather change,
## a scene load).

## Collecting (set by the BudgetOverlay autoload).
static var on := false
## Recording a trace: begin / end also keep [name, start µs, end µs, thread].
static var tracing := false
## name -> µs this frame on the main thread (read and cleared each frame).
static var acc := {}
## This frame's spans while tracing: [name, start µs, end µs, thread id].
static var spans: Array = []
## This frame's events while tracing: [µs, text].
static var events: Array = []
static var _t := {}
static var _tt := {} # [thread, name] -> start, for other threads
static var _lock := Mutex.new()
static var _main := OS.get_main_thread_id()


static func begin(name: StringName) -> void:
	if not on:
		return
	var tid := OS.get_thread_caller_id()
	if tid == _main:
		_t[name] = Time.get_ticks_usec()
	elif tracing:
		_lock.lock()
		_tt[str(tid) + "/" + name] = Time.get_ticks_usec()
		_lock.unlock()


static func end(name: StringName) -> void:
	if not on:
		return
	var now := Time.get_ticks_usec()
	var tid := OS.get_thread_caller_id()
	if tid == _main:
		var t0: int = _t.get(name, -1)
		if t0 >= 0:
			acc[name] = acc.get(name, 0) + now - t0
			_t[name] = -1
			if tracing:
				_lock.lock()
				spans.append([name, t0, now, tid])
				_lock.unlock()
	elif tracing:
		_lock.lock()
		var key := str(tid) + "/" + name
		var t1: int = _tt.get(key, -1)
		if t1 >= 0:
			_tt.erase(key)
			spans.append([name, t1, now, tid])
		_lock.unlock()


## Notes something in a trace being recorded (nothing otherwise).
static func event(text: String) -> void:
	if tracing:
		_lock.lock()
		events.append([Time.get_ticks_usec(), text])
		_lock.unlock()


## This frame's spans and events, and clears them (BudgetOverlay, each frame).
static func take() -> Array:
	_lock.lock()
	var out := [spans, events]
	spans = []
	events = []
	_lock.unlock()
	return out


static func reset() -> void:
	acc.clear()
	_t.clear()
	_lock.lock()
	_tt.clear()
	spans = []
	events = []
	_lock.unlock()
