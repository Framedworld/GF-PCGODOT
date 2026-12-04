@tool
class_name LoomMakeVectorNodeSettings
extends LoomNodeSettings
## Settings of the Make Vector node: the three components (each can also be
## fed through a port of the node) and the name of the output stream.

@export_group("Make Vector")

## X component of the vector.
@export var x : float
## Y component of the vector.
@export var y : float
## Z component of the vector.
@export var z : float

# Marker read by the node: the properties declared after it get no input port.
var HiddenFromThisPoint := true
## Name of the stream that holds the vector in the output.
@export var out_name : String = "Vector"

func _init():
	super._init()
	resource_name = "Make Vector Settings"
