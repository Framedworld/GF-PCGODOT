@tool
extends "res://addons/pcgodot/nodes/size.gd"
## The Size node offered as 'Get Data Count'. An input here is always one Data,
## so what gets counted is its entries, not a number of Data objects.

func _init():
	meta_node = {
		"title" : "Get Data Count",
		"settings" : LoomSizeNodeSettings,
		"ins" : [{ "label" : "In"}],
		"outs" : [{ "label" : "Count", "data_type" : LoomData.DataType.Int }],
		"aliases" : ["Data Count"],
		"category" : "Utility",
		"tooltip" : "Outputs how many entries the input data has.\nNote: in Unreal, Data Count is the number of data items in a collection. Here an input is always a single data, so the result is its number of entries (points), the same as Get Entries Count and Get Points Count.",
	}

func execute( ctx : LoomData.EvaluationContext ):
	var has_input : bool = require_input( 0, ctx, "Input 'In'" ) != null
	# With no input the guard above has already reported it under this node's
	# port label; Size must not run and report it a second time.
	if has_input:
		super.execute( ctx )
