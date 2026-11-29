@tool
class_name LoomAccel
extends RefCounted
## Entry point for the spatial queries and sort orders the nodes need.
##
## Each function hands back the native object (LoomPointIndex, LoomBoxIndex,
## LoomSort) when the PCGODOT native library is loaded, and the GDScript
## implementation in this folder when it is not. Both give the same answers, so
## a graph produces the same output with or without the library; the native
## path is only faster.

const ScriptPointIndex := preload("res://addons/pcgodot/accel/flow_script_point_index.gd")
const ScriptBoxIndex := preload("res://addons/pcgodot/accel/flow_script_box_index.gd")

## Set to true to use the GDScript implementations even when the native library
## is loaded (tests compare the two).
static var force_script := false

## True when calls are served by the native library.
static func is_native() -> bool:
	return not force_script and ClassDB.class_exists(&"LoomPointIndex")

## Nearest-point index: build(points), size(), nearest(position),
## nearest_many(positions). Ties go to the lowest point index.
static func point_index():
	if is_native():
		return ClassDB.instantiate(&"LoomPointIndex")
	return ScriptPointIndex.new()

## Box-overlap index: clear(), size(), insert(centers, sizes),
## query(centers, sizes, return_hit), greedy_insert(centers, sizes,
## return_rejected). Sizes are full sizes; touching boxes overlap.
static func box_index():
	if is_native():
		return ClassDB.instantiate(&"LoomBoxIndex")
	return ScriptBoxIndex.new()

## The permutation that sorts a PackedFloat32Array, PackedInt32Array or
## PackedStringArray ascending. Equal values keep their order; NaN goes last.
## Returns an empty array for any other type.
static func sort_order(values) -> PackedInt32Array:
	var native := is_native()
	match typeof(values):
		TYPE_PACKED_FLOAT32_ARRAY:
			if native:
				return ClassDB.class_call_static(&"LoomSort", &"order_floats", values)
			return _script_order(values, true)
		TYPE_PACKED_INT32_ARRAY:
			if native:
				return ClassDB.class_call_static(&"LoomSort", &"order_ints", values)
			return _script_order(values, false)
		TYPE_PACKED_STRING_ARRAY:
			if native:
				return ClassDB.class_call_static(&"LoomSort", &"order_strings", values)
			return _script_order(values, false)
	return PackedInt32Array()

static func _script_order(values, floats: bool) -> PackedInt32Array:
	var order : Array = range(values.size())
	if floats:
		order.sort_custom(func(a: int, b: int) -> bool:
			var va : float = values[a]
			var vb : float = values[b]
			if is_nan(va) or is_nan(vb):
				# A number sorts before NaN; NaN values keep their order.
				return a < b if is_nan(va) and is_nan(vb) else is_nan(vb)
			return va < vb or (va == vb and a < b))
	else:
		order.sort_custom(func(a: int, b: int) -> bool:
			return values[a] < values[b] or (values[a] == values[b] and a < b))
	return PackedInt32Array(order)
