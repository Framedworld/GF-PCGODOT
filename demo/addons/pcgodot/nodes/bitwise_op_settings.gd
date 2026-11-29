@tool
extends LoomNodeSettings
## Settings of the Bitwise Op node: the operation, its two integer operands
## (B can be an attribute or a constant) and the type of the result.

@export_group("Bitwise Op")

enum eOperation {
	## Bits set in both A and B (A & B).
	And,
	## Bits set in A, in B or in both (A | B).
	Or,
	## Bits set in exactly one of A and B (A ^ B).
	Xor,
	## Every bit of A inverted (~A). B is not used.
	Not,
	## A moved left by B bits (A << B).
	ShiftLeft,
	## A moved right by B bits, keeping the sign (A >> B, arithmetic shift).
	ShiftRight,
}

enum eOutputType {
	## Int64 if A or B is Int64, otherwise Int (Unreal computes in 64 bits).
	SameAsInput,
	## Int: only the low 32 bits of the result are kept.
	Int,
	## Int64: the full 64-bit result.
	Int64,
}

## The operation to apply.
@export var operation : eOperation = eOperation.And:
	set(value):
		if operation != value:
			operation = value
			# Not has no operand B, so the visible properties change.
			notify_property_list_changed()
## Attribute used as operand A. It must be Bool, Int or Int64.
@export var in_nameA : String = "@last"
## Attribute used as operand B. Looked up on In B when it is connected and has the attribute, otherwise on In A.
@export var in_nameB : String = "@last"
## On: operand B is `constant_b`. Off: operand B is the `in_nameB` attribute.
@export var use_constant_b : bool = true:
	set(value):
		if use_constant_b != value:
			use_constant_b = value
			# Swaps which of in_nameB and constant_b is shown.
			notify_property_list_changed()
## Operand B when `use_constant_b` is on.
@export var constant_b : int = 1
## Integer width of the result.
@export var output_type : eOutputType = eOutputType.SameAsInput
## Attribute that receives the result. "@Source" overwrites operand A.
@export var out_name : String = "bitwise"

func _init():
	super._init()
	resource_name = "Bitwise Op"

## Shows only the operand B properties that apply to the current choices.
func exposeParam( param_name : String ) -> bool:
	var takes_b : bool = operation != eOperation.Not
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
