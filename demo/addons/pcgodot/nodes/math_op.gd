@tool
extends LoomNodeBase
## Per-point arithmetic on attributes. Operand A is a stream of input A; operand
## B is a stream of input B or a number typed in place of a stream name. The
## result is written to a stream (or one component of a stream) of a copy of
## input A.

const Op := LoomMathOpNodeSettings.eOperation
const T := LoomData.DataType

## Set by a helper that has already reported why the node cannot continue.
var _halted : bool = false

func _init():
	meta_node = {
		"title": "Math",
		"aliases": [ "Attribute Maths Op", "Attribute Math" ],
		"category": "Metadata",
		"settings": LoomMathOpNodeSettings,
		"ins": [
			{ "label": "In A", "multiple_connections": false },
			{ "label": "In B", "multiple_connections": false },
		],
		"outs": [ { "label": "Out" } ],
		"tooltip": "Computes a math operation on one attribute, or between two attributes, for every point. The result goes to a new attribute or replaces an existing one.\nAttribute names may address a single component, such as position.X, for reading and for writing.",
	}

## The node shows the chosen operation as its title.
func getTitle() -> String:
	return Op.keys()[ settings.operation ]

func execute( ctx : LoomData.EvaluationContext ):
	var started : int = Time.get_ticks_usec()
	_halted = false

	if not settings.out_name:
		setError( "Output name can't be empty" )
		return

	var first : LoomData.Data = require_input( 0, ctx, "Input A" )
	if first == null:
		return
	var lhs = first.findStream( settings.in_nameA )
	if lhs == null:
		_give_up( ctx, "Input A %s not found" % [ settings.in_nameA ] )
		return

	var unary : bool = settings.isSingleArgument()
	var rhs = _resolve_second_operand( ctx, unary )
	if _halted:
		return

	var lhs_type : int = lhs.data_type
	var lhs_values = lhs.container
	var count : int = lhs_values.size()
	if rhs != null:
		# A one-element operand applies its value to every element of the other.
		if rhs.container == null:
			rhs.container = _repeated( T.Float, rhs.value, count )
		var rhs_count : int = rhs.container.size()
		if rhs_count != count:
			if rhs_count == 1:
				rhs.container = _repeated( rhs.data_type, rhs.container[0], count )
			elif count == 1:
				lhs_values = _repeated( lhs_type, lhs_values[0], rhs_count )
				count = rhs_count
			else:
				_give_up( ctx, "Operands have different lengths: A '%s' has %d values, B '%s' has %d" % [ settings.in_nameA, count, settings.in_nameB, rhs_count ] )
				return

	var result : LoomData.Data = first.duplicate()
	_trace( "init:", started, count )

	# Integers take the float route whenever the other side is a float, and
	# for every one-operand operation.
	if lhs_type == T.Int and ( unary or rhs.data_type == T.Float ):
		lhs_values = _ints_as_floats( lhs_values, count )
		lhs_type = T.Float

	var computed
	if unary:
		computed = _apply_unary( lhs_type, lhs_values, count )
	else:
		computed = _apply_binary( ctx, lhs_type, lhs_values, rhs.data_type, rhs.container, count )
	if _halted or computed == null:
		return

	var storing : int = Time.get_ticks_usec()
	# A dotted output name writes one component of an existing stream.
	var failure = result.registerStream( settings.out_name, computed )
	if failure:
		setError( failure )
		return
	set_output( 0, result )
	_trace( "end: ", storing, count )

# --- Operands ----------------------------------------------------------------

## In B is needed unless the operation has one operand or B is a number.
func is_input_required( port : int ) -> bool:
	if port == 1:
		return not settings.isSingleArgument() and not String( settings.in_nameB ).is_valid_float()
	return super.is_input_required( port )

