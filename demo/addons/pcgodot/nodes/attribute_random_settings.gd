@tool
class_name LoomAttributeRandomNodeSettings
extends LoomNodeSettings
## Settings of the Attribute Random node, which gives every point a random
## number (or its own index) in an attribute.

@export_group("Attribute Random")
## Attribute that receives the values. It is created when the input lacks it.
@export var attribute_name: String = "random_attr"

enum eType {
	## The values are decimal numbers.
	Float,
	## The values are whole numbers.
	Int,
}
## Whether the attribute is made of Float or Int values.
@export var data_type: eType = eType.Float

## Lower limit of the random values.
@export var min_value: float = 0.0
## Upper limit of the random values.
@export var max_value: float = 1.0

## On: no random numbers; each point gets its position in the list (0, 1, 2, ...) as value.
@export var use_index_as_value: bool = false

func _init():
	super._init()
	resource_name = "Attribute Random Settings"
