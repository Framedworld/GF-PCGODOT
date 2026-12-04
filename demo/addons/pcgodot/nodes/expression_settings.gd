@tool
class_name LoomExpressionNodeSettings
extends LoomNodeSettings
## Settings of the Expression node.

@export_group("Expression")

## Expression evaluated for every point, in Godot Expression syntax, for
## example 'density * 2.0 + position.y'.
@export var expression : String
## Attribute that receives the result.
@export var out_name : String = "expr"
## When on, an attribute name stands for the whole array instead of the current
## point's value, so other points can be read: position[Index - 1].
@export var expose_arrays : bool = false
## Extra named values the expression can use. Each one also shows up as an
## input port of the node.
@export var args : Dictionary = {}

func _init():
	super._init()
	resource_name = "Expression"
