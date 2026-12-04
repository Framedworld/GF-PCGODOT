@tool
extends LoomNodeBase
## Guard node: stops the graph with an error when a numeric attribute holds a
## value outside the configured range, otherwise forwards the input as is.

const _CHECKABLE_TYPES : Array = [
	LoomData.DataType.Int,
	LoomData.DataType.Float,
	LoomData.DataType.Bool,
]

func _init():
	meta_node = {
		"title": "Sanity Check Point Data",
		"aliases": [ "Sanity Check Point Data", "Assert", "Validate" ],
		"category": "Debug",
		"settings": LoomSanityCheckNodeSettings,
		"ins": [ { "label": "In" } ],
		"outs": [ { "label": "Out" } ],
		"tooltip": "Reports an error when any point's value of the chosen attribute lies outside the given range.\nThe attribute must be numeric (Int, Float or Bool).\nLeave the attribute name empty to turn the check off and pass the data straight through.",
	}

func execute( ctx : LoomData.EvaluationContext ):
	var data : LoomData.Data = require_input( 0, ctx, "Input 'In'" )
	if data == null:
		return

	var problem : String = _find_problem( data, settings.attribute_name )
	if problem != "":
		setError( problem )
		return
	set_output( 0, data )

## Returns the error text for the first violation, or "" when `data` passes.
func _find_problem( data : LoomData.Data, attribute : String ) -> String:
	if attribute == "":
		return ""

	var checked = data.findStream( attribute )
	if checked == null:
		return "Sanity check failed: Attribute '%s' not found" % attribute
	if not _CHECKABLE_TYPES.has( checked.data_type ):
		return "Sanity check failed: Attribute '%s' is not numeric (Int/Float/Bool), nothing can be validated" % attribute

	var lowest : float = settings.min_value
	var highest : float = settings.max_value
	var values = checked.container
	for element in values.size():
		var raw = values[element]
		if not ( raw is int or raw is float ):
			continue
		var number := float( raw )
		if number < lowest or number > highest:
			return "Sanity check failed: Element %d has value %f, which is outside range [%f, %f]" % [ element, number, lowest, highest ]
	return ""
