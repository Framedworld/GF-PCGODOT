@tool
extends LoomNodeBase
## Forwards one of its four inputs. The input number comes from a setting or
## from the first value of an attribute, and holds for the whole evaluation.

const _INPUT_COUNT : int = 4

func _init():
	meta_node = {
		"title" : "Select (Multi)",
		"settings" : SelectMultiNodeSettings,
		"aliases" : ["Select (Multi)", "Select (Integer)"],
		"category" : "ControlFlow",
		"ins" : [{ "label": "In 0" }, { "label": "In 1" }, { "label": "In 2" }, { "label": "In 3" }],
		"outs" : [{ "label" : "Out" }],
		"tooltip" : "Passes one of up to 4 inputs on to the output, chosen by an index setting or attribute.\nThe choice is made once per evaluation, not per point: in attribute mode only the first value of the attribute is used,\nread from the first connected input that has the attribute.\nAn index outside 0..3 is clamped to that range.",
	}

func execute( _ctx : LoomData.EvaluationContext ):
	var slot : int = settings.index
	var found : Array = _first_attribute_value()
	if not found.is_empty():
		slot = int( found[ 0 ] )
	slot = clampi( slot, 0, _INPUT_COUNT - 1 )

	var chosen = get_optional_input( slot )
	# An unconnected slot still produces an output, just an empty one.
	set_output( 0, chosen if chosen != null else LoomData.Data.new() )

## The first value of the index attribute, wrapped in a one-element array, read
## from the lowest-numbered input able to provide one. An empty array means the
## `index` setting applies: attribute mode is off, or no input has a value.
func _first_attribute_value() -> Array:
	if settings.use_attribute and settings.attribute_name != "":
		for port in _INPUT_COUNT:
			var candidate = get_optional_input( port )
			if not candidate:
				continue
			var column = candidate.findStream( settings.attribute_name )
			if column and column.container.size() > 0:
				return [ column.container[ 0 ] ]
	return []
