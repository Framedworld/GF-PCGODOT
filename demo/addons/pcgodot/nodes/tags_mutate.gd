@tool
extends LoomNodeBase
## Edits the tag list of the incoming Data: adds tags, removes tags or swaps the
## whole list, as chosen in the settings. Add Tags, Delete Tags and Replace Tags
## extend this script and reuse its helpers with a fixed operation.

const TagsMutateSettings = preload("res://addons/pcgodot/nodes/tags_mutate_settings.gd")

func _init():
	meta_node = {
		"title" : "Tags",
		"category" : "Metadata",
		"settings" : TagsMutateSettings,
		"ins" : [{ "label": "In" }],
		"outs" : [{ "label" : "Out" }],
		"tooltip" : "Changes the tags of the data: adds tags, removes tags, or replaces the whole tag list.",
	}

func execute( _ctx : LoomData.EvaluationContext ):
	var source : LoomData.Data = get_input( 0 )
	if source == null:
		setError( "Input not found" )
		return

	var requested : PackedStringArray = _requested_tags()
	var result : PackedStringArray
	match settings.operation:
		TagsMutateSettings.eOperation.Add:
			result = _union_of( source.tags, requested )
		TagsMutateSettings.eOperation.Remove:
			result = _difference_of( source.tags, requested )
		TagsMutateSettings.eOperation.Replace:
			result = requested
		_:
			result = source.tags.duplicate()
	_emit_tagged( source, result )

## The form under which two tags are compared: the tag itself, or its lower-case
## version when the settings ask for case-insensitive matching.
func _compare_key( tag : String ) -> String:
	return tag if settings.case_sensitive else tag.to_lower()

## The tags typed in the settings, trimmed, without blanks and without repeats
## (the first spelling of a repeated tag is the one kept).
func _requested_tags() -> PackedStringArray:
	var listed := PackedStringArray()
	var known := {}
	for piece in settings.tags_csv.split( "," ):
		var tag : String = piece.strip_edges()
		if tag.is_empty():
			continue
		var key := _compare_key( tag )
		if not known.has( key ):
			known[ key ] = true
			listed.append( tag )
	return listed

## `current` followed by the tags of `extra` it does not hold yet.
func _union_of( current : PackedStringArray, extra : PackedStringArray ) -> PackedStringArray:
	var combined : PackedStringArray = current.duplicate()
	var known := {}
	for tag in current:
		known[ _compare_key( tag ) ] = true
	for tag in extra:
		var key := _compare_key( tag )
		if not known.has( key ):
			known[ key ] = true
			combined.append( tag )
	return combined

## The tags of `current` that are not listed in `unwanted`, in their order.
func _difference_of( current : PackedStringArray, unwanted : PackedStringArray ) -> PackedStringArray:
	var banned := {}
	for tag in unwanted:
		banned[ _compare_key( tag ) ] = true
	var survivors := PackedStringArray()
	for tag in current:
		if not banned.has( _compare_key( tag ) ):
			survivors.append( tag )
	return survivors

## Outputs a copy of `source` carrying `tags`. The input is never modified:
## other nodes may be reading the same Data.
func _emit_tagged( source : LoomData.Data, tags : PackedStringArray ) -> void:
	var copy : LoomData.Data = source.duplicate()
	copy.tags = tags
	set_output( 0, copy )
