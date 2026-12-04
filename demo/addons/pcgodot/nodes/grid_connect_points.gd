@tool
extends LoomNodeBase
## Joins consecutive input points with an L-shaped run of grid cells: along one
## horizontal axis first, then along the other. Each emitted point is a cell on
## that run, tagged with the index of the segment it belongs to.

const LoomGridConnectPointsNodeSettings = preload("res://addons/pcgodot/nodes/grid_connect_points_settings.gd")

const MIN_CELL_SIZE := 0.0001

func _init():
	meta_node = {
		"title" : "Grid Connect Points",
		"settings" : LoomGridConnectPointsNodeSettings,
		"ins" : [{ "label": "In" }],
		"outs" : [{ "label" : "Cells" }],
		"aliases" : ["connect points", "grid path", "orthogonal path"],
		"category" : "Spatial",
		"tooltip" : "Links each point to the next one with a right-angled path of grid cells on the XZ plane.\nThe path never steps along Y: every cell of a segment stays at the Y of the segment's first cell.",
	}

func execute(ctx : LoomData.EvaluationContext):
	var route : LoomData.Data = require_input(0, ctx, "Input 'In'")
	if route == null:
		return
	var waypoints := route.getVector3Container(LoomData.AttrPosition)
	if waypoints.size() != route.size():
		setError("Input must provide position for each point")
		return

	var cell := Vector3(
		maxf(absf(settings.cell_size.x), MIN_CELL_SIZE),
		maxf(absf(settings.cell_size.y), MIN_CELL_SIZE),
		maxf(absf(settings.cell_size.z), MIN_CELL_SIZE))
	var stops : Array[Vector3i] = []
	for p : Vector3 in waypoints:
		stops.append(Vector3i(roundi(p.x / cell.x), roundi(p.y / cell.y), roundi(p.z / cell.z)))

	var keep_ends : bool = settings.include_input_points
	# With the input points excluded, no cell that holds one may appear in the
	# output, wherever on a path it lies.
	var banned := {}
	if not keep_ends:
		for stop : Vector3i in stops:
			banned[stop] = true
	var axes : Array[int] = [Vector3i.AXIS_X, Vector3i.AXIS_Z]
	if settings.axis_order != LoomGridConnectPointsNodeSettings.eAxisOrder.XThenZ:
		axes.reverse()

	var trail : Array[Vector3i] = []
	var segment_of := PackedInt32Array()
	var visited := {}

	# A lone point has no segment to walk but can still be reported.
	if stops.size() == 1 and keep_ends:
		_visit(stops[0], 0, trail, segment_of, visited, banned)

	for segment : int in stops.size() - 1:
		var goal : Vector3i = stops[segment + 1]
		var cursor : Vector3i = stops[segment]
		# Later segments start on the cell the previous one ended on, which is
		# already part of the trail.
		if keep_ends and segment == 0:
			_visit(cursor, segment, trail, segment_of, visited, banned)
		for axis : int in axes:
			var heading : int = signi(goal[axis] - cursor[axis])
			while cursor[axis] != goal[axis]:
				cursor[axis] += heading
				_visit(cursor, segment, trail, segment_of, visited, banned)
		# The walk ends on the goal unless the two stops are on different Y
		# levels; in that case the goal cell is added on its own.
		if keep_ends and cursor != goal:
			_visit(goal, segment, trail, segment_of, visited, banned)

	var result := LoomData.Data.new()
	result.addCommonStreams(trail.size())
	var out_positions := result.getVector3Container(LoomData.AttrPosition)
	var out_sizes := result.getVector3Container(LoomData.AttrSize)
	for i : int in trail.size():
		var coord : Vector3i = trail[i]
		out_positions[i] = Vector3(float(coord.x) * cell.x, float(coord.y) * cell.y, float(coord.z) * cell.z)
		out_sizes[i] = cell
	if settings.path_index_attribute != "":
		result.registerStream(settings.path_index_attribute, segment_of, LoomData.DataType.Int)
	set_output(0, result)

## Appends a cell to the trail, unless it is banned. With deduplication on, a
## cell that is already on the trail is not added again.
func _visit(coord : Vector3i, segment : int, trail : Array[Vector3i], segment_of : PackedInt32Array, visited : Dictionary, banned : Dictionary) -> void:
	if banned.has(coord):
		return
	if settings.deduplicate_cells and visited.has(coord):
		return
	visited[coord] = true
	trail.append(coord)
	segment_of.push_back(segment)
