@tool
# FROZEN COPY of res://addons/pcgodot/nodes/make_bounds.gd at commit 17c4524 (before
# WP2 spatial data). Loaded lazily (this folder is .gdignore-d, like tests/evaluator/probe_nodes) by
# tests/spatial/spatial_legacy_paths_test.gd to prove the
# current node produces byte-identical output for point inputs and default
# settings. Never edit; never register as a template.
extends LoomNodeBase

const LoomMakeBoundsNodeSettings = preload("res://addons/pcgodot/nodes/make_bounds_settings.gd")

func _init():
	meta_node = {
		"title" : "Make Bounds",
		"settings" : LoomMakeBoundsNodeSettings,
		"ins" : [],
		"outs" : [{ "label" : "Out" }],
		"aliases" : ["Get Bounds"],
		"category" : "Spatial",
		"tooltip" : "Generates a single bounding point at center with size.\nUse as the bounds input of nodes like Grid Fill Bounds or Difference.",
	}

func execute( ctx : LoomData.EvaluationContext ):
	var out_data := LoomData.Data.new()
	out_data.addCommonStreams(1)
	
	var spos = out_data.getVector3Container(LoomData.AttrPosition)
	var ssize = out_data.getVector3Container(LoomData.AttrSize)
	
	var sz = getSettingValue(ctx, "size", Vector3(48.0, 1.0, 48.0))
	var c = getSettingValue(ctx, "center", Vector3.ZERO)
	
	spos[0] = c
	ssize[0] = sz
	
	set_output(0, out_data)
