@tool
extends LoomNodeBase

## Replaces every input point by a set of points spread over the box that point
## covers (its bounds, or its size when it has no bounds). Three layouts exist:
## a regular grid, a low-discrepancy sequence in two or three dimensions, and a
## blue-noise pattern in the XZ plane read from a precomputed texture.
##
## Volume Sampler builds on this script.

const _NOISE_IMAGE : Image = preload("res://addons/pcgodot/resources/bluenoise256.png")

# Blue-noise positions, two entries (u, v in 0..1) per texel, ordered by the rank
# stored in the texel. Any prefix of the order is itself evenly spread, which is
# what lets a node take just the first N entries.
# Nodes may run on several worker threads at once: the table is only ever read
# or built with the lock held, and it is assigned in one piece when complete.
static var _noise_positions := PackedFloat64Array()
static var _noise_lock := Mutex.new()

# Streams this node writes itself. With 'inherit_attributes' on they are not
# taken over from the input.
const _OWN_STREAMS := [
	LoomData.AttrPosition, LoomData.AttrRotation, LoomData.AttrRotationQuat,
	LoomData.AttrSize, LoomData.AttrBoundsMin, LoomData.AttrBoundsMax,
	LoomData.AttrDensity, LoomData.AttrSeed,
]

# Plastic-number steps of the two-dimensional low-discrepancy sequence.
const _PLASTIC := 1.32471795724474602596
const _STEP_U := 1.0 / _PLASTIC
const _STEP_V := 1.0 / ( _PLASTIC * _PLASTIC )

# For every output point the index of the input point it was made from. Only
# maintained while attributes are inherited.
var _remember_origin : bool = false
var _origin_of_point := PackedInt32Array()

func _init():
	meta_node = {
		"title" : "Sample Points",
		"settings" : LoomSamplePointsNodeSettings,
		"aliases" : ["Point Subdivision", "Blue Noise", "Quasi Random Points"],
		"category" : "Sampler",
		"ins" : [{ "label" : "In" }],
		"outs" : [{ "label" : "Out" }],
		"tooltip" : "Fills the volume of each input point with new points.\nChoose between a regular grid with a fixed spacing, a quasi-random (golden ratio) sequence and a blue-noise pattern.\n'Inherit Attributes' gives every new point the other attributes of the input point it came from.",
	}

# ---------------------------------------------------------------------------
# Editor hooks

## Only the parameters of the active layout get an input port.
func exposedAsInputNode( prop ):
	if settings.distribution != LoomSamplePointsNodeSettings.eDistribution.UniformGrid:
		return prop.name == "phase"
	var prop_name : String = prop.name
	return prop_name.begins_with( "max" ) or prop_name in [ "sampling_distance", "new_size_factor" ]

func onPropChanged( prop_name : String ):
	super.onPropChanged( prop_name )
	# Another layout means another set of ports.
	if prop_name == "distribution":
		initFromScript()

# ---------------------------------------------------------------------------
# Bookkeeping shared by the layouts

## Notes that the output points not yet attributed, up to `point_count`, were
## made from input point `origin`.
func _attribute_new_points( origin : int, point_count : int ) -> void:
	if not _remember_origin:
		return
	var known := _origin_of_point.size()
	if point_count <= known:
		return
	_origin_of_point.resize( point_count )
	for at in range( known, point_count ):
		_origin_of_point[at] = origin

# ---------------------------------------------------------------------------
# Regular grid

