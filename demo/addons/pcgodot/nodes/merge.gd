@tool
extends LoomNodeBase
## Concatenates every bulk arriving on the input into one Data. The result
## carries the union of all incoming streams; rows that come from a bulk
## lacking a stream hold that stream's default value. Tags and per-data
## attributes of the inputs are combined as well.

func _init():
	meta_node = {
		"title" : "Merge",
		"settings" : LoomMergeNodeSettings,
		"ins" : [{ "label": "In" }],
		"outs" : [{ "label" : "Out" }],
		"aliases" : ["Merge", "Merge Points"],
		"category" : "Utility",
		"tooltip" : "Joins the data of every connection plugged into the input into one output, one after the other.\nThe output has every stream found in any input: if A brings s1 and s2 and B brings s1 and s3, the result has s1, s2 and s3.\nPoints coming from an input that lacks a stream get that stream's default value.\nThe output carries the tags of all inputs; when two inputs have the same per-data attribute, the first one is kept.",
	}

## Replaces the per-bulk loop of the base class: all bulks collapse into a
## single output instead of producing one output each.
func run( ctx : LoomData.EvaluationContext ):
	var merged := LoomData.Data.new()
	var row_count : int = 0

	for bulk_index in num_connected_bulks:
		readAllInputsForBulk( ctx, bulk_index )
		var incoming = get_input( 0 )
		if incoming == null:
			continue

		if settings.trace:
			print( "Merge '%s': bulk %d adds %d rows after row %d" % [ name, bulk_index, incoming.size(), row_count ] )

		# A stream whose storage is not the one its type calls for cannot be
		# appended to a well-typed stream; refuse it before touching `merged`.
		var broken : String = _mistyped_stream_error( incoming, bulk_index )
		if broken != "":
			setError( broken )
			return

		# Pass 1: give `merged` every stream it does not know yet, pre-filled
		# with default rows for the bulks merged so far. This is finished before
		# any row is appended so that all streams of `merged` have equal lengths
		# whenever one is registered (registerStream checks that).
		for key in incoming.streams:
			if merged.hasStream( key ):
				continue
			var column_type : LoomData.DataType = incoming.streams[ key ].data_type
			var blank = incoming.newContainerOfType( column_type )
			blank.resize( row_count )
			var refusal = merged.registerStream( key, blank, column_type )
			if refusal:
				setError( refusal )
				return

		# Pass 2: add the rows of this bulk at the end of the matching streams.
		# The lookup is by exact key: findStream() would treat names such as
		# "index" or "up" as computed streams instead of the stored one.
		for key in incoming.streams:
			var source : Dictionary = incoming.streams[ key ]
			var target = merged.streams.get( key, null )
			if target == null:
				setError( "Failed to find or register stream %s" % key )
				return
			if target.data_type == source.data_type:
				target.container.append_array( source.container )
			else:
				# Two bulks disagree on the type of this stream. The first one
				# wins and the rows of this bulk are left out (the padding below
				# fills them with defaults): one odd stream should not stop the
				# whole graph.
				push_warning( "Merge '%s': stream %s is already defined with type %s, but input bulk %d provides it with type %s — skipping its values" % [ name, key, target.data_type, bulk_index, source.data_type ] )

		row_count += incoming.size()
		_pad_to( merged, row_count )
		_absorb_metadata( merged, incoming )

	set_output( 0, merged )

## Error text for the first stream of `incoming` whose container is not the
## storage of its declared type, or "" when every stream is sound.
func _mistyped_stream_error( incoming : LoomData.Data, bulk_index : int ) -> String:
	for key in incoming.streams:
		var column : Dictionary = incoming.streams[ key ]
		if not LoomData.Data.containerMatchesType( column.container, column.data_type ):
			return "Stream '%s' of input bulk %d is declared %s but stores a %s" % [
				key, bulk_index, LoomData._data_type_label( column.data_type ), type_string( typeof( column.container ) ) ]
	return ""

## Grows every stream shorter than `row_count` with default values, which
## covers the streams the latest bulk did not provide.
func _pad_to( merged : LoomData.Data, row_count : int ) -> void:
	for column in merged.streams.values():
		if column.container.size() < row_count:
			column.container.resize( row_count )

## Adds the tags `merged` does not have yet (in the order they are met) and the
## per-data attributes whose name is new: an earlier input keeps its value.
## Kind and shape are left alone: the result is a plain point set, and two
## shapes cannot be merged into one.
func _absorb_metadata( merged : LoomData.Data, incoming : LoomData.Data ) -> void:
	for tag in incoming.tags:
		if not merged.tags.has( tag ):
			merged.tags.append( tag )
	for attr_name in incoming.data_attrs:
		if not merged.data_attrs.has( attr_name ):
			var record = incoming.data_attrs[ attr_name ]
			merged.data_attrs[ attr_name ] = record.duplicate( true ) if record is Dictionary else record
