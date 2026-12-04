@tool
extends LoomNodeBase

# UE PCG parity: Get Landscape Data / Get Surface Data. Outputs surface spatial
# data (Data.shape, zero points): LoomMeshSurface from MeshInstance3D nodes,
# LoomHeightfieldSurface from HeightMapShape3D collision shapes or from a
# heightmap image, or (source = Terrain, WP6) whatever a LoomTerrainAdapter
# reads: Terrain3D and HTerrain plugin nodes (duck typed, auto-detected by their
# methods), a HeightMapShape3D or a terrain mesh, with paint-layer weights. Feed it to Surface Sampler, To Point, Projection (Surface
# mode) or the spatial set operations.

const GetSurfaceDataSettings = preload("res://addons/pcgodot/nodes/get_surface_data_settings.gd")

func _init():
	meta_node = {
		"title" : "Get Surface Data",
		"settings" : GetSurfaceDataSettings,
		"aliases" : ["Get Landscape Data", "Get Surface Data", "Landscape Data", "Get Heightmap Data"],
		"category" : "Input",
		"scans_scene" : true,
		"ins" : [],
		"outs" : [{ "label" : "Out", "data_type" : LoomData.DataType.NodeMesh }],	# pin colour of the legacy mesh stream
		"tooltip" : "Surface data from MeshInstance3D nodes, HeightMapShape3D collision shapes, a heightmap image,\nor a terrain (Terrain3D / HTerrain auto-detected, or terrain_node_path) with its paint layers.\nNothing is sampled here: feed it to Surface Sampler, To Point, Projection or Difference/Intersection.",
	}

func _accept( n : Node ) -> bool:
	if settings.include_meshes and n is MeshInstance3D and n.mesh != null:
		return true
	if settings.include_heightmap_shapes and n is CollisionShape3D and n.shape is HeightMapShape3D and not n.disabled:
		return true
	return false

func _sources( ctx : LoomData.EvaluationContext ) -> Array:
	var owner_node = ctx.owner if ctx != null else null
	return LoomSpatialSources.collect( owner_node, str( getSettingValue( ctx, "group_name", "" ) ), bool( getSettingValue( ctx, "recursive", true ) ), settings.required_meta_bool, _accept )

func computeSceneFingerprint( ctx : LoomData.EvaluationContext ) -> Variant:
	if settings.source == GetSurfaceDataSettings.eSource.HeightmapImage:
		return SCENE_INDEPENDENT
	if ctx == null or ctx.owner == null:
		return null
	if settings.source == GetSurfaceDataSettings.eSource.Terrain:
		var found := _detect_terrain( ctx )
		if found.adapter == null:
			return hash( [ "no terrain", found.error ] )
		var n : Node = found.node
		var items : Array = [ String( n.get_path() ) if n.is_inside_tree() else String( n.name ), found.adapter.fingerprint() ]
		if n is Node3D:
			items.append( LoomSpatialSources.world_transform( n ) )
		items.append( LoomSpatialSources.fingerprint( ctx.owner, [ n ] ) )
		return items.hash()
	return LoomSpatialSources.fingerprint( ctx.owner, _sources( ctx ) )

## Options handed to the terrain adapters.
func _adapter_options( ctx : LoomData.EvaluationContext ) -> Dictionary:
	return {
		"vertical_tolerance": float( getSettingValue( ctx, "vertical_tolerance", -1.0 ) ),
		"max_resolution": int( getSettingValue( ctx, "terrain_max_resolution", 1024 ) ),
		"layer_names": settings.terrain_layer_names,
		"splat_layers": settings.terrain_splat_layers,
		"bounds": settings.terrain_bounds,
	}

func _detect_terrain( ctx : LoomData.EvaluationContext ) -> Dictionary:
	return LoomTerrainAdapter.detect( ctx.owner, settings.terrain_node_path, str( getSettingValue( ctx, "group_name", "" ) ), _adapter_options( ctx ) )

func _execute_terrain( ctx : LoomData.EvaluationContext ) -> void:
	if reportMissingOwner( ctx ) or ctx == null or ctx.owner == null:
		_emit_empty()
		return
	var found := _detect_terrain( ctx )
	if found.adapter == null:
		setError( "Get Surface Data: %s" % found.error )
		_emit_empty()
		return
	var adapter : LoomTerrainAdapter = found.adapter
	var shape := adapter.to_surface()
	if shape == null:
		setError( "Get Surface Data: terrain '%s' produced no surface" % adapter.source_name )
		_emit_empty()
		return
	var d := LoomData.Data.from_shape( shape )
	d.set_data_attr( "source", adapter.source_name, LoomData.DataType.String )
	d.set_data_attr( "terrain_type", adapter.get_type_name(), LoomData.DataType.String )
	var layers := shape.get_layers()
	d.set_data_attr( "terrain_layers", ",".join( layers.names if layers != null else PackedStringArray() ), LoomData.DataType.String )
	set_output( 0, d )

