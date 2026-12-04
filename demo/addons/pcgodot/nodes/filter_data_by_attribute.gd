@tool
extends LoomNodeBase
## Routes a whole Data by its schema: to 'Inside' when it has a stream with the
## name given in the settings, to 'Outside' when it does not.

func _init():
	meta_node = {
		"title" : "Filter Data By Attribute",
		"settings" : LoomFilterDataByAttributeNodeSettings,
		"ins" : [{ "label": "In" }],
		"outs" : [{ "label" : "Inside" }, { "label" : "Outside" }],
		"aliases" : ["Filter Data By Attribute"],
		"category" : "Filter",
		"tooltip" : "Sends the data to 'Inside' when it has the named attribute and to 'Outside' when it does not.\nThe name can be a stream, a per-data attribute (name or @data.name) or a component such as position.x.",
	}

func execute( ctx : LoomData.EvaluationContext ):
	var source : LoomData.Data = require_input( 0, ctx, "Input 'In'" )
	if source == null:
		return

	var wanted : String = settings.attribute_name
	if wanted == "":
		setError( "attribute_name is empty — set the attribute to filter by" )
		return

	# Only the presence of the attribute counts, not its values. The data is
	# passed through whole; the other output gets an empty Data.
	var inside_port : int = 0 if _has_attribute( source, wanted ) else 1
	for port in 2:
		set_output( port, source if port == inside_port else LoomData.Data.new() )

## True when `selector` names something `data` holds: a stream, a per-data
## attribute (as "@data.<name>" or by its bare name), or anything else the
## attribute selectors resolve, such as a component ("position.x").
static func _has_attribute( data : LoomData.Data, selector : String ) -> bool:
	if data.hasStream( selector ) or data.data_attrs.has( selector ):
		return true
	return data._findStreamQuiet( selector ) != null
