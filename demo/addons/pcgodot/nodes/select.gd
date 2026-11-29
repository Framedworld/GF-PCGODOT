@tool
extends LoomNodeBase
## Forwards one of its two inputs, A or B. The choice comes from a setting or
## from the first value of an attribute, and holds for the whole evaluation.

## Texts that count as "true" when the driving attribute is not a number.
const _TRUE_WORDS : PackedStringArray = [ "true", "1", "yes" ]

func _init():
	meta_node = {
		"title" : "Select",
		"settings" : SelectNodeSettings,
		"aliases" : ["Select"],
		"category" : "ControlFlow",
		"ins" : [{ "label": "In A" }, { "label": "In B" }],
		"outs" : [{ "label" : "Out" }],
		"tooltip" : "Passes input A or input B on to the output, chosen by a Boolean setting or attribute.\nThe choice is made once per evaluation, not per point: in attribute mode only the first value of the attribute is used,\nread from input A when it is connected and from input B otherwise.",
	}

func execute( _ctx : LoomData.EvaluationContext ):
	var candidates : Array = [ get_optional_input( 0 ), get_optional_input( 1 ) ]
	var chosen : LoomData.Data = candidates[ 1 if _wants_b( candidates ) else 0 ]
	# An unconnected choice still produces an output, just an empty one.
	set_output( 0, chosen if chosen != null else LoomData.Data.new() )

## True when B is to be forwarded. The attribute, when enabled and readable,
## overrides the `select_b` setting.
func _wants_b( candidates : Array ) -> bool:
	if not settings.use_attribute or settings.attribute_name == "":
		return settings.select_b

	# Only one input is consulted: A when present, otherwise B.
	var provider : LoomData.Data = candidates[ 0 ] if candidates[ 0 ] else candidates[ 1 ]
	if not provider:
		return settings.select_b
	var column = provider.findStream( settings.attribute_name )
	if not column or column.container.size() == 0:
		return settings.select_b

	var head = column.container[ 0 ]
	match typeof( head ):
		TYPE_BOOL, TYPE_INT, TYPE_FLOAT:
			return bool( head )
	return _TRUE_WORDS.has( str( head ).strip_edges().to_lower() )
