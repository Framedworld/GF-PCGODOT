@tool
class_name LoomBranchNodeSettings
extends LoomNodeSettings
## Settings of the Branch node, which sends its input to output A or output B.

@export_group("Branch")

## On sends the input to output A, off sends it to output B.
@export var branch_value: bool = true
## Take the decision from an attribute of the input instead of from `branch_value`.
@export var use_attribute: bool = false
## Attribute that makes the decision. Used only with `use_attribute`.
@export var attribute_name: String = ""

func _init():
	super._init()
	resource_name = "Branch Settings"

## `attribute_name` is offered as a list of the streams arriving on input 0.
func _get_attribute_selector_props() -> Array[Dictionary]:
	var selector := { "prop": "attribute_name", "port": 0 }
	return [ selector ]
