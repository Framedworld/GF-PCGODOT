@tool
extends LoomNodeBase
## Counts the points of the input and reports the number as a single Int value.
## The count nodes with other names (Get Points Count and friends) extend this
## script.

func _init():
	meta_node = {
		"title" : "Size",
		"settings" : LoomSizeNodeSettings,
		"aliases" : ["Count", "Num Points"],
		"category" : "Utility",
		"ins" : [{ "label" : "In"}],
		"outs" : [{ "label" : "Size", "data_type" : LoomData.DataType.Int }],
		"tooltip" : "Outputs how many points the input holds, as an Int attribute with one entry.",
	}

func execute(ctx : LoomData.EvaluationContext):
	var counted : LoomData.Data = require_input(0, ctx)
	if counted == null:
		return
	var answer := LoomData.Data.new()
	answer.registerStream(settings.out_name, PackedInt32Array([counted.size()]), LoomData.DataType.Int)
	set_output(0, answer)
