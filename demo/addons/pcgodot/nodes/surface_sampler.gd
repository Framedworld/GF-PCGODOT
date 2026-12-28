@tool
extends LoomNodeBase

## Scatters random points: inside the box of every input point (or of every
## mesh in a 'node' stream), or directly on surface data.

const LoomSurfaceSamplerNodeSettings = preload("res://addons/pcgodot/nodes/surface_sampler_settings.gd")

func _init():
	meta_node = {
		"title" : "Surface Sampler",
		"settings" : LoomSurfaceSamplerNodeSettings,
		"ins" : [{ "label": "In" }],
		"outs" : [{ "label" : "Out" }],
		"aliases" : ["Surface Sampler"],
		"category" : "Sampler",
		"tooltip" : "Samples points randomly inside the bounds of the input points,\nor across the world-space AABBs of a 'node' mesh stream (Get Landscape Data idiom).\nSurface data (Get Surface Data, composites) is sampled on the surface itself, UE style.",
	}

## UE parity: with use_bounding_shape the node gains a "Bounding Shape" input.
## Off (default) keeps today's single input, so saved parameter-port links keep
## their indices.
func getMeta() -> Dictionary:
	if settings != null and settings.get( "use_bounding_shape" ) == true:
		meta_node.ins = [{ "label": "In" }, { "label": "Bounding Shape", "optional": true }]
	else:
		meta_node.ins = [{ "label": "In" }]
	return meta_node

## Rebuild the ports when the setting that changes them is edited (same
## pattern as sample_points). Guarded with has_method so the element stays valid
## when the port-building code lives on an editor widget.
func onPropChanged( prop_name : String ):
	super.onPropChanged( prop_name )
	if prop_name == "use_bounding_shape" and has_method( "initFromScript" ):
		call( "initFromScript" )

## The bounding input as a shape (spatial data, or point boxes), or null.
func _bounding_shape() -> LoomSpatial:
	if settings.get( "use_bounding_shape" ) != true:
		return null
	var raw = get_optional_input( 1 )
	if not ( raw is LoomData.Data ):
		return null
	if raw.shape != null:
		return raw.shape
	if raw.size() > 0 and raw.hasStream( LoomData.AttrPosition ):
		return LoomPointsVolume.from_data( raw )
	return null

## Surface data input: sample the surface itself (LoomSpatial.sample_surface),
## restricted to the bounding shape when one is connected.
func _execute_shape( ctx : LoomData.EvaluationContext, in_data : LoomData.Data, seed_val : int ) -> void:
	var shape : LoomSpatial = in_data.shape
	if shape.get_kind() != LoomData.Kind.Surface:
		setError( "Surface Sampler needs surface data; got %s (use Volume Sampler, Sample Spline or To Point)" % shape.get_type_name() )
		return
	var bounding := _bounding_shape()
	if bounding != null:
		# The composite keeps the terrain's paint layers (LoomCompositeShape.get_layers).
		shape = LoomCompositeShape.new( LoomSpatial.Op.Intersection, shape, bounding, LoomSpatial.DENSITY_BINARY )
	var opts := {
		"points_per_square_meter": float( getSettingValue( ctx, "points_per_square_meter", 0.1 ) ),
		"point_extents": getSettingValue( ctx, "point_extents", Vector3.ONE ),
		"looseness": float( getSettingValue( ctx, "looseness", 1.0 ) ),
		"apply_density": bool( getSettingValue( ctx, "apply_density_to_points", true ) ),
		"point_steepness": float( getSettingValue( ctx, "point_steepness", 0.5 ) ),
		"keep_zero_density": bool( getSettingValue( ctx, "keep_zero_density_points", false ) ),
		"align_to_normal": bool( getSettingValue( ctx, "align_to_normal", false ) ),
		"point_size": getSettingValue( ctx, "point_size", Vector3.ONE ),
		"max_candidates": int( getSettingValue( ctx, "max_candidates", LoomSpatial.DEFAULT_MAX_CANDIDATES ) ),
		"seed": seed_val,
		"write_layers": bool( getSettingValue( ctx, "write_terrain_layers", true ) ),
		"layer_prefix": str( getSettingValue( ctx, "terrain_layer_prefix", "layer_" ) ),
	}
	if settings.get( "shape_sampling" ) == LoomSurfaceSamplerNodeSettings.eShapeSampling.Count:
		opts["num_points"] = maxi( 0, int( getSettingValue( ctx, "num_points", 40 ) ) )
	var errors : Array = []
	var out := LoomSpatial.sample_surface( shape, opts, errors )
	if errors.size() > 0:
		setError( errors[0] )
	out.tags = in_data.tags.duplicate()
	out.data_attrs = in_data.data_attrs.duplicate( true )
	set_output( 0, out )

## Point inputs with a bounding shape: keep the samples inside it, scaling their
## density by the bounding density.
func _apply_bounding( out_data : LoomData.Data, bounding : LoomSpatial ) -> LoomData.Data:
	var positions := out_data.getVector3Container( LoomData.AttrPosition )
	var dens : PackedFloat32Array = out_data.getContainerChecked( LoomData.AttrDensity, LoomData.DataType.Float )
	var keep := PackedInt32Array()
	for i in range( positions.size() ):
		var b := bounding.sample_density( positions[i] )
		if b > 0.0:
			dens[i] = dens[i] * b
			keep.append( i )
	out_data.registerStream( LoomData.AttrDensity, dens, LoomData.DataType.Float )
	return out_data.filter( keep )

