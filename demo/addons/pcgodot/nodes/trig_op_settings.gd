@tool
extends LoomNodeSettings
## Settings of the Trig Op node: the function, operand A and, for Atan2 only,
## operand B (an attribute or a constant).

@export_group("Trig Op")

enum eOperation {
	## Sine of A. A is an angle in radians.
	Sin,
	## Cosine of A. A is an angle in radians.
	Cos,
	## Tangent of A. A is an angle in radians.
	Tan,
	## Arc sine of A, in radians. A is first clamped to [-1, 1].
	Asin,
	## Arc cosine of A, in radians. A is first clamped to [-1, 1].
	Acos,
	## Arc tangent of A, in radians.
	Atan,
	## Angle of the point (x = B, y = A), in radians: atan2(A, B).
	Atan2,
	## Converts A from degrees to radians.
	DegToRad,
	## Converts A from radians to degrees.
	RadToDeg,
}

## The function to apply.
@export var operation : eOperation = eOperation.Sin:
	set(value):
		if operation != value:
			operation = value
			# Only Atan2 has an operand B, so the visible properties change.
			notify_property_list_changed()
## Attribute used as operand A: a number (Bool, Int, Int64, Float, Double), or a Vector2, Vector or Vector4 handled component by component.
@export var in_nameA : String = "@last"
## Attribute used as operand B, the x of Atan2. Looked up on In B when it is connected and has the attribute, otherwise on In A.
@export var in_nameB : String = "@last"
## On: operand B is `constant_b`. Off: operand B is the `in_nameB` attribute.
@export var use_constant_b : bool = false:
	set(value):
		if use_constant_b != value:
			use_constant_b = value
			# Swaps which of in_nameB and constant_b is shown.
			notify_property_list_changed()
## Operand B when `use_constant_b` is on.
@export var constant_b : float = 1.0
## Attribute that receives the result. "@Source" overwrites operand A.
@export var out_name : String = "trig"

func _init():
	super._init()
	resource_name = "Trig Op"

## Shows the operand B properties only for Atan2, and of those only the ones
## that apply to the attribute / constant choice.
func exposeParam( param_name : String ) -> bool:
	var takes_b : bool = operation == eOperation.Atan2
	match param_name:
		"use_constant_b":
			return takes_b
		"constant_b":
			return takes_b and use_constant_b
		"in_nameB":
			return takes_b and not use_constant_b
	return true

func _get_attribute_selector_props() -> Array[Dictionary]:
	var selectors : Array[Dictionary] = []
	for property in [ "in_nameA", "in_nameB" ]:
		selectors.append( { "prop": property, "port": 0 } )
	return selectors
