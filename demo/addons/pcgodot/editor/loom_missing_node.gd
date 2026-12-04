@tool
extends LoomNodeBase
## Stand-in the graph dock builds for a saved node whose template has no node
## script (an addon that is not installed or not registered yet). It keeps the
## saved entry and LoomNodeIO.nodes_as_dict writes it back unchanged, so
## saving the graph loses neither the node, its settings nor its wires. Its
## ports are the ones the saved links use. It never runs: an evaluation
## reports an error for it and its outputs stay empty.

## The node's saved entry (template, settings, args_port...), as loaded.
var missing_entry : Dictionary = {}
## The template that was not found.
var missing_template : String = ""


## Sets up the placeholder for [param template] with [param num_ins] inputs
## and [param num_outs] outputs, keeping a copy of [param entry].
func setup( template : String, entry : Dictionary, num_ins : int, num_outs : int ) -> void:
	missing_template = template
	missing_entry = entry.duplicate( true )
	var ins : Array = []
	for i in range( num_ins ):
		ins.append( { "label": "In %d" % i, "multiple_connections": true } )
	var outs : Array = []
	for i in range( num_outs ):
		outs.append( { "label": "Out %d" % i } )
	meta_node = {
		"title": "Missing: %s" % template,
		"ins": ins,
		"outs": outs,
		"category": "Missing",
		"tooltip": missing_message(),
	}


## Why the node cannot run.
func missing_message() -> String:
	return "Node template '%s' was not found; install or register the addon that provides it. The node and its settings are kept as saved" % missing_template


func run( _ctx : LoomData.EvaluationContext ):
	setError( missing_message() )