func _grid_layout( ctx : LoomData.EvaluationContext, regions : LoomData.TransformsStream, result : LoomData.Data ) -> void:
	var cap_x : int = maxi( 0, getSettingValue( ctx, "max_x" ) )
	var cap_y : int = maxi( 0, getSettingValue( ctx, "max_y" ) )
	var cap_z : int = maxi( 0, getSettingValue( ctx, "max_z" ) )
	var extent_factor : float = getSettingValue( ctx, "new_size_factor" )
	var spacing : float = getSettingValue( ctx, "sampling_distance" )
	if spacing <= 0.0:
		setError( "Sampling distance must be greater than zero" )
		return

	var positions := result.getVector3Container( LoomData.AttrPosition )
	var rotations := result.getVector3Container( LoomData.AttrRotation )
	var scales := result.getVector3Container( LoomData.AttrSize )
	# The room one grid point stands for. It is stored as bounds; only graphs
	# made before bounds existed still want it written into the scale.
	var as_scale : bool = settings.legacy_scale_from_extent
	var cell : Vector3 = Vector3.ONE * spacing * extent_factor
	var point_scale : Vector3 = cell if as_scale else Vector3.ONE
	var pitch : Vector3 = Vector3.ONE * spacing

	for region in regions.size():
		var room := regions.sizes[region]
		var columns : int = mini( max( 1, int( room.x / spacing ) ), cap_x )
		var layers : int = mini( max( 1, int( room.y / spacing ) ), cap_y )
		var rows : int = mini( max( 1, int( room.z / spacing ) ), cap_z )

		var cursor := positions.size()
		var grown := cursor + columns * layers * rows
		positions.resize( grown )
		rotations.resize( grown )
		scales.resize( grown )

		var euler : Vector3 = regions.eulers[region]
		var frame := Transform3D( LoomData.eulerToBasis( euler ), regions.positions[region] )
		# Counting from the middle keeps the grid centred for even counts too.
		var middle := Vector3( ( columns - 1 ) * 0.5, ( layers - 1 ) * 0.5, ( rows - 1 ) * 0.5 )
		for row in rows:
			for layer in layers:
				for column in columns:
					positions[cursor] = frame * ( Vector3( column - middle.x, layer - middle.y, row - middle.z ) * pitch )
					rotations[cursor] = euler
					scales[cursor] = point_scale
					cursor += 1
		_attribute_new_points( region, cursor )

	var total := positions.size()
	if total > 0 and not as_scale:
		var cells := PackedVector3Array()
		cells.resize( total )
		cells.fill( cell )
		result.setSymmetricBounds( cells )

# ---------------------------------------------------------------------------
# Low-discrepancy sequence

## Entry `number` of the two-dimensional sequence shifted by `shift`, laid out
## in the XZ plane of the unit cube.
static func _sequence_entry( number : int, shift : float ) -> Vector3:
	var raw := Vector2( shift + _STEP_U * number, shift + _STEP_V * number )
	var wrapped := Vector2( raw.x - floor( raw.x ), raw.y - floor( raw.y ) )
	return Vector3( wrapped.x, 0, wrapped.y )

func _sequence_layout( ctx : LoomData.EvaluationContext, regions : LoomData.TransformsStream, result : LoomData.Data ) -> void:
	var flat : bool = settings.distribution == LoomSamplePointsNodeSettings.eDistribution.QuasiRandom2D
	var positions := result.getVector3Container( LoomData.AttrPosition )
	var rotations := result.getVector3Container( LoomData.AttrRotation )
	var scales := result.getVector3Container( LoomData.AttrSize )
	var shift : float = getSettingValue( ctx, "phase" )
	var point_scale : Vector3 = Vector3.ONE * getSettingValue( ctx, "size" )

	var group_sizes : Array[int] = settings.groups
	if group_sizes.is_empty():
		setError( "Define number of points in the group array")
		return

	var write_groups : bool = settings.out_group_id != ""
	var group_of_point := PackedInt32Array()
	if write_groups:
		group_of_point = result.addStream( settings.out_group_id, LoomData.DataType.Int )

	var per_region := 0
	for group_size in group_sizes:
		per_region += group_size
	per_region = maxi( per_region, 0 )

	# The flat sequence is the same for every region. The 3D one takes its
	# height from the node's random generator, one draw per point, so it has to
	# be produced point by point in output order.
	var flat_entries := PackedVector3Array()
	if flat:
		flat_entries.resize( per_region )
		for number in per_region:
			flat_entries[number] = _sequence_entry( number, shift )

	for region in regions.size():
		var cursor := positions.size()
		var grown := cursor + per_region
		positions.resize( grown )
		rotations.resize( grown )
		scales.resize( grown )
		if write_groups:
			group_of_point.resize( grown )

		var euler : Vector3 = regions.eulers[region]
		var room : Vector3 = regions.sizes[region]
		var frame := Transform3D( LoomData.eulerToBasis( euler ), regions.positions[region] )
		# Unit cube coordinates run from 0 to 1; the region is centred on its
		# point, except in height for the flat layout, which stays on the plane.
		var corner := -room * 0.5
		if flat:
			corner.y = 0.0

		var group := 0
		var group_end : int = group_sizes[0]
		for number in per_region:
			var in_cube : Vector3
			if flat:
				in_cube = flat_entries[number]
			else:
				in_cube = _sequence_entry( number, shift )
				in_cube.y = rng.randf()
			positions[cursor] = frame * ( in_cube * room + corner )
			rotations[cursor] = euler
			scales[cursor] = point_scale
			if write_groups:
				# Empty and negative group sizes simply never receive a point;
				# the last group takes whatever is left over.
				while number >= group_end and group + 1 < group_sizes.size():
					group += 1
					group_end += group_sizes[group]
				group_of_point[cursor] = group
			cursor += 1
		_attribute_new_points( region, cursor )

