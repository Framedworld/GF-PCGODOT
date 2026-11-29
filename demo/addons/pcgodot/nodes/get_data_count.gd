@tool
extends "res://addons/pcgodot/nodes/size.gd"

func _init():
	meta_node = {
		"title" : "Get Data Count",
		"settings" : SizeNodeSettings,
		"ins" : [{ "label" : "In"}],
		"outs" : [{ "label" : "Count", "data_type" : LoomData.DataType.Int }],
		"aliases" : ["Data Count"],
		"category" : "Utility",
		"tooltip" : "Returns the number of entries in the input data.\nNote: UE's Data Count counts data items in a collection; here every input is a single data, so this returns its entry/point count (same as Get Entries Count / Get Points Count).",
	}

func execute( ctx : LoomData.EvaluationContext ):
	if require_input(0, ctx, "Input 'In'") == null:
		return
	super.execute(ctx)
