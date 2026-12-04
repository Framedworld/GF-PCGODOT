@tool
extends LoomNodeBase
## Runs a Godot Expression once per point and stores the results as a stream.
## The expression sees the point's attributes by name (or whole streams when
## arrays are exposed), the user arguments, `Index` and `Size`.
##
## Graphs can come from anywhere (a pasted clipboard, a downloaded asset), so
## the expression is checked before it runs: only the global functions in
## _ALLOWED_FUNCTIONS and value-type constructors may be called (not
## str_to_var, instance_from_id, weakref, Object(), Callable() ...), and
## object values (Resource / Node streams, object arguments) are never handed
## to it, so no method of an Object can be reached.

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

## Global functions an expression may call: math, random numbers, conversion
## to text and printing. Everything that can make, find or load an Object
## (str_to_var, bytes_to_var(_with_objects), instance_from_id, weakref, ...)
## is left out.
const _ALLOWED_FUNCTIONS : Array[String] = [
	"sin", "cos", "tan", "sinh", "cosh", "tanh", "asin", "acos", "atan", "atan2", "asinh", "acosh", "atanh",
	"sqrt", "fmod", "fposmod", "posmod", "floor", "floorf", "floori", "ceil", "ceilf", "ceili",
	"round", "roundf", "roundi", "abs", "absf", "absi", "sign", "signf", "signi", "snapped", "snappedf", "snappedi",
	"pow", "log", "exp", "is_nan", "is_inf", "is_equal_approx", "is_zero_approx", "is_finite", "ease",
	"step_decimals", "lerp", "lerpf", "cubic_interpolate", "cubic_interpolate_angle", "cubic_interpolate_in_time",
	"cubic_interpolate_angle_in_time", "bezier_interpolate", "bezier_derivative", "angle_difference", "lerp_angle",
	"inverse_lerp", "remap", "smoothstep", "move_toward", "rotate_toward", "deg_to_rad", "rad_to_deg",
	"linear_to_db", "db_to_linear", "wrap", "wrapi", "wrapf", "max", "maxi", "maxf", "min", "mini", "minf",
	"clamp", "clampi", "clampf", "nearest_po2", "pingpong",
	"randomize", "randi", "randf", "randi_range", "randf_range", "randfn", "seed", "rand_from_seed",
	"typeof", "type_string", "type_convert", "str", "error_string", "var_to_str", "var_to_bytes", "hash", "is_same",
	"print", "print_rich", "printerr", "printt", "prints", "printraw", "print_verbose", "push_error", "push_warning",
]

## Keywords that can stand right before a '(' without being a call.
const _KEYWORDS : Array[String] = [ "if", "else", "not", "and", "or", "in", "true", "false", "null", "self" ]

## Variant types that are objects or wrap them; their constructors are refused.
const _OBJECT_VARIANT_TYPES : Array[int] = [ TYPE_OBJECT, TYPE_CALLABLE, TYPE_SIGNAL, TYPE_RID ]

## Stream types whose containers hold Objects (Resources or Nodes).
const _OBJECT_STREAM_TYPES : Array = [ T.Resource, T.NodeMesh, T.NodePath ]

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
		"settings": LoomExpressionNodeSettings,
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
	var stream_types : Array = []
	for stream in source.streams.values():
		columns.append( stream.container )
		stream_types.append( stream.data_type )

	var symbols : Array = [ "Index", "Size" ]
	symbols.append_array( settings.args.keys() )
	var source_text : String = _resolve_dollar_names( settings.expression, symbols + stream_names )

	var scan := scan_expression( source_text )
	if scan.error != "":
		setError( scan.error )
		return
	var identifiers : Dictionary = scan.identifiers

	# Only the streams whose name appears in the text are bound: binding costs
	# a copy per point, and a stream the expression never reads cannot matter.
	var used_names := []
	var used_columns := []
	for at in stream_names.size():
		if not source_text.contains( str( stream_names[at] ) ):
			continue
		# Objects are never handed to the expression (their methods could do
		# anything); a stream of them that the text merely contains is skipped.
		if _OBJECT_STREAM_TYPES.has( stream_types[at] ):
			if identifiers.has( str( stream_names[at] ) ):
				setError( "Attribute '%s' holds objects (%s) and can't be read in an expression" % [ stream_names[at], LoomData.DataType.find_key( stream_types[at] ) ] )
				return
			continue
		# Read per point, a stream needs a value for each one, or a single
		# value that stands for all of them.
		var held : int = columns[at].size()
		if per_point and held != _point_count and held != 1:
			setError( "Stream '%s' has %d values but the input has %d points" % [ stream_names[at], held, _point_count ] )
			return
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
		var value = fallback if supplied == null else supplied
		if _holds_object( value ):
			if identifiers.has( str( argument ) ):
				setError( "Argument '%s' holds an object and can't be read in an expression" % argument )
				return
			value = null
		slots.append( value )

	var first_column_slot : int = slots.size()
	if per_point:
		slots.resize( first_column_slot + columns.size() )
	else:
		slots.append_array( columns )
		columns = []

	# A point that cannot be evaluated fails the node: no partial stream.
	if not _evaluate_points( slots, columns, first_column_slot, tracing ):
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