# ---------------------------------------------------------------------------
# Blue noise

## The shared blue-noise table, built on first use. Empty only if the texture
## could not be read.
static func _noise_table() -> PackedFloat64Array:
	_noise_lock.lock()
	if _noise_positions.is_empty():
		_noise_positions = _read_noise_texture()
	var table := _noise_positions
	_noise_lock.unlock()
	return table

## Texel positions of the noise texture sorted by texel rank. The rank is spread
## over the red (high), green and blue (low) channels.
static func _read_noise_texture() -> PackedFloat64Array:
	var image : Image = _NOISE_IMAGE
	if image.get_format() != Image.FORMAT_RGBA8:
		# The loop below relies on four bytes per texel.
		image = image.duplicate()
		image.convert( Image.FORMAT_RGBA8 )
	var width := image.get_width()
	var height := image.get_height()
	var texel_count := width * height
	var bytes := image.get_data()
	# Rank and texel number are packed into one integer, so a plain numeric
	# sort orders the texels by rank.
	var ranked := PackedInt64Array()
	ranked.resize( texel_count )
	for texel in texel_count:
		var red : int = bytes[texel * 4]
		var green : int = bytes[texel * 4 + 1]
		var blue : int = bytes[texel * 4 + 2]
		ranked[texel] = ( ( red << 16 ) + green * 256 + blue ) * texel_count + texel
	ranked.sort()

	var texel_u := 1.0 / float( width )
	var texel_v := 1.0 / float( height )
	var table := PackedFloat64Array()
	table.resize( texel_count * 2 )
	for at in texel_count:
		var texel := ranked[at] % texel_count
		table[at * 2] = ( texel % width ) * texel_u
		table[at * 2 + 1] = ( texel / width ) * texel_v
	return table

func _noise_layout( ctx : LoomData.EvaluationContext, regions : LoomData.TransformsStream, result : LoomData.Data ) -> void:
	var positions := result.getVector3Container( LoomData.AttrPosition )
	var rotations := result.getVector3Container( LoomData.AttrRotation )
	var scales := result.getVector3Container( LoomData.AttrSize )
	# The phase has no effect on this layout, but a value wired to its port is
	# still read like the others.
	var _shift : float = getSettingValue( ctx, "phase" )
	var point_scale : Vector3 = Vector3.ONE * getSettingValue( ctx, "size" )
	var requested : int = getSettingValue( ctx, "num_samples" )
	var tries := maxi( 0, requested )

	var table := _noise_table()
	if table.is_empty():
		setError( "Blue noise samples could not be loaded" )
		return
	var entry_count : int = table.size() / 2
	var node_seed : int = effective_seed()
	var scale_with_region : bool = settings.legacy_scale_from_extent

	for region in regions.size():
		var euler : Vector3 = regions.eulers[region]
		var room : Vector3 = regions.sizes[region]
		var frame := Transform3D( LoomData.eulerToBasis( euler ), regions.positions[region] )
		# The square pattern is stretched over the longer side of the region
		# and whatever falls outside the shorter side is dropped, so a narrow
		# region yields fewer points than were asked for.
		var side : float = maxf( room.x, room.z )
		var stretch := Vector3( side, 1.0, side )
		var reach_x : float = min( room.x, side ) * 0.5
		var reach_z : float = min( room.z, side ) * 0.5
		var region_scale : Vector3 = point_scale * room if scale_with_region else point_scale
		# Each region starts at its own place in the table, 256 entries apart,
		# so neighbouring regions do not repeat one pattern.
		var first_entry : int = posmod( node_seed + region * 256, entry_count )
		for number in tries:
			var entry : int = ( number + first_entry ) % entry_count
			var spot := Vector3( table[entry * 2] - 0.5, 0, table[entry * 2 + 1] - 0.5 ) * stretch
			if absf( spot.x ) > reach_x or absf( spot.z ) > reach_z:
				continue
			positions.append( frame * spot )
			rotations.append( euler )
			scales.append( region_scale )
		_attribute_new_points( region, positions.size() )

