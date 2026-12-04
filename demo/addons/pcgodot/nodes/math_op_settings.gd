@tool
class_name LoomMathOpNodeSettings
extends LoomNodeSettings
## Settings of the Math node.

@export_group("Math Op")

# Saved as numbers: new operations go at the end.
enum eOperation {
	## A + B.
	Add,
	## A - B.
	Substract,
	## A * B.
	Multiply,
	## A / B. Dividing by zero is an error.
	Divide,
	## -A.
	Negate,
	## A without its sign.
	Absolute,
	## A limited to the range 0..1.
	Saturate,
	## A rounded down, still a float.
	Floor,
	## A rounded down, as an integer.
	FloorAsInt,
	## Floating-point remainder of A / B.
	Modulo,
	## Remainder of A / B after both are truncated to integers.
	ModuloInt,
	## The part of A after the decimal point.
	Frac,
	## The larger of A and B.
	Max,
	## The smaller of A and B.
	Min,
	## 1 - A.
	OneMinus,
	## A to the power of B.
	Pow,
	## A rounded to the nearest whole number.
	Round,
	## -1, 0 or 1 according to the sign of A.
	Sign,
	## Square root of A (0 for negative A).
	Sqrt,
}

## Operations computed from A alone.
const _ONE_OPERAND : Array[int] = [
	eOperation.Negate,
	eOperation.Absolute,
	eOperation.Saturate,
	eOperation.Floor,
	eOperation.FloorAsInt,
	eOperation.Frac,
	eOperation.OneMinus,
	eOperation.Round,
	eOperation.Sign,
	eOperation.Sqrt,
]

## What to compute.
@export var operation : eOperation = eOperation.Add:
	set(value):
		if operation != value:
			operation = value
			# The inspector hides operand B for one-operand operations.
			notify_property_list_changed()

## Operand A: an attribute of input A. A component such as position.x works.
@export var in_nameA : String = "@last"
## Operand B: an attribute of input B, or a plain number such as 2.5.
@export var in_nameB : String = "@last"
## Attribute that receives the result. May name a component (position.y).
@export var out_name : String

func _init():
	super._init()
	resource_name = "Math Op"

## True when the chosen operation ignores operand B.
func isSingleArgument( ) -> bool:
	return _ONE_OPERAND.has( int( operation ) )

func exposeParam( name : String ) -> bool:
	return name != "in_nameB" or not isSingleArgument()