## Finds operand B: { data_type, container } for a stream of input B, or
## { data_type, container = null, value } for a number written in the name
## field (used when input B is unconnected or has no stream of that name).
## Returns null for one-operand operations, which ignore B.
func _resolve_second_operand( ctx : LoomData.EvaluationContext, unary : bool ):
	if unary:
		return null
	var wanted : String = settings.in_nameB
	var second = get_optional_input( 1 )
	if second:
		var found = second.findStream( wanted )
		if found != null:
			return { "data_type": found.data_type, "container": found.container }
	if wanted.is_valid_float():
		return { "data_type": T.Float, "container": null, "value": wanted.to_float() }
	_give_up( ctx, "Input B %s not found, and can't be interpreted as a constant number" % [ wanted ] )
	return null

## A container of `count` copies of `value`.
static func _repeated( data_type : int, value, count : int ):
	var filled = LoomData.Data.newContainerOfType( data_type )
	filled.resize( count )
	filled.fill( value )
	return filled

static func _ints_as_floats( ints, count : int ) -> PackedFloat32Array:
	var floats := PackedFloat32Array()
	floats.resize( count )
	for i in count:
		floats[i] = ints[i]
	return floats

# --- Reporting ---------------------------------------------------------------

## Ends the run for a problem with the inputs. A half-wired graph previewed in
## the editor without an owner yields empty data instead of an error.
func _give_up( ctx : LoomData.EvaluationContext, message : String ) -> void:
	_halted = true
	if is_ownerless_preview( ctx ):
		set_output( 0, LoomData.Data.new() )
	else:
		setError( message )

## Ends the run for a problem found while computing.
func _abort( message : String ) -> void:
	_halted = true
	setError( message )

func _trace( phase : String, since_usec : int, count : int ) -> void:
	if settings.trace:
		print( "Math.%s %f (%d)" % [ phase, Time.get_ticks_usec() - since_usec, count ] )

func _operation_name() -> String:
	return Op.keys()[ settings.operation ]

# --- One operand -------------------------------------------------------------

func _apply_unary( value_type : int, values, count : int ):
	match value_type:
		T.Float:
			return _unary_float( values, count )
		T.Vector:
			return _unary_vector( values, count )
	_abort( "Input A has unsupported data type for single-argument operation (%s)" % [ value_type ] )
	return null

func _unary_float( src : PackedFloat32Array, count : int ):
	if settings.operation == Op.FloorAsInt:
		var whole := PackedInt32Array()
		whole.resize( count )
		for i in count:
			whole[i] = floori( src[i] )
		return whole

	var dst := PackedFloat32Array()
	dst.resize( count )
	match settings.operation:
		Op.Negate:
			for i in count:
				dst[i] = -src[i]
		Op.OneMinus:
			for i in count:
				dst[i] = 1.0 - src[i]
		Op.Absolute:
			for i in count:
				dst[i] = absf( src[i] )
		Op.Saturate:
			for i in count:
				dst[i] = clampf( src[i], 0.0, 1.0 )
		Op.Floor:
			for i in count:
				dst[i] = floorf( src[i] )
		Op.Round:
			for i in count:
				dst[i] = roundf( src[i] )
		Op.Frac:
			for i in count:
				var x : float = src[i]
				dst[i] = x - floorf( x )
		Op.Sign:
			# Zero (and NaN) map to zero.
			for i in count:
				var x : float = src[i]
				if x < 0:
					dst[i] = -1.0
				elif x > 0:
					dst[i] = 1.0
				else:
					dst[i] = 0.0
		Op.Sqrt:
			# Negative input counts as zero.
			for i in count:
				dst[i] = sqrt( max( 0.0, src[i] ) )
	return dst

func _unary_vector( src : PackedVector3Array, count : int ):
	var dst := PackedVector3Array()
	dst.resize( count )
	match settings.operation:
		Op.Negate:
			for i in count:
				dst[i] = -src[i]
		Op.Absolute:
			for i in count:
				var v : Vector3 = src[i]
				dst[i] = Vector3( absf( v.x ), absf( v.y ), absf( v.z ) )
		Op.Saturate:
			for i in count:
				var v : Vector3 = src[i]
				dst[i] = Vector3( clampf( v.x, 0.0, 1.0 ), clampf( v.y, 0.0, 1.0 ), clampf( v.z, 0.0, 1.0 ) )
		_:
			_abort( "Vector operation %s not supported as single-argument yet" % _operation_name() )
			return null
	return dst

