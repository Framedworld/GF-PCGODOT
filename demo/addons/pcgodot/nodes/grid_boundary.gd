@tool
extends LoomNodeBase
## Finds the outline of a set of filled grid cells. Every cell side that faces
## an empty neighbour becomes an "edge" point (a wall segment), and every
## outline vertex where the boundary turns becomes a "corner" point. Only the
## four horizontal neighbours count, so each Y layer is outlined on its own.

const LoomGridBoundaryNodeSettings = preload("res://addons/pcgodot/nodes/grid_boundary_settings.gd")

## Horizontal neighbour directions, in the order edges are emitted per cell.
const SIDES : Array[Vector3i] = [Vector3i(1, 0, 0), Vector3i(-1, 0, 0), Vector3i(0, 0, 1), Vector3i(0, 0, -1)]
const MIN_CELL_SIZE := 0.0001

func _init():
	meta_node = {
		"title" : "Grid Boundary",
		"settings" : LoomGridBoundaryNodeSettings,
		"ins" : [{ "label": "Filled Cells" }],
		"outs" : [{ "label" : "Edges" }, { "label" : "Corners" }, { "label" : "All" }],
		"aliases" : ["boundary", "walls from cells", "grid edges"],
		"category" : "Spatial",
		"tooltip" : "Outputs a point for every open side and every outline corner of the filled grid cells.\nOnly neighbours on the XZ plane are tested: cells stacked on different Y levels are outlined level by level and never produce floor or ceiling points.",
	}

func execute(ctx : LoomData.EvaluationContext):
	var cells_in : LoomData.Data = get_input(0)
	if cells_in == null:
		_reject(ctx, "Input not found")
		return
	var cell_positions := cells_in.getVector3Container(LoomData.AttrPosition)
	if cell_positions.size() != cells_in.size():
		_reject(ctx, "Input must provide position for each filled cell")
		return

	var cell := Vector3(
		maxf(absf(settings.cell_size.x), MIN_CELL_SIZE),
		maxf(absf(settings.cell_size.y), MIN_CELL_SIZE),
		maxf(absf(settings.cell_size.z), MIN_CELL_SIZE))

	# Unique cells in first-seen order; the dictionary doubles as the lookup.
	var filled := {}
	for p : Vector3 in cell_positions:
		filled[Vector3i(roundi(p.x / cell.x), roundi(p.y / cell.y), roundi(p.z / cell.z))] = true

	var edges := _new_batch()
	var corners := _new_batch()
	var thickness : float = settings.wall_thickness
	var height : float = settings.wall_height
	var half_x : float = cell.x * 0.5
	var half_z : float = cell.z * 0.5
	var wall_along_x := Vector3(cell.x, height, thickness)
	var wall_along_z := Vector3(thickness, height, cell.z)
	var post := Vector3(thickness, height, thickness)
	var want_corners : bool = settings.include_corners
	# A vertex is shared by up to four cells; it is emitted by the first one.
	var visited_vertices := {}

	for coord : Vector3i in filled:
		var center := Vector3(float(coord.x) * cell.x, float(coord.y) * cell.y, float(coord.z) * cell.z)
		for side : Vector3i in SIDES:
			if filled.has(coord + side):
				continue
			var mid := center + Vector3(float(side.x) * half_x, 0.0, float(side.z) * half_z)
			var outward := Vector3(float(side.x), 0.0, float(side.z))
			if side.x != 0:
				# The wall of an X-facing side runs along Z, hence the quarter turn.
				_push(edges, mid, Vector3(0.0, 90.0, 0.0), wall_along_z, outward, "edge")
			else:
				_push(edges, mid, Vector3.ZERO, wall_along_x, outward, "edge")

		if not want_corners:
			continue
		for dx : int in [-1, 1]:
			for dz : int in [-1, 1]:
				# Vertices live on a lattice twice as fine as the cells.
				var vertex := Vector3i(coord.x * 2 + dx, coord.y, coord.z * 2 + dz)
				if visited_vertices.has(vertex) or not _outline_turns_at(filled, coord, dx, dz):
					continue
				visited_vertices[vertex] = true
				var at := center + Vector3(float(dx) * half_x, 0.0, float(dz) * half_z)
				_push(corners, at, Vector3.ZERO, post, Vector3(float(dx), 0.0, float(dz)).normalized(), "corner")

	set_output(0, _batch_to_data(edges))
	set_output(1, _batch_to_data(corners))
	set_output(2, _batch_to_data(_joined(edges, corners)))

## Missing or unusable input: a quiet empty result on every port while the
## editor previews an unowned graph, an error otherwise.
func _reject(ctx : LoomData.EvaluationContext, message : String) -> void:
	if not is_ownerless_preview(ctx):
		setError(message)
		return
	var nothing := LoomData.Data.new()
	for port : int in 3:
		set_output(port, nothing)

## Looks at the vertex of `coord` towards (dx, dz). `coord` itself is filled;
## the answer depends on the three other cells around that vertex. The outline
## turns there unless it runs straight past (one side neighbour only) or the
## vertex is interior (all four cells filled).
func _outline_turns_at(filled : Dictionary, coord : Vector3i, dx : int, dz : int) -> bool:
	var beside_x : bool = filled.has(coord + Vector3i(dx, 0, 0))
	var beside_z : bool = filled.has(coord + Vector3i(0, 0, dz))
	var across : bool = filled.has(coord + Vector3i(dx, 0, dz))
	if beside_x != beside_z:
		return across
	return not (beside_x and across)

## A batch is the column data of one output: positions, rotations, sizes,
## normals and type names, in that order.
func _new_batch() -> Array:
	return [PackedVector3Array(), PackedVector3Array(), PackedVector3Array(), PackedVector3Array(), PackedStringArray()]

func _push(batch : Array, at : Vector3, euler : Vector3, extent : Vector3, normal : Vector3, kind : String) -> void:
	batch[0].push_back(at)
	batch[1].push_back(euler)
	batch[2].push_back(extent)
	batch[3].push_back(normal)
	batch[4].push_back(kind)

func _joined(first : Array, second : Array) -> Array:
	var both := _new_batch()
	for column : int in both.size():
		both[column].append_array(first[column])
		both[column].append_array(second[column])
	return both

func _batch_to_data(batch : Array) -> LoomData.Data:
	var data := LoomData.Data.new()
	data.registerStream(LoomData.AttrPosition, batch[0], LoomData.DataType.Vector)
	data.registerStream(LoomData.AttrRotation, batch[1], LoomData.DataType.Vector)
	data.registerStream(LoomData.AttrSize, batch[2], LoomData.DataType.Vector)
	if settings.normal_attribute != "":
		data.registerStream(settings.normal_attribute, batch[3], LoomData.DataType.Vector)
	if settings.type_attribute != "":
		data.registerStream(settings.type_attribute, batch[4], LoomData.DataType.String)
	return data
