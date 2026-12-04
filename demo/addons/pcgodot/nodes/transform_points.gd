@tool
extends "res://addons/pcgodot/nodes/transform.gd"
## The Transform node under the name Godot users search for. Only the title and
## description differ; all behaviour is inherited.

func _init():
	meta_node = {
		"title" : "Transform Points",
		"category" : "Spatial",
		"settings" : LoomTransformNodeSettings,
		"ins" : [{ "label": "In" }],
		"outs" : [{ "label" : "Out" }],
		"tooltip" : "Same node as Transform, listed under a Godot-style name for point data.",
	}
