@tool
extends "res://addons/pcgodot/nodes/size.gd"
## The Size node offered as 'Get Entries Count': outputs how many entries
## (rows) the input has, as one Int.

func _init():
	meta_node = {
		"title" : "Get Entries Count",
		"settings" : LoomSizeNodeSettings,
		"ins" : [{ "label" : "In"}],
		"outs" : [{ "label" : "Count", "data_type" : LoomData.DataType.Int }],
		"aliases" : ["Entries Count"],
		"category" : "Utility",
		"tooltip" : "Outputs how many entries the input data has. Get Data Count and Get Points Count give the same result.",
	}

func execute( ctx : LoomData.EvaluationContext ):
	# The counting is inherited; this check only makes a missing input be
	# reported with the label of the 'In' port.
	if require_input( 0, ctx, "Input 'In'" ) == null:
		return
	super.execute( ctx )