# --- Two operands ------------------------------------------------------------

func _apply_binary( ctx : LoomData.EvaluationContext, a_type : int, a, b_type : int, b, count : int ):
	if a_type == T.Float and b_type == T.Float:
		var loop_started : int = Time.get_ticks_usec()
		var floats = _float_float( a, b, count )
		if not _halted:
			_trace( "Loop:", loop_started, count )
		return floats
	if a_type == T.Vector and b_type == T.Vector:
		return _vector_vector( a, b, count )
	if a_type == T.Vector and b_type == T.Float:
		return _vector_float( a, b, count )
	if a_type == T.Color and b_type == T.Color:
		return _color_color( a, b, count )
	if a_type == T.Color and b_type == T.Float:
		return _color_float( a, b, count )
	if a_type == T.Int and b_type == T.Int:
		return _int_int( a, b, count )
	_give_up( ctx, "Input A and B have incompatible/unsupported data types (%s vs %s)" % [ a_type, b_type ] )
	return null

func _float_float( a : PackedFloat32Array, b : PackedFloat32Array, count : int ):
	if settings.operation == Op.ModuloInt:
		return _float_integer_modulo( a, b, count )

	var dst := PackedFloat32Array()
	dst.resize( count )
	match settings.operation:
		Op.Add:
			for i in count:
				dst[i] = a[i] + b[i]
		Op.Substract:
			for i in count:
				dst[i] = a[i] - b[i]
		Op.Multiply:
			for i in count:
				dst[i] = a[i] * b[i]
		Op.Divide:
			for i in count:
				var divisor : float = b[i]
				if divisor == 0.0:
					_abort( "Division by zero" )
					return null
				dst[i] = a[i] / divisor
		Op.Modulo:
			for i in count:
				var divisor : float = b[i]
				if divisor == 0.0:
					_abort( "Modulo by zero" )
					return null
				dst[i] = fmod( a[i], divisor )
		Op.Max:
			for i in count:
				dst[i] = maxf( a[i], b[i] )
		Op.Min:
			for i in count:
				dst[i] = minf( a[i], b[i] )
		Op.Pow:
			for i in count:
				dst[i] = pow( a[i], b[i] )
		_:
			_abort( "Float vs Float operation %s not supported yet" % _operation_name() )
			return null
	return dst

## Integer remainder of two float streams. The small bias keeps values that
## sit a hair under a whole number from truncating one too low.
func _float_integer_modulo( a : PackedFloat32Array, b : PackedFloat32Array, count : int ):
	var dst := PackedInt32Array()
	dst.resize( count )
	for i in count:
		var dividend := int( a[i] + 1e-6 )
		var divisor := int( b[i] + 1e-6 )
		if divisor == 0:
			_abort( "Modulo by zero" )
			return null
		dst[i] = dividend % divisor
	return dst

func _vector_vector( a : PackedVector3Array, b : PackedVector3Array, count : int ):
	var dst := PackedVector3Array()
	dst.resize( count )
	match settings.operation:
		Op.Add:
			for i in count:
				dst[i] = a[i] + b[i]
		Op.Substract:
			for i in count:
				dst[i] = a[i] - b[i]
		Op.Multiply:
			for i in count:
				dst[i] = a[i] * b[i]
		Op.Divide:
			for i in count:
				var divisor : Vector3 = b[i]
				if divisor.x == 0.0 or divisor.y == 0.0 or divisor.z == 0.0:
					_abort( "Division by zero" )
					return null
				dst[i] = a[i] / divisor
		_:
			_abort( "Vector3 vs Vector3 operation not supported yet" )
			return null
	return dst

