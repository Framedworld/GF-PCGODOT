@tool
extends RefCounted
## GDScript nearest-point index: the fallback for the native LoomPointIndex.
##
## A k-d tree stored in flat arrays. Distances are Vector3 (32-bit) distances
## and ties go to the lowest point index, which is what the native class does,
## so both return the same index for every query.

const LEAF_CAPACITY := 12
## Margin on the far-side test: the split offset is computed in 64-bit here,
## the point distances in 32-bit, so prune a little late rather than early.
const PRUNE_SLACK := 0.999999

var _points := PackedVector3Array()
var _slots := PackedInt32Array()
# One entry per branch.
var _axis := PackedInt32Array()
var _split := PackedFloat64Array()
var _first := PackedInt32Array()
var _last := PackedInt32Array()
var _low := PackedInt32Array()
var _high := PackedInt32Array()

var _best_index := -1
var _best_distance := INF

func build(points: PackedVector3Array) -> void:
	_points = points.duplicate()
	_slots = PackedInt32Array(range(points.size()))
	_axis.clear()
	_split.clear()
	_first.clear()
	_last.clear()
	_low.clear()
	_high.clear()
	if not points.is_empty():
		_grow(0, points.size())

func size() -> int:
	return _points.size()

func nearest(position: Vector3) -> int:
	if _points.is_empty():
		return -1
	_best_index = -1
	_best_distance = INF
	_descend(0, position)
	return _best_index

func nearest_many(positions: PackedVector3Array) -> PackedInt32Array:
	var found := PackedInt32Array()
	found.resize(positions.size())
	for i in range(positions.size()):
		found[i] = nearest(positions[i])
	return found

static func _key(value: float) -> float:
	return INF if is_nan(value) else value

func _grow(first: int, last: int) -> int:
	var me := _axis.size()
	_axis.append(0)
	_split.append(0.0)
	_first.append(first)
	_last.append(last)
	_low.append(-1)
	_high.append(-1)
	if last - first <= LEAF_CAPACITY:
		return me

	var lo := Vector3(INF, INF, INF)
	var hi := Vector3(-INF, -INF, -INF)
	for s in range(first, last):
		var p := _points[_slots[s]]
		for a in 3:
			var v := _key(p[a])
			lo[a] = minf(lo[a], v)
			hi[a] = maxf(hi[a], v)
	var axis := 0
	var widest := -1.0
	for a in 3:
		var spread : float = hi[a] - lo[a]
		if spread > widest:
			widest = spread
			axis = a

	var part : Array = Array(_slots.slice(first, last))
	part.sort_custom(func(a: int, b: int) -> bool:
		var ka := _key(_points[a][axis])
		var kb := _key(_points[b][axis])
		return ka < kb or (ka == kb and a < b))
	for i in range(part.size()):
		_slots[first + i] = part[i]

	var middle := first + (last - first) / 2
	_axis[me] = axis
	_split[me] = _points[_slots[middle]][axis]
	var low := _grow(first, middle)
	var high := _grow(middle, last)
	_low[me] = low
	_high[me] = high
	return me

func _descend(branch: int, query: Vector3) -> void:
	if _low[branch] < 0:
		for s in range(_first[branch], _last[branch]):
			var index := _slots[s]
			var d := query.distance_squared_to(_points[index])
			if d < _best_distance or (d == _best_distance and (index < _best_index or _best_index < 0)):
				_best_distance = d
				_best_index = index
		return
	var offset : float = query[_axis[branch]] - _split[branch]
	var query_is_low := offset < 0.0
	_descend(_low[branch] if query_is_low else _high[branch], query)
	if not (offset * offset * PRUNE_SLACK > _best_distance):
		_descend(_high[branch] if query_is_low else _low[branch], query)
