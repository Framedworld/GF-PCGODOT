@tool
extends LoomNodeBase

# Test fixture: a project node named like the stock "grid" node. The stock node
# must win in the editor and at runtime; this one is reported and ignored.

func _init():
	meta_node = {
		"title" : "Shadow Grid",
		"category" : "Utility",
		"settings" : LoomNodeSettings,
		"ins" : [],
		"outs" : [{ "label" : "Out" }],
	}
