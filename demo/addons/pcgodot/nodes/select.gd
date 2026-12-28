@tool
extends LoomNodeBase
## Forwards one of its two inputs, A or B. The choice comes from a setting or
## from the first value of an attribute, and holds for the whole evaluation.

## Texts that count as "true" when the driving attribute is a String (the same
## words Branch accepts).
const _TRUE_WORDS : PackedStringArray = [ "true", "1", "yes", "on" ]

func _init():
	meta_node = {
		"title" : "Select",
		"settings" : LoomSelectNodeSettings,
		"aliases" : ["Select"],
		"category" : "ControlFlow",
		"ins" : [{ "label": "In A" }, { "label": "In B" }],
		"outs" : [{ "label" : "Out" }],
		"tooltip" : "Passes input A or input B on to the output, chosen by a Boolean setting or attribute.\nThe choice is made once per evaluation, not per point: in attribute mode only the first value of the attribute is used,\nread from input A, or from input B when A is not connected or does not have the attribute.",
	}

## Only the input the setting picks is needed; an attribute can pick either.
func is_input_required( port : int ) -> bool:
	if settings.use_attribute and settings.attribute_name != "":
		return false
	return port == ( 1 if settings.select_b else 0 )

func execute( _ctx : LoomData.EvaluationContext ):
	var candidates : Array = [ get_optional_input( 0 ), get_optional_input( 1 ) ]

	var wants_b : bool = settings.select_b
	if settings.use_attribute and settings.attribute_name != "":
		var column = _deciding_stream( candidates )
		if column != null:
			var head = column.container[ 0 ]
			if head is bool or head is int or head is float:
				wants_b = bool( head )
			elif head is String or head is StringName:
				wants_b = _TRUE_WORDS.has( String( head ).strip_edges().to_lower() )
			else:
				setError( "Attribute '%s' is %s; Select needs a Bool, Int, Float or String attribute" % [
					settings.attribute_name, LoomData._data_type_label( column.data_type ) ] )
				return

	var chosen : LoomData.Data = candidates[ 1 if wants_b else 0 ]
	# An unconnected choice still produces an output, just an empty one.
	set_output( 0, chosen if chosen != null else LoomData.Data.new() )

## The stream that makes the choice: the attribute of input A, or that of
## input B when A is not connected, lacks the attribute or has no value in it.
## Null when neither input can provide a value, and the `select_b` setting
## then applies.
func _deciding_stream( candidates : Array ):
	for candidate in candidates:
		if not candidate:
			continue
		var column = candidate._findStreamQuiet( settings.attribute_name )
		if column != null and column.container.size() > 0:
			return column
	return null
