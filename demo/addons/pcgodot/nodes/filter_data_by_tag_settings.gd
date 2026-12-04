@tool
class_name LoomFilterDataByTagNodeSettings
extends LoomNodeSettings
## Settings of the Filter Data By Tag node.

@export_group("Filter Data By Tag")

## Tags to look for, separated by commas. A data that has at least one of them goes to 'Inside'.
@export var tags: String = ""
## When on, "Tree" and "tree" are different tags. When off, letter case is ignored.
@export var case_sensitive : bool = true

func _init():
	super._init()
	resource_name = "Filter Data By Tag Settings"
