@tool
extends LoomNodeBase
## Logging pass-through: writes a line about the incoming data to the output
## log and hands the data on untouched.

## Longer streams are cut to this many values so the log stays readable.
const MAX_PRINTED_VALUES := 100

func _init():
	meta_node = {
		"title": "Print String",
		"aliases": [ "Print String" ],
		"category": "Debug",
		"settings": LoomPrintStringNodeSettings,
		"ins": [ { "label": "In" } ],
		"outs": [ { "label": "Out" } ],
		"tooltip": "Logging pass-through. Prints the values of the chosen attribute to the output log, or the number of points when no attribute is chosen, with the message in front. The input is passed on unchanged.",
	}

func execute( ctx : LoomData.EvaluationContext ):
	var data : LoomData.Data = require_input( 0, ctx, "Input 'In'" )
	if data == null:
		return
	print( _describe( data ) )
	set_output( 0, data )

## The line to log for `data` with the current settings.
func _describe( data : LoomData.Data ) -> String:
	var label : String = settings.prefix_message
	var wanted : String = settings.attribute_to_print
	if wanted == "":
		return "%s: Data size = %d" % [ label, data.size() ]

	var found = data.findStream( wanted )
	if not found:
		return "%s: Stream '%s' not found" % [ label, wanted ]

	var total : int = found.container.size()
	if total <= MAX_PRINTED_VALUES:
		return "%s: Stream '%s' contents: %s" % [ label, wanted, str( found.container ) ]
	var head = found.container.slice( 0, MAX_PRINTED_VALUES )
	return "%s: Stream '%s' contents (first %d of %d): %s ..." % [ label, wanted, MAX_PRINTED_VALUES, total, str( head ) ]
