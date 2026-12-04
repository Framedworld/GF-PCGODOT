@tool
class_name LoomSequenceSampleNodeSettings
extends LoomNodeSettings

@export_group("Sequence Sample")

## Index of the first element taken. Negative values count back from the end.
@export var start : int = 0
## How many elements to take at most. Zero or less means no limit.
@export var count : int = 0
## Index distance between two taken elements. Negative walks backwards; zero takes nothing.
@export var step : int = 1

func _init():
	super._init()
	resource_name = "Sequence Sample Settings"
