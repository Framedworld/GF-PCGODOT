@tool
extends LoomNodeBase
class_name LoomNodeDebug

func _init():
	meta_node = {
		"title" : "Debug",
		"category" : "Debug",
		"settings" : LoomNodeSettings,
		"ins" : [{ "label" : "In" }],
		"outs" : [{ "label" : "Out" }],
		"is_final" : true,
		"tooltip" : "Forces the visualization of the debug node. Used when some specific values are required in the debug options.",
	}

func execute( ctx : LoomData.EvaluationContext ):
	var in_data = get_input( 0 )
	settings.debug_enabled = true
	set_output(0, in_data)
