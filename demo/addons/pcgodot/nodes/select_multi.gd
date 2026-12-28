@tool
extends LoomNodeBase
## Forwards one of its four inputs. The input number comes from a setting or
## from the first value of an attribute, and holds for the whole evaluation.

const _INPUT_COUNT : int = 4

func _init():
	meta_node = {
		"title" : "Select (Multi)",
		"settings" : LoomSelectMultiNodeSettings,
		"aliases" : ["Select (Multi)", "Select (Integer)"],
		"category" : "ControlFlow",
		"ins" : [{ "label": "In 0" }, { "label": "In 1" }, { "label": "In 2" }, { "label": "In 3" }],
		"outs" : [{ "label" : "Out" }],
		"tooltip" : "Passes one of up to 4 inputs on to the output, chosen by an index setting or attribute.\nThe choice is made once per evaluation, not per point: in attribute mode only the first value of the attribute is used,\nread from the first connected input that has the attribute.\nAn index outside 0..3 is clamped to that range.",
	}

## Only the input the setting picks is needed; an attribute can pick any.
func is_input_required( port : int ) -> bool:
	if settings.use_attribute and settings.attribute_name != "":
		return false
	return port == clampi( settings.index, 0, _INPUT_COUNT - 1 )

func execute( _ctx : LoomData.EvaluationContext ):
	var slot : int = settings.index
	var column = _index_stream()
	if column != null:
		var head = column.container[ 0 ]
		var is_text : bool = head is String or head is StringName
		if head is bool or head is int or head is float:
			slot = int( head )
		elif is_text and String( head ).strip_edges().is_valid_float():
			slot = int( String( head ).strip_edges().to_float() )
		elif is_text:
			setError( "Attribute '%s' holds the text '%s', which is not an index; Select (Multi) needs a number" % [ settings.attribute_name, head ] )
			return
		else:
			setError( "Attribute '%s' is %s; Select (Multi) needs a numeric attribute" % [
				settings.attribute_name, LoomData._data_type_label( column.data_type ) ] )
			return
	slot = clampi( slot, 0, _INPUT_COUNT - 1 )

	var chosen = get_optional_input( slot )
	# An unconnected slot still produces an output, just an empty one.
	set_output( 0, chosen if chosen != null else LoomData.Data.new() )

## The index attribute of the lowest-numbered input that has a value in it.
## Null means the `index` setting applies: attribute mode is off, or no input
## has a value.
func _index_stream():
	if settings.use_attribute and settings.attribute_name != "":
		for port in _INPUT_COUNT:
			var candidate = get_optional_input( port )
			if not candidate:
				continue
			var column = candidate.findStream( settings.attribute_name )
			if column and column.container.size() > 0:
				return column
	return null