func _vector_float( a : PackedVector3Array, b : PackedFloat32Array, count : int ):
	var dst := PackedVector3Array()
	dst.resize( count )
	match settings.operation:
		Op.Multiply:
			for i in count:
				dst[i] = a[i] * b[i]
		Op.Divide:
			for i in count:
				var divisor : float = b[i]
				if divisor == 0.0:
					_abort( "Division by zero" )
					return null
				dst[i] = a[i] / divisor
		_:
			_abort( "Vector3 vs Float operation not supported yet" )
			return null
	return dst

func _color_color( a : PackedColorArray, b : PackedColorArray, count : int ):
	var dst := PackedColorArray()
	dst.resize( count )
	match settings.operation:
		Op.Add:
			for i in count:
				var p : Color = a[i]
				var q : Color = b[i]
				dst[i] = Color( p.r + q.r, p.g + q.g, p.b + q.b, p.a + q.a )
		Op.Substract:
			for i in count:
				var p : Color = a[i]
				var q : Color = b[i]
				dst[i] = Color( p.r - q.r, p.g - q.g, p.b - q.b, p.a - q.a )
		Op.Multiply:
			for i in count:
				var p : Color = a[i]
				var q : Color = b[i]
				dst[i] = Color( p.r * q.r, p.g * q.g, p.b * q.b, p.a * q.a )
		Op.Divide:
			for i in count:
				var p : Color = a[i]
				var q : Color = b[i]
				if q.r == 0.0 or q.g == 0.0 or q.b == 0.0 or q.a == 0.0:
					_abort( "Division by zero" )
					return null
				dst[i] = Color( p.r / q.r, p.g / q.g, p.b / q.b, p.a / q.a )
		_:
			_abort( "Color vs Color operation not supported yet" )
			return null
	return dst

func _color_float( a : PackedColorArray, b : PackedFloat32Array, count : int ):
	var dst := PackedColorArray()
	dst.resize( count )
	match settings.operation:
		Op.Add:
			for i in count:
				var p : Color = a[i]
				var k : float = b[i]
				dst[i] = Color( p.r + k, p.g + k, p.b + k, p.a + k )
		Op.Substract:
			for i in count:
				var p : Color = a[i]
				var k : float = b[i]
				dst[i] = Color( p.r - k, p.g - k, p.b - k, p.a - k )
		Op.Multiply:
			for i in count:
				var p : Color = a[i]
				var k : float = b[i]
				dst[i] = Color( p.r * k, p.g * k, p.b * k, p.a * k )
		Op.Divide:
			for i in count:
				var p : Color = a[i]
				var k : float = b[i]
				if k == 0.0:
					_abort( "Division by zero" )
					return null
				dst[i] = Color( p.r / k, p.g / k, p.b / k, p.a / k )
		_:
			_abort( "Color vs Float operation not supported yet" )
			return null
	return dst

func _int_int( a : PackedInt32Array, b : PackedInt32Array, count : int ):
	var dst := PackedInt32Array()
	dst.resize( count )
	match settings.operation:
		Op.Add:
			for i in count:
				dst[i] = a[i] + b[i]
		Op.Substract:
			for i in count:
				dst[i] = a[i] - b[i]
		Op.Multiply:
			for i in count:
				dst[i] = a[i] * b[i]
		Op.Divide:
			for i in count:
				var divisor : int = b[i]
				if divisor == 0:
					_abort( "Division by zero" )
					return null
				@warning_ignore("integer_division")
				dst[i] = a[i] / divisor
		Op.ModuloInt:
			for i in count:
				var divisor : int = b[i]
				if divisor == 0:
					_abort( "Modulo by zero" )
					return null
				dst[i] = a[i] % divisor
		Op.Max:
			for i in count:
				dst[i] = maxi( a[i], b[i] )
		Op.Min:
			for i in count:
				dst[i] = mini( a[i], b[i] )
		_:
			_abort( "Int vs Int operation not supported yet" )
			return null
	return dst
