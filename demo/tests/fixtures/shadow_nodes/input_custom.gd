@tool
extends LoomNodeBase

# Test fixture: a project node whose name uses the reserved "input_" prefix of
# graph parameter nodes. It is rejected when node types are scanned.

func _init():
	meta_node = {
		"title" : "Input Custom",
		"category" : "Utility",
		"settings" : LoomNodeSettings,
		"ins" : [],
		"outs" : [{ "label" : "Out" }],
	}