func execute( ctx : LoomData.EvaluationContext ):
	var in_data : LoomData.Data = require_input( 0, ctx, "Input 'In'" )
	if in_data == null:
		return
	var node_seed : int = derive_seed( graph_seed, int( getSettingValue( ctx, "random_seed", 12345 ) ) )
	if in_data.shape != null:
		_execute_shape( ctx, in_data, node_seed )
		return
	if in_data.size() == 0:
		set_output( 0, LoomData.Data.new() )
		return

	var boxes := _sampling_boxes( in_data )
	if boxes.is_empty():
		return
	# A negative count has nothing to scatter; treat it as zero instead of
	# letting the container resizes fail.
	var per_box : int = maxi( 0, int( getSettingValue( ctx, "num_points", 40 ) ) )
	var extent : Vector3 = getSettingValue( ctx, "point_size", Vector3.ONE )

	var out_data := _scatter_in_boxes( boxes, per_box, extent, node_seed )
	var bounding := _bounding_shape()
	if bounding != null:
		out_data = _apply_bounding( out_data, bounding )
	set_output( 0, out_data )

## The oriented boxes to scatter in, as { centers, sizes, eulers } (three arrays
## of equal length). Point inputs give one box per point. Without transform
## streams a 'node' stream of MeshInstance3Ds is accepted instead (what Get
## Landscape Data emits) and each mesh contributes its world-space bounds.
## Returns an empty dictionary after reporting an error.
func _sampling_boxes( in_data : LoomData.Data ) -> Dictionary:
	var trs := in_data.getTransformsStream()
	if trs != null:
		return { "centers": trs.positions, "sizes": trs.sizes, "eulers": trs.eulers }

	var mesh_nodes = in_data.findStream( "node" )
	if mesh_nodes == null:
		setError( "Input does not provide position/rotation/size streams or a 'node' mesh stream" )
		return {}
	var centers := PackedVector3Array()
	var sizes := PackedVector3Array()
	var eulers := PackedVector3Array()
	for candidate in mesh_nodes.container:
		var mesh_instance := candidate as MeshInstance3D
		if mesh_instance == null or mesh_instance.mesh == null:
			continue
		var local_bounds : AABB = mesh_instance.mesh.get_aabb()
		var xform : Transform3D = mesh_instance.global_transform
		centers.append( xform * local_bounds.get_center() )
		sizes.append( local_bounds.size * xform.basis.get_scale() )
		eulers.append( LoomData.basisToEuler( xform.basis.orthonormalized() ) )
	if centers.is_empty():
		setError( "'node' stream contains no MeshInstance3D with a mesh" )
		return {}
	return { "centers": centers, "sizes": sizes, "eulers": eulers }

## Draws `per_box` uniform points inside every box, from one generator seeded
## with `node_seed` (three draws per point: x, then y, then z, box after box).
## Each point takes its box's rotation, `extent` as size, full density and a
## position-derived seed.
func _scatter_in_boxes( boxes : Dictionary, per_box : int, extent : Vector3, node_seed : int ) -> LoomData.Data:
	var centers : PackedVector3Array = boxes.centers
	var sizes : PackedVector3Array = boxes.sizes
	var eulers : PackedVector3Array = boxes.eulers
	var total : int = centers.size() * per_box

	var positions := PackedVector3Array()
	positions.resize( total )
	var rotations := PackedVector3Array()
	rotations.resize( total )
	var extents := PackedVector3Array()
	extents.resize( total )
	extents.fill( extent )
	var densities := PackedFloat32Array()
	densities.resize( total )
	densities.fill( 1.0 )

	var rng := RandomNumberGenerator.new()
	rng.seed = node_seed
	var write_at : int = 0
	for box in centers.size():
		var origin : Vector3 = centers[box]
		var euler : Vector3 = eulers[box]
		var orientation : Basis = LoomData.eulerToBasis( euler )
		var reach : Vector3 = sizes[box] * 0.5
		for _n in per_box:
			var rx : float = rng.randf_range( -reach.x, reach.x )
			var ry : float = rng.randf_range( -reach.y, reach.y )
			var rz : float = rng.randf_range( -reach.z, reach.z )
			positions[write_at] = origin + orientation * Vector3( rx, ry, rz )
			rotations[write_at] = euler
			write_at += 1

	var out_data := LoomData.Data.new()
	out_data.registerStream( LoomData.AttrPosition, positions, LoomData.DataType.Vector )
	out_data.registerStream( LoomData.AttrRotation, rotations, LoomData.DataType.Vector )
	out_data.registerStream( LoomData.AttrSize, extents, LoomData.DataType.Vector )
	out_data.registerStream( LoomData.AttrDensity, densities, LoomData.DataType.Float )
	out_data.registerStream( LoomData.AttrSeed, LoomData.point_seed_stream( positions, node_seed ), LoomData.DataType.Int )
	return out_data
