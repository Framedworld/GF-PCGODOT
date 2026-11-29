@tool
extends LoomNodeSettings
## Settings shared by the Tags node and by Add Tags, Delete Tags and Replace
## Tags (those three ignore `operation`).

@export_group("Tags")

enum eOperation {
	## Append the listed tags to the ones the data already has.
	Add,
	## Take the listed tags away from the data.
	Remove,
	## Drop the tags of the data and use the listed ones instead.
	Replace,
}

## What the Tags node does with the listed tags.
@export var operation : eOperation = eOperation.Add
## The tags, separated by commas. Spaces around a tag are ignored.
@export var tags_csv : String = ""
## When on, "Tree" and "tree" are different tags. When off, letter case is ignored.
@export var case_sensitive : bool = false

func _init():
	super._init()
	resource_name = "Tags Mutate Settings"
