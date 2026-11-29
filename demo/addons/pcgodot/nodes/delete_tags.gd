@tool
extends "res://addons/pcgodot/nodes/tags_mutate.gd"
## Strips the tags listed in the settings from the incoming Data and leaves its
## other tags alone.

func _init():
	meta_node = {
		"title" : "Delete Tags",
		"settings" : TagsMutateSettings,
		"ins" : [{ "label": "In" }],
		"outs" : [{ "label" : "Out" }],
		"tooltip" : "Removes the listed tags from the data. Its other tags are kept.",
		"aliases" : ["Delete Tags", "Remove Tags"],
		"category" : "Metadata",
	}

## Always removes: the 'operation' setting is neither read nor forced to
## Remove, because the settings resource may be shared with other nodes or saved.
func execute( ctx : LoomData.EvaluationContext ):
	var source : LoomData.Data = require_input( 0, ctx )
	if source != null:
		_emit_tagged( source, _difference_of( source.tags, _requested_tags() ) )
