@tool
extends LoomNodeBase
## Runs a Godot Expression once per point and stores the results as a stream.
## The expression sees the point's attributes by name (or whole streams when
## arrays are exposed), the user arguments, `Index` and `Size`.

const T := LoomData.DataType

## The numeric stream types a numeric result may be converted to.
const _NUMBER_TYPES : Array = [ T.Bool, T.Int, T.Float, T.Int64, T.Double ]

## Stream type -> Variant type that an indexed assignment stores in that
## stream's container exactly as LoomData.Data.writeValue would. Results of any
## other type, and stream types missing here, take the writeValue route.
const _PLAIN_RESULT_OF := {
	T.Bool: TYPE_BOOL,
	T.Int: TYPE_INT,
	T.Int64: TYPE_INT,
	T.Float: TYPE_FLOAT,
	T.Double: TYPE_FLOAT,
	T.String: TYPE_STRING,
	T.Vector: TYPE_VECTOR3,
	T.Vector2: TYPE_VECTOR2,
	T.Vector4: TYPE_VECTOR4,
	T.Color: TYPE_COLOR,
}

const _DEFAULT_TITLE := "Expression"
const _TITLE_LENGTH := 32

var _program : Expression
var _point_count : int = 0
var _target : LoomData.Data
## Container receiving the results; created from the first result.
var _sink = null
var _sink_type : LoomData.DataType = T.Invalid

func _init():
	meta_node = {
		"title": "Expression",
		"aliases": [ "Attribute Expression" ],
		"category": "Metadata",
		"settings": ExpressionNodeSettings,
		"ins": [ { "label": "In" } ],
		"outs": [ { "label": "Out" } ],
		"tooltip": "Computes an expression for every point and writes the result to the output attribute.\n"
			+ " * Attributes are used by name; Index is the current point and Size the number of points.\n"
			+ " * With expose_arrays on, every attribute is the whole array instead of the point's value:\n"
			+ "   write position[Index] for the current point, position[Index-1] for the one before it.\n"
			+ " * Give the node a custom label when the expression is too long to read as a title.\n"
			+ " * A numeric result (bool/int/float) written to an existing Bool/Int/Float attribute\n"
			+ "   is converted to that attribute's type; the attribute keeps its type.\n",
	}

# --- Editor hooks ------------------------------------------------------------

## Text cut to the length that fits a node title.
func shorten( text : String ) -> String:
	if text.length() <= _TITLE_LENGTH:
		return text
	return text.left( _TITLE_LENGTH ) + "..."

## The expression itself is the title, unless the user named the node.
func getTitle() -> String:
	var custom : String = settings.title
	if custom and custom != _DEFAULT_TITLE:
		return custom
	if not settings.expression:
		return _DEFAULT_TITLE
	return shorten( settings.expression )

## The title changes with the expression, so the widget is fitted to it again.
func widget_refresh( widget ):
	widget.size = widget.get_combined_minimum_size()

## Every user argument of the expression is offered as a parameter port.
func getExposedParams():
	var ports := []
	for argument in settings.args:
		var variant_type : int = typeof( settings.args[argument] )
		ports.append( {
			"name": argument,
			"label": editorDisplayName( argument ),
			"type": variant_type,
			"data_type": getFlowDataTypeFromGdScriptType( variant_type ),
			"is_parameter": true,
			"port": -1,
		} )
	return ports

# --- Execution ---------------------------------------------------------------

