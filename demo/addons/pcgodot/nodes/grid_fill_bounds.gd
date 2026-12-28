@tool
extends LoomNodeBase
## Fills boxes with grid cells and emits one point per cell. The boxes come
## from the input points (position = centre, size = extent) or, with nothing
## connected, from the box described in the settings. A cell that several
## boxes cover is emitted once, for the first box that reaches it.

const LoomGridFillBoundsNodeSettings = preload("res://addons/pcgodot/nodes/grid_fill_bounds_settings.gd")

const MIN_CELL_SIZE := 0.0001
## Fraction of a step by which a world-anchored box is widened, so a cell that
## sits exactly on the box face is not lost to float error.
const ANCHOR_SLACK := 1e-4

func _init():
	meta_node = {
		"title" : "Grid Fill Bounds",
		"settings" : LoomGridFillBoundsNodeSettings,
		"ins" : [{ "label": "Bounds", "optional": true }],
		"outs" : [{ "label" : "Cells" }],
		"category" : "Sampler",
		"tooltip" : "Emits a point for each grid cell that fits in the input bounds. With no input connected, the bounds from the settings are filled instead.\nWorld Anchored places cells on world-space multiples of cell_size, so the result does not depend on how the area is split into boxes; otherwise cells are centred in each box.",
	}

func execute(ctx : LoomData.EvaluationContext):
	var cell := Vector3(
		maxf(absf(settings.cell_size.x), MIN_CELL_SIZE),
		maxf(absf(settings.cell_size.y), MIN_CELL_SIZE),
		maxf(absf(settings.cell_size.z), MIN_CELL_SIZE))
	var boxes : LoomData.Data = get_optional_input(0)
	var cells := PackedVector3Array()
	var owners := PackedInt32Array()
	var taken := {}

	if settings.use_input_bounds and boxes != null:
		var box_count : int = boxes.size()
		if box_count == 0:
			# Connected but empty: there is nothing to fill.
			set_output(0, LoomData.Data.new())
			return
		var centers := boxes.getVector3Container(LoomData.AttrPosition)
		var extents := boxes.getVector3Container(LoomData.AttrSize)
		if centers.size() != box_count:
			if is_ownerless_preview(ctx):
				set_output(0, LoomData.Data.new())
			else:
				setError("Input bounds must provide position for each point")
			return
		for box : int in box_count:
			if cells.size() >= settings.max_points:
				break
			var extent : Vector3 = settings.bounds_size
			if extents.size() == box_count:
				extent = extents[box]
			elif extents.size() == 1:
				extent = extents[0]
			_fill_box(centers[box], extent, cell, box, cells, owners, taken)
	else:
		_fill_box(settings.bounds_center, settings.bounds_size, cell, 0, cells, owners, taken)

	var cell_count : int = cells.size()
	var result := LoomData.Data.new()
	if settings.copy_input_attributes and boxes != null and boxes.size() > 0:
		for key in boxes.streams:
			var held : int = boxes.streams[key].container.size()
			if held != boxes.size() and held != 1:
				setError("Input stream %s must have %d values or 1 value (got %d)" % [boxes.streams[key].name, boxes.size(), held])
				return
		result = _inherit_streams(boxes, owners)
	else:
		result.addCommonStreams(cell_count)

	# Inherited data may lack any of the transform streams; make sure all three
	# exist, then overwrite position and size with the cell layout.
	var out_positions = result.cloneStream(LoomData.AttrPosition)
	if out_positions == null:
		out_positions = _add_vector_stream(result, LoomData.AttrPosition, cell_count)
	var out_sizes = result.cloneStream(LoomData.AttrSize)
	if out_sizes == null:
		out_sizes = _add_vector_stream(result, LoomData.AttrSize, cell_count)
	if not result.hasStream(LoomData.AttrRotation):
		_add_vector_stream(result, LoomData.AttrRotation, cell_count)
	for i : int in cell_count:
		out_positions[i] = cells[i]
		out_sizes[i] = cell

	if settings.source_index_attribute != "":
		result.registerStream(settings.source_index_attribute, owners, LoomData.DataType.Int)

	# A density inherited from the source box is kept. Seeds never are: every
	# cell is a new point at a new place.
	if not result.hasStream(LoomData.AttrDensity):
		var density := PackedFloat32Array()
		density.resize(cell_count)
		density.fill(1.0)
		result.registerStream(LoomData.AttrDensity, density, LoomData.DataType.Float)
	result.registerStream(LoomData.AttrSeed, LoomData.point_seed_stream(cells, effective_seed()), LoomData.DataType.Int)

	set_output(0, result)

## Adds the cells of one box to `cells` (and the box index to `owners`),
## skipping grid cells already present in `taken`. Never goes past the point
## budget.
func _fill_box(center : Vector3, extent : Vector3, cell : Vector3, box : int,
		cells : PackedVector3Array, owners : PackedInt32Array, taken : Dictionary) -> void:
	var xs := _axis_samples(center.x, extent.x, cell.x)
	var ys := PackedFloat32Array([center.y])
	if settings.fill_y_axis:
		ys = _axis_samples(center.y, extent.y, cell.y)
	var zs := _axis_samples(center.z, extent.z, cell.z)
	var budget : int = settings.max_points
	for x : float in xs:
		for y : float in ys:
			for z : float in zs:
				var slot := Vector3i(roundi(x / cell.x), roundi(y / cell.y), roundi(z / cell.z))
				if cells.size() >= budget:
					return
				if taken.has(slot):
					continue
				taken[slot] = true
				cells.push_back(Vector3(x, y, z))
				owners.push_back(box)

## Cell centres along one axis of a box.
func _axis_samples(center : float, extent : float, step : float) -> PackedFloat32Array:
	var samples := PackedFloat32Array()
	if settings.world_anchored:
		# Whole multiples of step inside the (slightly widened) box, so the
		# values depend on the multiple alone and not on where the box begins.
		var reach := absf(extent) * 0.5
		var slack := step * ANCHOR_SLACK
		var lowest := ceili((center - reach - slack) / step)
		var highest := floori((center + reach + slack) / step)
		for multiple : int in range(lowest, highest + 1):
			samples.push_back(float(multiple) * step)
		return samples
	# Box-centred: as many cells as fit (at least one), spread around the centre.
	var fitting : int = maxi(1, roundi(absf(extent) / step))
	var start := center - (float(fitting - 1) * step * 0.5)
	samples.resize(fitting)
	for i : int in fitting:
		samples[i] = start + float(i) * step
	return samples

## New Data in which cell i carries the attribute values of box owners[i]; a
## single-value stream applies to every box. Tags are carried over as well.
func _inherit_streams(boxes : LoomData.Data, owners : PackedInt32Array) -> LoomData.Data:
	var inherited := LoomData.Data.new()
	var cell_count : int = owners.size()
	for key in boxes.streams:
		var stream : Dictionary = boxes.streams[key]
		var from = stream.container
		var from_size : int = from.size()
		var column = LoomData.Data.newContainerOfType(stream.data_type)
		column.resize(cell_count)
		for i : int in cell_count:
			column[i] = from[LoomData.bcast_idx(from_size, owners[i])]
		inherited.registerStream(stream.name, column, stream.data_type)
	inherited.tags = boxes.tags.duplicate()
	return inherited

## Adds a Vector stream with one (zero) value per cell and returns its container.
func _add_vector_stream(data : LoomData.Data, stream_name : String, count : int) -> PackedVector3Array:
	var column : PackedVector3Array = data.addStream(stream_name, LoomData.DataType.Vector)
	column.resize(count)
	return column
