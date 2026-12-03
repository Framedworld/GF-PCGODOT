@tool
extends LoomNodeBase
## Routes a whole Data by its tags: to 'Inside' when it carries at least one of
## the tags listed in the settings, to 'Outside' when it carries none.

func _init():
	meta_node = {
		"title" : "Filter Data By Tag",
		"settings" : FilterDataByTagNodeSettings,
		"ins" : [{ "label": "In" }],
		"outs" : [{ "label" : "Inside" }, { "label" : "Outside" }],
		"aliases" : ["Filter Data By Tag"],
		"category" : "Filter",
		"tooltip" : "Sends the data to 'Inside' or 'Outside' depending on its tags. Give the tags to look for as a comma-separated list.\nOne matching tag is enough: the data goes to 'Inside' when it has ANY of the listed tags (OR logic).",
	}

func execute( ctx : LoomData.EvaluationContext ):
	var source : LoomData.Data = require_input( 0, ctx, "Input 'In'" )
	if source == null:
		return

	var wanted : Dictionary = _wanted_tags()
	if wanted.is_empty():
		setError( "tags is empty — set the comma-separated tag list to filter by" )
		return

	var inside_port : int = 1
	for tag in source.tags:
		if wanted.has( tag ):
			inside_port = 0
			break
	# The data is passed through whole; the other output gets an empty Data.
	for port in 2:
		set_output( port, source if port == inside_port else LoomData.Data.new() )

## The tags of the settings as a set: trimmed, blanks dropped. Matching is
## exact, including letter case.
func _wanted_tags() -> Dictionary:
	var wanted := {}
	for piece in settings.tags.split( "," ):
		var tag : String = piece.strip_edges()
		if not tag.is_empty():
			wanted[ tag ] = true
	return wanted