func execute( ctx : LoomData.EvaluationContext ):
	var source : LoomData.Data = require_input( 0, ctx, "Input 'In'" )
	if source == null:
		return
	_target = source.duplicate()
	_point_count = source.size()
	if _point_count == 0:
		set_output( 0, _target )
		return

	_program = Expression.new()
	_sink = null
	_sink_type = T.Invalid

	var tracing : bool = settings.trace
	var per_point : bool = not settings.expose_arrays
	var stream_names : Array = source.streams.keys()
	var columns : Array = []
	for stream in source.streams.values():
		columns.append( stream.container )

	var symbols : Array = [ "Index", "Size" ]
	symbols.append_array( settings.args.keys() )
	var source_text : String = _resolve_dollar_names( settings.expression, symbols + stream_names )

	# Binding a stream costs a copy per point, so normally only the streams
	# whose name appears in the text are bound. Everything is bound when
	# tracing, and when a stream is too short to be read for every point: that
	# read has always failed the node, whether the expression uses it or not.
	var bind_everything : bool = tracing or ( per_point and _has_short_column( columns ) )
	if not bind_everything:
		var used_names := []
		var used_columns := []
		for at in stream_names.size():
			if source_text.contains( str( stream_names[at] ) ):
				used_names.append( stream_names[at] )
				used_columns.append( columns[at] )
		stream_names = used_names
		columns = used_columns
	symbols.append_array( stream_names )

	if _program.parse( source_text, symbols ) != OK:
		setError( "Failed parsing expression: %s" % _program.get_error_text() )
		return

	# Inputs in the order of `symbols`: Index, Size, arguments, streams.
	var slots : Array = [ 0, _point_count ]
	for argument in settings.args:
		var fallback = settings.args[argument]
		var supplied = getSettingValue( ctx, argument, fallback )
		slots.append( fallback if supplied == null else supplied )

	var first_column_slot : int = slots.size()
	if not per_point:
		slots.append_array( columns )
		columns = []
	elif bind_everything:
		for column in columns:
			slots.append( _first_element( column ) )
	else:
		slots.resize( first_column_slot + columns.size() )

	# Anything but `true` means a stream read failed part-way: no output.
	if _evaluate_points( slots, columns, first_column_slot, tracing ) != true:
		return

	if _sink != null:
		if tracing:
			print( "Registering stream %s with %s" % [ settings.out_name, _sink ] )
		# The classic types are inferred from the container; the newer ones
		# share storage (a Vector4 is stored like a Quaternion) and are named.
		var named_type : LoomData.DataType = T.Invalid
		if _sink_type == T.Quaternion or LoomData.Data.isExtendedType( _sink_type ):
			named_type = _sink_type
		var failure = _target.registerStream( settings.out_name, _sink, named_type )
		if failure:
			setError( failure )
	set_output( 0, _target )

## True when some stream has fewer elements than there are points.
func _has_short_column( columns : Array ) -> bool:
	for column in columns:
		if column.size() < _point_count:
			return true
	return false

## Seeds a stream's slot before the loop. On an empty stream the read fails and
## is logged here, once per such stream; the slot then starts out null.
static func _first_element( column ):
	return column[0]

## The evaluation loop. `columns` are the streams copied into `slots` for each
## point, starting at slot `base` (none when whole arrays are exposed).
## Returns true when the loop ran or stopped on a reported error.
func _evaluate_points( slots : Array, columns : Array, base : int, tracing : bool ) -> bool:
	var total : int = _point_count
	var program : Expression = _program
	var width : int = columns.size()

	# Up to four full-length streams are copied through locals; a loop over the
	# column array for every point costs noticeably more.
	var aligned : bool = width <= 4
	if aligned:
		for column in columns:
			if column.size() != total:
				aligned = false
				break
	var first = columns[0] if aligned and width > 0 else null
	var second = columns[1] if aligned and width > 1 else null
	var third = columns[2] if aligned and width > 2 else null
	var fourth = columns[3] if aligned and width > 3 else null

	var sink = null
	var sink_type : LoomData.DataType = T.Invalid
	var plain_type : int = -1
	var byte_sink : bool = false

	for point in total:
		slots[0] = point
		if not aligned:
			var slot : int = base
			for column in columns:
				# A one-element stream holds the same value for every point.
				slots[slot] = column[ LoomData.bcast_idx( column.size(), point ) ]
				slot += 1
		elif width > 0:
			slots[base] = first[point]
			if width > 1:
				slots[base + 1] = second[point]
				if width > 2:
					slots[base + 2] = third[point]
					if width > 3:
						slots[base + 3] = fourth[point]

		var value = program.execute( slots )
		if program.has_execute_failed():
			setError( program.get_error_text() )
			break

		if sink == null:
			if not _open_sink( point, value ):
				break
			sink = _sink
			sink_type = _sink_type
			plain_type = _PLAIN_RESULT_OF.get( sink_type, -1 )
			byte_sink = sink_type == T.Bool
			if tracing:
				print( "Added[%d] = %s" % [ point, value ] )
			LoomData.Data.writeValue( sink, point, value, sink_type )
			continue

		if tracing:
			print( "Added[%d] = %s" % [ point, value ] )
		if typeof( value ) != plain_type:
			# Converts where it can and reports values the stream cannot hold.
			LoomData.Data.writeValue( sink, point, value, sink_type )
		elif byte_sink:
			sink[point] = 1 if value else 0
		else:
			sink[point] = value
	return true

