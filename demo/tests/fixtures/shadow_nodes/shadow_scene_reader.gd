@tool
extends LoomNodeBase

# Test fixture: a project node that reads the scene (meta flag scans_scene). A
# graph that contains it must re-run after scene edits when nested in a subgraph.

func _init():
	meta_node = {
		"title" : "Shadow Scene Reader",
		"category" : "Utility",
		"settings" : LoomNodeSettings,
		"ins" : [],
		"outs" : [{ "label" : "Out" }],
		"scans_scene" : true,
	}