## The evaluation loop. `columns` are the streams copied into `slots` for each
## point, starting at slot `base` (none when whole arrays are exposed).
## Returns false, with the error reported, as soon as a point fails.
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
			return false

		if sink == null:
			if not _open_sink( point, value ):
				return false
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

# --- Safety check ------------------------------------------------------------

## Scans expression text (after $Name rewriting) for calls. Returns
## { error, identifiers }: `error` names the first global function or
## constructor that is not allowed ("" when the text is fine), `identifiers`
## holds every name read as a variable (not after a '.', not called).
static func scan_expression( text : String ) -> Dictionary:
	var identifiers := {}
	var length : int = text.length()
	var cursor : int = 0
	var after_dot : bool = false
	while cursor < length:
		var code : int = text.unicode_at( cursor )
		if code == 34 or code == 39: # a quoted string, skipped with its escapes
			cursor += 1
			while cursor < length and text.unicode_at( cursor ) != code:
				cursor += 2 if text.unicode_at( cursor ) == 92 else 1
			cursor += 1
			after_dot = false
			continue
		if code >= 48 and code <= 57:
			cursor = _skip_number( text, cursor )
			after_dot = false
			continue
		if _is_name_start( code ):
			var start : int = cursor
			while cursor < length and _is_name_part( text.unicode_at( cursor ) ):
				cursor += 1
			var word : String = text.substr( start, cursor - start )
			var next : int = cursor
			while next < length and text.unicode_at( next ) <= 32:
				next += 1
			var called : bool = next < length and text.unicode_at( next ) == 40
			if not after_dot and not _KEYWORDS.has( word ):
				if called:
					if not _is_allowed_call( word ):
						return { "error": "Function '%s' can't be used in an expression" % word, "identifiers": identifiers }
				else:
					identifiers[word] = true
			after_dot = false
			continue
		if code > 32:
			after_dot = code == 46
		cursor += 1
	return { "error": "", "identifiers": identifiers }

# End of the number starting at `start`: digits with '_' and '.', an exponent
# (1e-5), or 0x / 0b digits. Letters after it start a new word, so
# "1str_to_var(...)" is still seen as a call.
static func _skip_number( text : String, start : int ) -> int:
	var length : int = text.length()
	var cursor : int = start + 1
	if text.unicode_at( start ) == 48 and cursor < length and "xXbB".contains( text[cursor] ):
		cursor += 1
		while cursor < length and ( "0123456789abcdefABCDEF_".contains( text[cursor] ) ):
			cursor += 1
		return cursor
	while cursor < length and "0123456789_.".contains( text[cursor] ):
		# "1.5.length()": a '.' before a name is member access, not a decimal point.
		if text[cursor] == "." and cursor + 1 < length and _is_name_start( text.unicode_at( cursor + 1 ) ):
			break
		cursor += 1
	if cursor < length and "eE".contains( text[cursor] ):
		cursor += 1
		if cursor < length and "+-".contains( text[cursor] ):
			cursor += 1
		while cursor < length and "0123456789".contains( text[cursor] ):
			cursor += 1
	return cursor

static func _is_allowed_call( word : String ) -> bool:
	if _ALLOWED_FUNCTIONS.has( word ):
		return true
	for variant_type in TYPE_MAX:
		if type_string( variant_type ) == word:
			return not _OBJECT_VARIANT_TYPES.has( variant_type )
	return false

## True when `value` is an Object or an Array / Dictionary holding one.
static func _holds_object( value, depth : int = 0 ) -> bool:
	match typeof( value ):
		TYPE_OBJECT:
			return value != null
		TYPE_CALLABLE, TYPE_SIGNAL:
			return true
		TYPE_ARRAY:
			if depth > 8:
				return true
			for item in value:
				if _holds_object( item, depth + 1 ):
					return true
		TYPE_DICTIONARY:
			if depth > 8:
				return true
			for key in value:
				if _holds_object( key, depth + 1 ) or _holds_object( value[key], depth + 1 ):
					return true
	return false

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
