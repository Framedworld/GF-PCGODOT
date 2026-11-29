@tool
extends RefCounted
## GDScript box-overlap index: the fallback for the native LoomBoxIndex.
##
## Boxes are a centre and a full size, kept in a uniform grid of cells. Two
## boxes that share a face, an edge or a corner overlap. The answers match the
## native class exactly: both run the same inclusive test on the same 32-bit
## box corners, and the grid only decides which pairs get tested.

const MAX_CELLS_PER_STORED_BOX := 512
const MAX_CELLS_PER_QUERY := 4096
const CELL_BOUND := 1073741824.0

var _lo := PackedVector3Array()
var _hi := PackedVector3Array()
var _wide := PackedInt32Array()
var _cells := {}	# Vector3i -> PackedInt32Array of stored box ids
var _cell_size := 0.0

func clear() -> void:
	_lo.clear()
	_hi.clear()
	_wide.clear()
	_cells.clear()
	_cell_size = 0.0

func size() -> int:
	return _lo.size()

func insert(centers: PackedVector3Array, sizes: PackedVector3Array) -> bool:
	if centers.size() != sizes.size():
		return false
	if _cell_size <= 0.0 and not centers.is_empty():
		_choose_cell_size(sizes)
	for i in range(centers.size()):
		var half : Vector3 = sizes[i] * 0.5
		_store(centers[i] - half, centers[i] + half)
	return true

func query(centers: PackedVector3Array, sizes: PackedVector3Array, return_hit: bool) -> PackedInt32Array:
	var hit := PackedByteArray()
	hit.resize(_lo.size())
	if centers.size() == sizes.size():
		for i in range(centers.size()):
			var half : Vector3 = sizes[i] * 0.5
			for id in _touching(centers[i] - half, centers[i] + half, false):
				hit[id] = 1
	var chosen := PackedInt32Array()
	for id in range(hit.size()):
		if (hit[id] != 0) == return_hit:
			chosen.append(id)
	return chosen

func greedy_insert(centers: PackedVector3Array, sizes: PackedVector3Array, return_rejected: bool) -> PackedInt32Array:
	var count := centers.size()
	var rejected := PackedByteArray()
	rejected.resize(count)
	if centers.size() == sizes.size():
		if _cell_size <= 0.0 and count > 0:
			_choose_cell_size(sizes)
		for i in range(count):
			var half : Vector3 = sizes[i] * 0.5
			var lo : Vector3 = centers[i] - half
			var hi : Vector3 = centers[i] + half
			if _touching(lo, hi, true).is_empty():
				_store(lo, hi)
			else:
				rejected[i] = 1
	var chosen := PackedInt32Array()
	for i in range(count):
		if (rejected[i] != 0) == return_rejected:
			chosen.append(i)
	return chosen

func _choose_cell_size(sizes: PackedVector3Array) -> void:
	var total := 0.0
	var used := 0
	for s in sizes:
		var side := maxf(absf(s.x), maxf(absf(s.y), absf(s.z)))
		if is_finite(side) and side > 0.0:
			total += side
			used += 1
	var average := total / float(used) if used > 0 else 1.0
	_cell_size = clampf(average, 1e-4, 1e12)

## [lo cell, hi cell], or an empty array when the box is not finite or covers
## more than `limit` cells.
func _cell_range(lo: Vector3, hi: Vector3, limit: int) -> Array:
	if _cell_size <= 0.0:
		return []
	var a := Vector3i.ZERO
	var b := Vector3i.ZERO
	var total := 1
	for axis in 3:
		var l := minf(lo[axis], hi[axis])
		var h := maxf(lo[axis], hi[axis])
		if not is_finite(l) or not is_finite(h):
			return []
		a[axis] = int(clampf(floorf(l / _cell_size), -CELL_BOUND, CELL_BOUND))
		b[axis] = int(clampf(floorf(h / _cell_size), -CELL_BOUND, CELL_BOUND))
		var span : int = b[axis] - a[axis] + 1
		if span > limit:
			return []
		total *= span
		if total > limit:
			return []
	return [a, b]

func _store(lo: Vector3, hi: Vector3) -> void:
	var id := _lo.size()
	_lo.append(lo)
	_hi.append(hi)
	var cell_range := _cell_range(lo, hi, MAX_CELLS_PER_STORED_BOX)
	if cell_range.is_empty():
		_wide.append(id)
		return
	var a : Vector3i = cell_range[0]
	var b : Vector3i = cell_range[1]
	for x in range(a.x, b.x + 1):
		for y in range(a.y, b.y + 1):
			for z in range(a.z, b.z + 1):
				var key := Vector3i(x, y, z)
				if _cells.has(key):
					_cells[key].append(id)
				else:
					_cells[key] = PackedInt32Array([id])

func _is_touching(lo: Vector3, hi: Vector3, id: int) -> bool:
	var slo := _lo[id]
	var shi := _hi[id]
	return not (lo.x > shi.x or slo.x > hi.x or lo.y > shi.y or slo.y > hi.y or lo.z > shi.z or slo.z > hi.z)

## Ids of the stored boxes touching [lo, hi] (may repeat). With `first_only`
## it stops at the first one found.
func _touching(lo: Vector3, hi: Vector3, first_only: bool) -> PackedInt32Array:
	var found := PackedInt32Array()
	var cell_range := _cell_range(lo, hi, MAX_CELLS_PER_QUERY)
	if cell_range.is_empty():
		for id in range(_lo.size()):
			if _is_touching(lo, hi, id):
				found.append(id)
				if first_only:
					return found
		return found
	for id in _wide:
		if _is_touching(lo, hi, id):
			found.append(id)
			if first_only:
				return found
	var a : Vector3i = cell_range[0]
	var b : Vector3i = cell_range[1]
	for x in range(a.x, b.x + 1):
		for y in range(a.y, b.y + 1):
			for z in range(a.z, b.z + 1):
				var ids = _cells.get(Vector3i(x, y, z))
				if ids == null:
					continue
				for id in ids:
					if _is_touching(lo, hi, id):
						found.append(id)
						if first_only:
							return found
	return found
