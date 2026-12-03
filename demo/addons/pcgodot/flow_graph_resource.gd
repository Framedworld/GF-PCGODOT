@tool
extends Resource
class_name LoomGraphResource

## A whole PCG graph as one saved resource: the node/link/frame layout in
## `data`, the editor view, and the graph's input and output parameters.
## Emits `changed` when one of its parameters changes, and `in_params_changed`
## (once per frame at most) when `data` or a parameter list is assigned.

var _in_params_changed_queued := false

## Runtime only (never saved): this graph's LoomCompiledGraph, owned by the
## graph so it lives and dies with it. See LoomCompiledGraph.for_graph().
var _flow_compiled = null

@export_category("Flow Graph Resource")

## The serialised graph: nodes with their settings, links and frames.
@export var data: Dictionary = {}:
	set(value):
		data = value
		_queue_in_params_changed()
	get:
		return data

## Zoom and scroll position of the graph editor when the graph was last saved.
@export var view_zoom : float = 1.0
@export var view_offset : Vector2 = Vector2(0,0)

## Counter behind the unique node names; only ever grows.
@export var new_name_counter : int = 0

@export var in_params : Array[LoomGraphParameter] = []:
	set(value):
		in_params = value
		_watched_in_params = _watch_params( _watched_in_params, value, _on_in_param_changed )
		_queue_in_params_changed()

@export var out_params : Array[LoomGraphParameter] = []:
	set(value):
		out_params = value
		_watched_out_params = _watch_params( _watched_out_params, value, _on_out_param_changed )
		_queue_in_params_changed()

signal in_params_changed

# The parameters whose `changed` signal is relayed, so that a parameter dropped
# from a list stops marking this graph as changed.
var _watched_in_params : Array = []
var _watched_out_params : Array = []

func _queue_in_params_changed() -> void:
	if _in_params_changed_queued:
		return
	_in_params_changed_queued = true
	call_deferred("_emit_in_params_changed")

func _emit_in_params_changed() -> void:
	_in_params_changed_queued = false
	in_params_changed.emit()

## Moves the `changed` relay from the `previous` parameters to those in
## `current` and returns the list now watched. Null slots (a freshly added,
## still empty array element) and repeated entries are skipped.
func _watch_params( previous : Array, current : Array, relay : Callable ) -> Array:
	for param in previous:
		if is_instance_valid( param ) and param.changed.is_connected( relay ):
			param.changed.disconnect( relay )
	var watched : Array = []
	for param in current:
		if param is Resource and not param.changed.is_connected( relay ):
			# Deferred: a parameter edited several times in one frame is still
			# being written when its first `changed` fires.
			param.changed.connect( relay, CONNECT_DEFERRED )
			watched.append( param )
	return watched

func _on_in_param_changed() -> void:
	emit_changed()

func _on_out_param_changed() -> void:
	emit_changed()

## The input parameter called `requested_name`, or null.
func findInParamByName( requested_name : String ):
	return _find_param( in_params, requested_name )

## The output parameter called `requested_name`, or null.
func findOutParamByName( requested_name : String ):
	return _find_param( out_params, requested_name )

static func _find_param( params : Array, wanted_name : String ):
	for param in params:
		if param != null and param.name == wanted_name:
			return param
	return null
