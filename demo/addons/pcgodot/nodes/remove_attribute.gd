@tool
extends LoomNodeBase
## Drops streams from the incoming Data: either the ones named in the settings,
## or (keep mode) every stream that is not named there.

func _init():
	meta_node = {
		"title" : "Remove Attributes",
		"settings" : LoomRemoveAttributeNodeSettings,
		"ins" : [{"label": "In" }],
		"outs" : [{ "label" : "Out" }],
		"aliases" : ["Delete Attributes"],
		"category" : "Metadata",
		"tooltip" : "Deletes the listed streams from the input data. A name must match a stream name exactly.\nIn keep mode the list is what survives: every other stream is deleted, and that includes position, rotation and size when they are not listed.",
	}

func execute( ctx : LoomData.EvaluationContext ):
	var source : LoomData.Data = require_input( 0, ctx )
	if source == null:
		return

	var result : LoomData.Data = source.duplicate()
	for stream_key in _doomed_streams( result ):
		result.delStream( stream_key )
	set_output( 0, result )

## The stream names to delete from `data`. Names that match no stream are
## harmless: deleting them does nothing.
func _doomed_streams( data : LoomData.Data ) -> Array:
	if not settings.keep_selected_attributes:
		return settings.names

	var protected := {}
	for listed in settings.names:
		protected[ str( listed ) ] = true
	var doomed := []
	for stream_key in data.streams.keys():
		if not protected.has( str( stream_key ) ):
			doomed.append( stream_key )
	return doomed
