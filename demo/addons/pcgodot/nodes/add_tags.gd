@tool
extends "res://addons/pcgodot/nodes/tags_mutate.gd"
## Appends the tags listed in the settings to the incoming Data, skipping the
## ones it already has.

func _init():
	meta_node = {
		"title" : "Add Tags",
		"settings" : TagsMutateSettings,
		"ins" : [{ "label": "In" }],
		"outs" : [{ "label" : "Out" }],
		"tooltip" : "Adds the listed tags to the data. Tags it already has are not repeated.",
		"aliases" : ["Add Tags"],
		"category" : "Metadata",
	}

## The 'operation' setting is not consulted, and not written either: the
## settings resource can be shared or saved, so this node must not change it.
func execute( ctx : LoomData.EvaluationContext ):
	var source : LoomData.Data = require_input( 0, ctx )
	if source != null:
		_emit_tagged( source, _union_of( source.tags, _requested_tags() ) )
