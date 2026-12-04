@tool
class_name LoomInputNodeSettings
extends LoomNodeSettings

@export_group("Input")

## The name of the input port/resource parameter.
@export var name : String = "in_val"
## The data type expected for this input.
@export var data_type : LoomData.DataType = LoomData.DataType.Float

func _init():
	super._init()
	resource_name = "Input"
