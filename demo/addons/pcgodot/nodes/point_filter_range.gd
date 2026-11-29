@tool
extends "res://addons/pcgodot/nodes/attribute_filter_range.gd"
## Attribute Filter Range presented as a point filter. All the logic is
## inherited; only the settings differ, and they start on position.X.

const PointFilterRangeNodeSettings = preload("res://addons/pcgodot/nodes/point_filter_range_settings.gd")

func _init():
	meta_node = {
		"title" : "Point Filter Range",
		"settings" : PointFilterRangeNodeSettings,
		"ins" : [{ "label": "In" }],
		"outs" : [{ "label" : "Inside" }, { "label" : "Outside" }],
		"aliases" : ["Point Filter"],
		"category" : "Filter",
		"tooltip" : "Attribute Filter Range set up for points: it filters on position.X unless told otherwise.\nIn numeric range mode a Vector counts as its length and a Color as the average of its red, green and blue. Turn on 'String Match Mode' to match against a comma-separated list of strings instead.",
	}
