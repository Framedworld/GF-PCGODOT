extends RefCounted
## Element-wise work on the containers behind LoomData streams.
##
## A stream keeps its values in one container: a packed array for the plain
## value types, an Array for objects and transforms. Everything here takes and
## returns bare containers and knows nothing about LoomData.DataType, so the
## loops can be typed for the storage they run on (a typed loop is several
## times faster in GDScript than one over Variants).
##
## Only LoomData uses this script; it is preloaded there, not a global class.

## True when `container` is one of the packed array types.
static func is_packed( container ) -> bool:
	var type := typeof( container )
	return type >= TYPE_PACKED_BYTE_ARRAY and type <= TYPE_PACKED_VECTOR4_ARRAY

## True when `container` can hold plain numbers: a numeric packed array, or an
## Array (whose elements are not looked at).
static func holds_numbers( container ) -> bool:
	match typeof( container ):
		TYPE_PACKED_FLOAT32_ARRAY, TYPE_PACKED_FLOAT64_ARRAY, TYPE_PACKED_INT32_ARRAY, \
		TYPE_PACKED_INT64_ARRAY, TYPE_PACKED_BYTE_ARRAY, TYPE_ARRAY:
			return true
	return false

## The elements `picks` of `source`, in order, in a new container of the same
## packed type. Null when `source` is not a packed array (see pick_into for
## Arrays). An index outside `source` stops the loop (the engine reports it)
## and the result is then shorter than `picks`.
static func pick( source, picks : PackedInt32Array ):
	var count := picks.size()
	# One arm per storage, tried in order of how common the storage is. Each
	# loop is spelled out with typed locals; that is what makes it fast.
	match typeof( source ):
		TYPE_PACKED_VECTOR3_ARRAY:
			var from : PackedVector3Array = source
			var to := PackedVector3Array()
			to.resize( count )
			for i in count:
				to[i] = from[ picks[i] ]
			return to
		TYPE_PACKED_FLOAT32_ARRAY:
			var from : PackedFloat32Array = source
			var to := PackedFloat32Array()
			to.resize( count )
			for i in count:
				to[i] = from[ picks[i] ]
			return to
		TYPE_PACKED_INT32_ARRAY:
			var from : PackedInt32Array = source
			var to := PackedInt32Array()
			to.resize( count )
			for i in count:
				to[i] = from[ picks[i] ]
			return to
		TYPE_PACKED_COLOR_ARRAY:
			var from : PackedColorArray = source
			var to := PackedColorArray()
			to.resize( count )
			for i in count:
				to[i] = from[ picks[i] ]
			return to
		TYPE_PACKED_STRING_ARRAY:
			var from : PackedStringArray = source
			var to := PackedStringArray()
			to.resize( count )
			for i in count:
				to[i] = from[ picks[i] ]
			return to
		TYPE_PACKED_BYTE_ARRAY:
			var from : PackedByteArray = source
			var to := PackedByteArray()
			to.resize( count )
			for i in count:
				to[i] = from[ picks[i] ]
			return to
		TYPE_PACKED_VECTOR4_ARRAY:
			var from : PackedVector4Array = source
			var to := PackedVector4Array()
			to.resize( count )
			for i in count:
				to[i] = from[ picks[i] ]
			return to
		TYPE_PACKED_VECTOR2_ARRAY:
			var from : PackedVector2Array = source
			var to := PackedVector2Array()
			to.resize( count )
			for i in count:
				to[i] = from[ picks[i] ]
			return to
		TYPE_PACKED_INT64_ARRAY:
			var from : PackedInt64Array = source
			var to := PackedInt64Array()
			to.resize( count )
			for i in count:
				to[i] = from[ picks[i] ]
			return to
		TYPE_PACKED_FLOAT64_ARRAY:
			var from : PackedFloat64Array = source
			var to := PackedFloat64Array()
			to.resize( count )
			for i in count:
				to[i] = from[ picks[i] ]
			return to
	return null

## Fills the empty Array `target` with the elements `picks` of `source` and
## returns it. `target` decides the element type of the result, so the caller
## chooses between a typed and an untyped Array.
static func pick_into( target : Array, source : Array, picks : PackedInt32Array ) -> Array:
	var count := picks.size()
	target.resize( count )
	for i in count:
		target[i] = source[ picks[i] ]
	return target

## Component `slot` (0..3) of every element of a vector or colour
## container, as floats.
static func component( source, slot : int ) -> PackedFloat32Array:
	if source is PackedVector3Array:
		return _vector3_component( source, slot )
	var count : int = source.size()
	var values := PackedFloat32Array()
	values.resize( count )
	for i in count:
		values[i] = source[i][ slot ]
	return values

static func _vector3_component( source : PackedVector3Array, slot : int ) -> PackedFloat32Array:
	var count := source.size()
	var values := PackedFloat32Array()
	values.resize( count )
	# One loop per axis keeps the member access static, which is what makes
	# this path worth having.
	match slot:
		0:
			for i in count:
				values[i] = source[i].x
		1:
			for i in count:
				values[i] = source[i].y
		_:
			for i in count:
				values[i] = source[i].z
	return values

## A copy of `source` whose component `slot` is replaced, element by
## element, with `values` (same length). `source` is left untouched: a caller
## that already handed the container to someone else must not see it change.
## Null when a value is not a number (the engine reports the assignment).
static func with_component( source, slot : int, values ):
	if source is PackedVector3Array and values is PackedFloat32Array:
		return _vector3_with_component( source, slot, values )
	var patched = source.duplicate()
	for i in patched.size():
		var element = patched[i]
		element[ slot ] = values[i]
		patched[i] = element
	return patched

static func _vector3_with_component( source : PackedVector3Array, slot : int, values : PackedFloat32Array ) -> PackedVector3Array:
	var patched := source.duplicate()
	for i in patched.size():
		var element := patched[i]
		element[ slot ] = values[i]
		patched[i] = element
	return patched

## The integers 0 .. count-1.
static func ramp( count : int ) -> PackedInt32Array:
	var values := PackedInt32Array()
	values.resize( count )
	for i in count:
		values[i] = i
	return values

## One axis of the basis each Euler rotation (degrees) describes: column 0 is
## the right vector, 1 is up, 2 is back. `flipped` negates it (front = -back).
static func basis_axis( eulers : PackedVector3Array, column : int, flipped : bool ) -> PackedVector3Array:
	var count := eulers.size()
	var axes := PackedVector3Array()
	axes.resize( count )
	for i in count:
		var degrees := eulers[i]
		var basis := Basis.from_euler( Vector3( deg_to_rad( degrees.x ), deg_to_rad( degrees.y ), deg_to_rad( degrees.z ) ) )
		var axis : Vector3 = basis[ column ]
		axes[i] = -axis if flipped else axis
	return axes
