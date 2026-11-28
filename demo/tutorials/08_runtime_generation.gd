extends Node3D
## Tutorial 8: drive a graph from code.
##
## The PCG node generates once on _ready. This script then regenerates it every
## two seconds with a new seed and a new value for the "rows" runtime parameter,
## which the Grid node reads through its bindings ({ "x": "rows", "z": "rows" }).

@onready var pcg : FlowGraphNode3D = $PCG

var _round := 0

func _ready() -> void:
	pcg.generated.connect(_on_generated)
	var timer := Timer.new()
	timer.wait_time = 2.0
	timer.timeout.connect(_regenerate)
	add_child(timer)
	timer.start()

func _regenerate() -> void:
	_round += 1
	pcg.seed = _round                      # a non-zero seed reseeds every node
	pcg.regenerate({}, { "rows": 4 + _round % 6 })   # cleanup() + generate()

func _on_generated(outputs: Dictionary) -> void:
	if not pcg.last_errors.is_empty():
		push_warning(str(pcg.last_errors))
		return
	if outputs.has("points"):
		print("Generated %d points" % outputs["points"].size())
