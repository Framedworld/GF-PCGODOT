@tool
extends LoomNodeBase
## Concatenates every bulk arriving on the input into one Data. The result
## carries the union of all incoming streams; rows that come from a bulk
## lacking a stream hold that stream's default value.

func _init():
	meta_node = {
		"title" : "Merge",
		"settings" : MergeNodeSettings,
		"ins" : [{ "label": "In" }],
		"outs" : [{ "label" : "Out" }],
		"aliases" : ["Merge", "Merge Points"],
		"category" : "Utility",
		"tooltip" : "Joins the data of every connection plugged into the input into one output, one after the other.\nThe output has every stream found in any input: if A brings s1 and s2 and B brings s1 and s3, the result has s1, s2 and s3.\nPoints coming from an input that lacks a stream get that stream's default value.",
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
		for key in incoming.streams:
			var source : Dictionary = incoming.streams[ key ]
			var target = merged.findStream( key )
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

	set_output( 0, merged )

## Grows every stream shorter than `row_count` with default values, which
## covers the streams the latest bulk did not provide.
func _pad_to( merged : LoomData.Data, row_count : int ) -> void:
	for column in merged.streams.values():
		if column.container.size() < row_count:
			column.container.resize( row_count )
