@tool
extends LoomNodeBase
class_name LoomNodeDebug
## Pass-through that keeps its own debug drawing switched on, so the data
## flowing through it is always visualised with this node's debug options.

func _init():
	meta_node = {
		"title": "Debug",
		"category": "Debug",
		"settings": LoomNodeSettings,
		"ins": [ { "label": "In" } ],
		"outs": [ { "label": "Out" } ],
		"is_final": true,
		"tooltip": "Always shows its input in the debug view. Use it when the data should be drawn with particular debug options set on this node.",
	}

func execute( _ctx : LoomData.EvaluationContext ):
	var incoming = get_input( 0 )
	# Re-armed on every run: the flag is what makes the editor draw this node.
	settings.debug_enabled = true
	set_output( 0, incoming )