# ---------------------------------------------------------------------------
# Finishing the output

## Every sampler output carries a density of one and a seed derived from the
## point position and the node seed.
func _add_density_and_seed( result : LoomData.Data ) -> void:
	var densities : PackedFloat32Array = result.addStream( LoomData.AttrDensity, LoomData.DataType.Float )
	densities.fill( 1.0 )
	var positions := result.getVector3Container( LoomData.AttrPosition )
	var seeds := LoomData.point_seed_stream( positions, effective_seed() )
	result.registerStream( LoomData.AttrSeed, seeds, LoomData.DataType.Int )

## Gives each output point the input attributes of the point it was made from.
## Streams the node writes itself, and names already present in the output, are
## left alone. A one-element (broadcast) stream is copied as it is.
func _inherit_attributes( source : LoomData.Data, result : LoomData.Data ) -> void:
	for stream_name in source.streams:
		if _OWN_STREAMS.has( StringName( stream_name ) ) or result.streams.has( stream_name ):
			continue
		var stream = source.streams[stream_name]
		var values
		if stream.container.size() == 1:
			values = stream.container.duplicate()
		else:
			values = source.filteredStream( stream, _origin_of_point )
		if values != null:
			result.registerStream( stream_name, values, stream.data_type )

func _finish( source : LoomData.Data, result : LoomData.Data ) -> void:
	_add_density_and_seed( result )
	if _remember_origin:
		_inherit_attributes( source, result )
	set_output( 0, result )

func execute( ctx : LoomData.EvaluationContext ):
	var source : LoomData.Data = require_input( 0, ctx )
	if source == null:
		return
	var result := LoomData.Data.new()
	result.addCommonStreams( 0 )
	_remember_origin = settings.inherit_attributes
	_origin_of_point = PackedInt32Array()
	if source.size() == 0:
		# No points in, no points out, but with the same streams as usual.
		_finish( source, result )
		return
	# When the input has a rotation_quat stream, the Euler angles the layouts
	# read from `regions` are derived from it, so the quaternion decides.
	var regions : LoomData.TransformsStream = source.getTransformsStream()
	if regions == null:
		setError( "Input does not provide position, rotation or scale streams" )
		return

	# A point covers its bounds box. Points without bounds streams fall back to
	# their size, which is where older graphs kept the extent.
	var boxes := source.getEffectiveBounds()
	var lows : PackedVector3Array = boxes.min
	var highs : PackedVector3Array = boxes.max
	var rooms := PackedVector3Array()
	rooms.resize( regions.sizes.size() )
	for at in rooms.size():
		rooms[at] = highs[at] - lows[at]
	regions.sizes = rooms

	match settings.distribution:
		LoomSamplePointsNodeSettings.eDistribution.UniformGrid:
			_grid_layout( ctx, regions, result )
		LoomSamplePointsNodeSettings.eDistribution.BlueNoise2D:
			_noise_layout( ctx, regions, result )
		_:
			_sequence_layout( ctx, regions, result )

	_finish( source, result )
	_remember_origin = false
