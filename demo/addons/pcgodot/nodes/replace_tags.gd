@tool
extends "res://addons/pcgodot/nodes/tags_mutate.gd"
## Discards the tags of the incoming Data and gives it the list from the
## settings instead.

func _init():
	meta_node = {
		"title" : "Replace Tags",
		"settings" : TagsMutateSettings,
		"ins" : [{ "label": "In" }],
		"outs" : [{ "label" : "Out" }],
		"aliases" : ["Replace Tags"],
		"category" : "Metadata",
		"tooltip" : "Throws away the tags of the data and sets the listed tags instead.\nThis node always replaces, whatever the 'operation' setting says.",
	}

## Always replaces: the 'operation' setting is neither read nor forced to
## Replace, because the settings resource may be shared with other nodes or saved.
func execute( ctx : LoomData.EvaluationContext ):
	var source : LoomData.Data = require_input( 0, ctx )
	if source != null:
		_emit_tagged( source, _requested_tags() )