func _image() -> Image:
	if settings.heightmap_image != null and not settings.heightmap_image.is_empty():
		return settings.heightmap_image
	if settings.heightmap_texture != null:
		# Also reads a NoiseTexture2D whose image is still being generated.
		return LoomTextureImage.image_of( settings.heightmap_texture )
	return null

func _emit_empty() -> void:
	var empty := LoomData.Data.new()
	empty.kind = LoomData.Kind.Surface
	set_output( 0, empty )

func execute( ctx : LoomData.EvaluationContext ):
	var tolerance : float = getSettingValue( ctx, "vertical_tolerance", -1.0 )
	if settings.source == GetSurfaceDataSettings.eSource.Terrain:
		_execute_terrain( ctx )
		return
	if settings.source == GetSurfaceDataSettings.eSource.HeightmapImage:
		var img := _image()
		if img == null:
			if settings.heightmap_texture != null:
				setError( "Get Surface Data: heightmap_texture: %s" % LoomTextureImage.missing_reason( settings.heightmap_texture ) )
			else:
				setError( "Get Surface Data: no heightmap image (set heightmap_image, or a heightmap_texture with a readable image)" )
			_emit_empty()
			return
		var image_cell := float( getSettingValue( ctx, "image_cell_size", 1.0 ) )
		if not ( image_cell > 0.0 ) or not is_finite( image_cell ):
			# The grid clamps its cell to 1e-6 while the centred origin used the raw
			# value: a zero or negative cell gave a microscopic, displaced grid.
			setError( "Get Surface Data: image_cell_size must be greater than zero (got %s)" % image_cell )
			_emit_empty()
			return
		if not settings.terrain_splat_layers.is_empty():
			# Splat layers: through the image terrain adapter (same grid, layers attached).
			var adapter := LoomImageTerrainAdapter.new( img, getSettingValue( ctx, "image_cell_size", 1.0 ), getSettingValue( ctx, "image_height_scale", 1.0 ), settings.image_transform, settings.image_centered, { "vertical_tolerance": tolerance, "splat_layers": settings.terrain_splat_layers } )
			set_output( 0, LoomData.Data.from_shape( adapter.to_surface() ) )
			return
		var hf := LoomHeightfieldSurface.from_image( img, getSettingValue( ctx, "image_cell_size", 1.0 ), getSettingValue( ctx, "image_height_scale", 1.0 ), settings.image_transform, settings.image_centered )
		if tolerance > 0.0:
			hf = LoomHeightfieldSurface.new( hf.heights, hf.width, hf.depth, hf.cell_size, hf.origin, hf.transform, tolerance )
		set_output( 0, LoomData.Data.from_shape( hf ) )
		return

	if reportMissingOwner( ctx ) or ctx == null or ctx.owner == null:
		_emit_empty()
		return
	var meshes : Array = []
	var mesh_xforms : Array = []
	var mesh_names : Array = []
	var heightfields : Array = []
	var hf_names : Array = []
	for n in _sources( ctx ):
		if n is MeshInstance3D:
			meshes.append( n.mesh )
			mesh_xforms.append( LoomSpatialSources.world_transform( n ) )
			mesh_names.append( String( n.name ) )
		elif n is CollisionShape3D:
			var hf := LoomHeightfieldSurface.from_heightmap_shape( n.shape, LoomSpatialSources.world_transform( n ) )
			if tolerance > 0.0:
				hf = LoomHeightfieldSurface.new( hf.heights, hf.width, hf.depth, hf.cell_size, hf.origin, hf.transform, tolerance )
			heightfields.append( hf )
			hf_names.append( String( n.name ) )
	if meshes.is_empty() and heightfields.is_empty():
		_emit_empty()
		return

	if settings.output_mode == GetSurfaceDataSettings.eOutputMode.Merged:
		var parts : Array = []
		if not meshes.is_empty():
			parts.append( LoomMeshSurface.from_meshes( meshes, mesh_xforms, tolerance ) )
		parts.append_array( heightfields )
		var merged := LoomData.Data.from_shape( LoomCompositeShape.union_of( parts ) )
		merged.set_data_attr( "source_count", meshes.size() + heightfields.size(), LoomData.DataType.Int )
		set_output( 0, merged )
		return
	for i in range( meshes.size() ):
		var d := LoomData.Data.from_shape( LoomMeshSurface.from_meshes( [ meshes[i] ], [ mesh_xforms[i] ], tolerance ) )
		d.set_data_attr( "source", mesh_names[i], LoomData.DataType.String )
		set_output( 0, d )
	for i in range( heightfields.size() ):
		var d := LoomData.Data.from_shape( heightfields[i] )
		d.set_data_attr( "source", hf_names[i], LoomData.DataType.String )
		set_output( 0, d )
