@tool
extends LoomNodeBase

# UE PCG parity: Runtime Quality Select. Forwards the input pin of the current
# quality level when that pin is enabled in the settings, otherwise "Default".
# The level is resolved like Runtime Quality Branch (shared helpers in
# runtime_quality_branch.gd). Like select and select_multi, the selection runs
# once per bulk of the Default pin.

const QualityBranch = preload("res://addons/pcgodot/nodes/runtime_quality_branch.gd")

func _init():
	if not QualityBranch._setting_registered:
		QualityBranch.ensure_project_setting()
	meta_node = {
		"title" : "Runtime Quality Select",
		"settings" : LoomRuntimeQualitySelectNodeSettings,
		"aliases" : ["Runtime Quality Select", "Quality Select", "Scalability Select", "LOD Select"],
		"category" : "ControlFlow",
		"pure" : false,
		"ins" : [{ "label": "Default", "optional": true }, { "label": "Low", "optional": true }, { "label": "Medium", "optional": true }, { "label": "High", "optional": true }, { "label": "Epic", "optional": true }, { "label": "Cinematic", "optional": true }],
		"outs" : [{ "label" : "Out" }],
		"tooltip" : "Forwards the input of the current quality level (Low 0 .. Cinematic 4) when that pin is enabled in the settings,\notherwise the Default input. An enabled but unconnected pin gives an empty output.\nLevel: quality_override, else the runtime parameter \"quality\", else the project setting pcgodot/quality_level (default 0).",
	}

func execute( ctx : LoomData.EvaluationContext ):
	var level := QualityBranch.quality_level( ctx, settings.quality_override )
	var pin := QualityBranch.pin_for_level( level, settings.level_pins() )
	var selected = get_optional_input( pin )
	if not ( selected is LoomData.Data ):
		selected = LoomData.Data.new()
	set_output( 0, selected )