## Creates the result container from the first result, which decides the
## stream type and is also the value every element starts with.
func _open_sink( point : int, first_result ) -> bool:
	var result_type : LoomData.DataType = getFlowDataTypeFromGdScriptType( typeof( first_result ) )
	if result_type == T.Invalid:
		setError( "Failed to identify type of expression result at index %d" % point )
		return false

	var stored_type : LoomData.DataType = _stream_type_for( result_type )
	var initial = first_result
	if stored_type != result_type:
		match stored_type:
			T.Bool:
				initial = 1 if bool( first_result ) else 0
			T.Int, T.Int64:
				initial = int( first_result )
			T.Float, T.Double:
				initial = float( first_result )
	if initial is Quaternion:
		initial = LoomData.quatToVec4( initial )

	var created = newStream( _point_count, settings.out_name, initial, stored_type )
	if settings.trace:
		print( "Created container of type %d %s" % [ stored_type, created ] )
	_sink = created.container
	_sink_type = stored_type
	return true

## A number written over an existing numeric stream takes that stream's type,
## so the stream is not retyped. Everything else keeps the result's type.
func _stream_type_for( result_type : LoomData.DataType ) -> LoomData.DataType:
	if not _NUMBER_TYPES.has( result_type ):
		return result_type
	var current = _target.streams.get( settings.out_name, null )
	if current == null or not _NUMBER_TYPES.has( current.data_type ):
		return result_type
	return current.data_type

# --- `$Name` references ------------------------------------------------------

static func _is_name_start( code : int ) -> bool:
	return ( code >= 65 and code <= 90 ) or ( code >= 97 and code <= 122 ) or code == 95

static func _is_name_part( code : int ) -> bool:
	return _is_name_start( code ) or ( code >= 48 and code <= 57 )

## Rewrites `$Name` references to the symbol they stand for. Graphs brought
## over from Unreal's PCG write attributes as $Position, $Density and so on,
## while Godot's expression parser reads `$` as the start of a node path and
## rejects the text. A reference resolves to the symbol spelled exactly like
## it, else to one that differs only in case, else to the stream a selector
## alias names ($Scale is size). Unknown names just lose the `$`, so the parser
## reports them as undefined identifiers.
func _resolve_dollar_names( text : String, symbols : Array ) -> String:
	if not text.contains( "$" ):
		return text

	var by_lower_case := {}
	for symbol in symbols:
		var spelled := str( symbol )
		by_lower_case[ spelled.to_lower() ] = spelled

	var rewritten := ""
	var length : int = text.length()
	var cursor : int = 0
	while cursor < length:
		var dollar : int = text.find( "$", cursor )
		if dollar == -1:
			break
		var name_end : int = dollar + 1
		if name_end < length and _is_name_start( text.unicode_at( name_end ) ):
			name_end += 1
			while name_end < length and _is_name_part( text.unicode_at( name_end ) ):
				name_end += 1
		if name_end == dollar + 1:
			# A lone `$` is left for the parser to complain about.
			rewritten += text.substr( cursor, name_end - cursor )
			cursor = name_end
			continue

		var written : String = text.substr( dollar + 1, name_end - dollar - 1 )
		var symbol_name : String = written
		if not symbols.has( written ):
			var folded : String = written.to_lower()
			if by_lower_case.has( folded ):
				symbol_name = by_lower_case[folded]
			else:
				var aliased : String = LoomData.resolveSelectorAlias( "$" + written )
				if aliased != "" and symbols.has( aliased ):
					symbol_name = aliased
		rewritten += text.substr( cursor, dollar - cursor ) + symbol_name
		cursor = name_end
	return rewritten + text.substr( cursor )
