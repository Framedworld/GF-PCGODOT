@tool
extends "res://addons/pcgodot/nodes/size.gd"
## The Size node under the name Unreal's PCG uses for it: outputs how many
## points the input has, as one Int.

func _init():
	meta_node = {
		"title" : "Get Points Count",
		"settings" : LoomSizeNodeSettings,
		"ins" : [{ "label" : "In" }],
		"outs" : [{ "label" : "Count", "data_type" : LoomData.DataType.Int }],
		"aliases" : ["Get Points Count", "Points Count"],
		"category" : "Utility",
		"tooltip" : "Same as Size, under its Unreal name. Outputs the number of points as a stream holding one integer.",
	}

func execute( ctx : LoomData.EvaluationContext ):
	# Checked here, before Size does, so that the error names the 'In' port.
	if require_input( 0, ctx, "Input 'In'" ) != null:
		super.execute( ctx )
