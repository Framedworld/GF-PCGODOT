@tool
extends LoomNodeBase
## Draws a mesh at every input point. Points that end up with the same mesh
## (and the same render settings and parent) share one MultiMeshInstance3D, so
## thousands of points cost a handful of nodes. The mesh comes from the mesh
## entries when there are any, otherwise from a per-point attribute, the
## variant list or the single mesh of the settings.

## Seed spacing between neighbouring points when no seed stream exists.
const _INDEX_SEED_STRIDE := 19937
const _VERTEX_COLOR_ROUGHNESS := 0.3
## The mesh a new Spawn Meshes node starts with.
const _PLACEHOLDER_MESH : Mesh = preload( "res://addons/pcgodot/resources/unit_cube.tres" )

func _init():
	meta_node = {
		"title": "Spawn Meshes",
		"aliases": [ "Static Mesh Spawner" ],
		"category": "Spawner",
		"settings": LoomSpawnMeshesNodeSettings,
		"ins": [ { "label": "In" } ],
		"outs": [ { "label": "Out" } ],
		"is_final": true,
		"tooltip": "Places a mesh on every point, using the point's position, rotation and scale.\nA Resource attribute can name the mesh of each point; otherwise the mesh, the variants or the mesh entries decide.\nThe result is one MultiMeshInstance3D per distinct mesh, not one node per point.\nMesh entries (LoomMeshSpawnEntry) carry a weight, material, shadow mode, visibility range, render layers, GI mode, custom data and collision of their own.",
	}

func execute( ctx : LoomData.EvaluationContext ):
	var points : LoomData.Data = require_input( 0, ctx )
	if points == null:
		return
	if handleMissingOwner( ctx ):
		return
	if points.size() == 0:
		set_output( 0, points )
		return
	var too_many := LoomLimits.check_spawned( points.size(), "Spawn Meshes" )
	if too_many != "":
		setError( too_many )
		return

	if settings.mesh_entries.is_empty():
		_spawn_from_mesh_sources( ctx, points )
	else:
		_spawn_from_entries( ctx, points )

# --- Pieces shared by both spawn paths ---------------------------------------

## The node everything is spawned for. Without one the node cannot spawn: the
## editor preview passes its input on, anything else is an error. Returns null
## in both of those cases.
func _host_or_stop( ctx : LoomData.EvaluationContext, points : LoomData.Data ) -> Node3D:
	var host = ctx.owner
	if host:
		return host
	if Engine.is_editor_hint():
		set_output( 0, points )
	else:
		setError( "Failed to find root" )
	return null

## One parent per point read from spawn_parent_attribute: [] when the setting
## is unused, null when the attribute could not be resolved (already reported).
func _parents_from_attribute( points : LoomData.Data, host : Node3D, default_parent : Node3D ):
	if settings.spawn_parent_attribute.strip_edges() == "":
		return []
	var resolved : Dictionary = LoomSpawnUtil.resolve_attribute_parents( self, points, settings.spawn_parent_attribute, host, default_parent )
	if not resolved.ok:
		return null
	return resolved.parents

static func _is_multimesh_instance( node : Node ) -> bool:
	return node is MultiMeshInstance3D

## Deals with what this node spawned in earlier generations, under the parents
## in use now and the ones used last time. Either frees it, or, when instances
## are reused, gathers it in a pool that is returned (null otherwise).
func _retire_previous( ctx : LoomData.EvaluationContext, point_parents : Array, default_parent : Node3D ) -> LoomSpawnPool:
	var parents : Array = LoomSpawnUtil.unique_parents( point_parents + previousContentParents( ctx ), default_parent )
	if not settings.clear_previous_instances:
		return null
	if settings.reuse_instances:
		return LoomSpawnPool.collect( self, parents, ctx, _is_multimesh_instance )
	for parent in parents:
		removeOwnFlowContent( parent, ctx, _is_multimesh_instance )
	return null

## Frees the pooled instances no batch claimed.
func _release_pool( pool : LoomSpawnPool ) -> void:
	if pool != null:
		pool.release_unused()

## Checks that a colour stream can be read per point (or holds one colour for
## all). Reports the problem and returns false otherwise.
func _color_count_fits( colors, point_count : int ) -> bool:
	var color_count : int = colors.size()
	if color_count == point_count or color_count == 1:
		return true
	setError( "Color attribute '%s' must have %d values or 1 value (got %d)" % [ settings.color_attribute, point_count, color_count ] )
	return false

## A pooled instance matching `pool_key` under `parent`, or null.
func _take_pooled( pool : LoomSpawnPool, pool_key : String, parent : Node3D ) -> MultiMeshInstance3D:
	if pool == null:
		return null
	return pool.take( pool_key, parent ) as MultiMeshInstance3D

## Creates the instance node of a batch and marks it as this node's output.
func _new_instance( ctx : LoomData.EvaluationContext ) -> MultiMeshInstance3D:
	var created := MultiMeshInstance3D.new()
	tagFlowContent( created, ctx )
	return created

## The MultiMesh to fill for `instance`: its own one emptied when it comes from
## the pool, else a new one. Returned with no instances, so the format can
## still be changed.
func _empty_multimesh( instance : MultiMeshInstance3D, pooled : bool ) -> MultiMesh:
	if not pooled:
		return MultiMesh.new()
	# A pooled node draws relative to itself: undo whatever moved or hid it.
	LoomSpawnUtil.reset_reused_instance( instance )
	var kept : MultiMesh = instance.multimesh
	if kept == null:
		return MultiMesh.new()
	kept.instance_count = 0
	# The engine keeps a visible count across changes of the instance count.
	kept.visible_instance_count = -1
	return kept

## Writes the transform (and colour, and custom data) of every point of a batch
## and returns the transforms in instance order.
func _write_instances( multimesh : MultiMesh, members : PackedInt32Array, poses : LoomData.TransformsStream, colors, custom ) -> Array[Transform3D]:
	var placed : Array[Transform3D] = []
	placed.resize( members.size() )
	multimesh.instance_count = members.size()
	for slot in members.size():
		var point : int = members[slot]
		var pose : Transform3D = poses.atIndex( point )
		placed[slot] = pose
		multimesh.set_instance_transform( slot, pose )
		if colors != null:
			multimesh.set_instance_color( slot, colors[ LoomData.bcast_idx( colors.size(), point ) ] )
		if custom != null:
			multimesh.set_instance_custom_data( slot, LoomSpawnUtil.custom_data_at( custom, point ) )
	return placed

## Replaces the override material: instance colours only show through a
## material that reads vertex colour, so one is supplied when asked for. A mesh
## whose own materials already tint by vertex colour keeps them. The placeholder
## cube is the exception: its own material is a flat one for debug views, so it
## still gets the lit colour material.
func _set_color_material( instance : MultiMeshInstance3D, show_colors : bool ) -> void:
	instance.material_override = null
	if not show_colors:
		return
	var mesh : Mesh = instance.multimesh.mesh if instance.multimesh != null else null
	if mesh != _PLACEHOLDER_MESH and _mesh_reads_vertex_color( mesh ):
		return
	var tinted := StandardMaterial3D.new()
	tinted.vertex_color_use_as_albedo = true
	tinted.roughness = _VERTEX_COLOR_ROUGHNESS
	instance.material_override = tinted

## True when every surface of `mesh` has a material of its own that uses the
## vertex colour as albedo, so instance colours show without an override.
static func _mesh_reads_vertex_color( mesh : Mesh ) -> bool:
	if mesh == null or mesh.get_surface_count() == 0:
		return false
	for surface in mesh.get_surface_count():
		var material := mesh.surface_get_material( surface ) as BaseMaterial3D
		if material == null or not material.vertex_color_use_as_albedo:
			return false
	return true

## Puts a filled instance in the scene (a pooled one is already there) and
## records who owns it.
func _place_instance( instance : MultiMeshInstance3D, pooled : bool, parent : Node3D, scene_owner : Node, pool : LoomSpawnPool, pool_key : String, ctx : LoomData.EvaluationContext ) -> void:
	if pooled:
		LoomSpawnUtil.claim_spawned( self, instance, scene_owner, ctx )
		return
	LoomSpawnUtil.add_spawned_child( parent, instance )
	assignSpawnOwner( instance, scene_owner, ctx )
	if pool != null:
		LoomSpawnPool.tag( instance, pool_key )

func _finish( points : LoomData.Data ) -> void:
	if Engine.is_editor_hint():
		editor_mark_scene_unsaved()
	set_output( 0, points )

# --- Mesh, attribute and variants --------------------------------------------

func _spawn_from_mesh_sources( ctx : LoomData.EvaluationContext, points : LoomData.Data ) -> void:
	var point_count : int = points.size()

	var listed_meshes = null
	var mesh_attribute : String = settings.mesh_attribute
	if mesh_attribute:
		var listed = points.findStream( mesh_attribute )
		if listed == null:
			setError( "Input does not have attribute '%s'" % mesh_attribute )
			return
		if listed.data_type != LoomData.DataType.Resource:
			setError( "Attribute '%s' should be of type Resource" % mesh_attribute )
			return
		listed_meshes = listed.container
		if listed_meshes.size() != point_count and listed_meshes.size() != 1:
			setError( "Mesh attribute '%s' must have %d values or 1 value (got %d)" % [ mesh_attribute, point_count, listed_meshes.size() ] )
			return

	var selector = null
	var selector_name : String = settings.mesh_selector_attribute
	if selector_name.strip_edges() != "":
		selector = points.findStream( selector_name )
		if selector != null:
			if selector.data_type != LoomData.DataType.Int and selector.data_type != LoomData.DataType.Float:
				setError( "Mesh selector attribute '%s' must be Int or Float" % selector_name )
				return
			var selector_count : int = selector.container.size()
			if selector_count != point_count and selector_count != 1:
				setError( "Mesh selector attribute '%s' must have %d values or 1 value (got %d)" % [ selector_name, point_count, selector_count ] )
				return

	var choices : Array[Mesh] = []
	for variant in settings.mesh_variants:
		if variant != null:
			choices.append( variant )
	if choices.is_empty() and not settings.mesh_variants.is_empty():
		setError( "Mesh variants has only empty slots; assign a mesh to at least one or clear the list" )
		return
	var thresholds : PackedFloat64Array = _variant_thresholds()

	var poses := points.getTransformsStream()
	if poses == null:
		setError( "Missing transforms information" )
		return
	var host : Node3D = _host_or_stop( ctx, points )
	if host == null:
		return

	# Everything that can stop the node is checked before the previous output
	# is cleared, so a misconfigured run leaves the scene as it was.
	if not host.get_tree():
		setError( "Invalid current scene" )
		return

	# Without variants the single mesh of the settings (or of its port) is the
	# only choice.
	var single_mesh = getSettingValue( ctx, "mesh" )
	if single_mesh != null and choices.is_empty():
		choices.append( single_mesh )
	if choices.is_empty() and listed_meshes == null:
		setError( "No mesh source configured. Provide mesh, mesh_attribute, or mesh_variants." )
		return

	var colors = null
	var color_stream = points.findStream( settings.color_attribute )
	if settings.use_vertex_colors and color_stream != null and color_stream.data_type == LoomData.DataType.Color:
		colors = color_stream.container
		if not _color_count_fits( colors, point_count ):
			return
	var colored : bool = colors != null

	var default_parent : Node3D = LoomSpawnUtil.resolve_path_parent( self, host, settings.spawn_parent_path )
	var point_parents = _parents_from_attribute( points, host, default_parent )
	if point_parents == null:
		return
	var scene_owner : Node = LoomSpawnUtil.scene_owner_for( host )
	var pool : LoomSpawnPool = _retire_previous( ctx, point_parents, default_parent )

	# Random picks follow the points' own seeds when every point has one.
	var seeds = points.getContainerChecked( LoomData.AttrSeed, LoomData.DataType.Int )
	if seeds != null and seeds.size() != point_count:
		seeds = null

	# Batches in order of first appearance: [ mesh, parent ] -> point indices.
	var batches := {}
	for point in point_count:
		var mesh : Mesh = _mesh_for_point( point, listed_meshes, choices, thresholds, selector, seeds )
		if mesh == null:
			continue
		var batch_key : Array = [ mesh, default_parent if point_parents.is_empty() else point_parents[point] ]
		if not batches.has( batch_key ):
			batches[batch_key] = PackedInt32Array()
		batches[batch_key].append( point )

	for batch_key in batches:
		var mesh : Mesh = batch_key[0]
		var parent : Node3D = batch_key[1]
		var pool_key := ""
		if pool != null:
			pool_key = "mesh|%s|%d" % [ LoomSpawnPool.resource_key( mesh ), int( colored ) ]
		var instance : MultiMeshInstance3D = _take_pooled( pool, pool_key, parent )
		var pooled : bool = instance != null
		if not pooled:
			instance = _new_instance( ctx )

		var multimesh : MultiMesh = _empty_multimesh( instance, pooled )
		multimesh.mesh = mesh
		multimesh.transform_format = MultiMesh.TRANSFORM_3D
		multimesh.use_colors = colored
		_write_instances( multimesh, batches[batch_key], poses, colors, null )
		instance.multimesh = multimesh
		_set_color_material( instance, colored )
		_place_instance( instance, pooled, parent, scene_owner, pool, pool_key, ctx )

	_release_pool( pool )
	_finish( points )

## Running totals of the weights of the filled variant slots, in list order.
## An empty slot is dropped together with its weight, so the totals line up
## with the list of usable variants. A slot without a weight counts 1, a
## negative weight 0, and if nothing is left every slot counts 1.
func _variant_thresholds() -> PackedFloat64Array:
	var slots : Array = settings.mesh_variants
	var given : Array = settings.mesh_variant_weights
	var weights := PackedFloat64Array()
	var sum : float = 0.0
	for slot in slots.size():
		if slots[slot] == null:
			continue
		var weight : float = maxf( 0.0, float( given[slot] ) ) if slot < given.size() else 1.0
		weights.append( weight )
		sum += weight
	if sum <= 0.0:
		weights.fill( 1.0 )

	var thresholds := PackedFloat64Array()
	thresholds.resize( weights.size() )
	var running : float = 0.0
	for slot in weights.size():
		running += weights[slot]
		thresholds[slot] = running
	return thresholds

## Slot selected by `fraction` (0..1) of the total weight; the last slot when
## rounding leaves the fraction past the end, slot 0 when there are no weights.
static func _slot_at( thresholds : PackedFloat64Array, fraction : float ) -> int:
	var slot_count : int = thresholds.size()
	if slot_count == 0:
		return 0
	var total : float = thresholds[slot_count - 1]
	if total <= 0.0:
		return 0
	var mark : float = fraction * total
	for slot in slot_count:
		if mark <= thresholds[slot]:
			return slot
	return slot_count - 1

## The mesh of one point. A mesh listed for the point wins; then the variants:
## at random, by the selector attribute (an Int is the variant index, a Float a
## position along the weights), or in turn by point index.
func _mesh_for_point( point : int, listed_meshes, choices : Array[Mesh], thresholds : PackedFloat64Array, selector, seeds ) -> Mesh:
	if listed_meshes != null:
		var listed := listed_meshes[ LoomData.bcast_idx( listed_meshes.size(), point ) ] as Mesh
		if listed != null:
			return listed
	if choices.is_empty():
		return settings.mesh

	if settings.randomize_mesh_variants:
		var dice := RandomNumberGenerator.new()
		if seeds != null:
			dice.seed = int( seeds[point] ) ^ effective_seed()
		else:
			dice.seed = effective_seed() + point * _INDEX_SEED_STRIDE
		var drawn = _slot_at( thresholds, dice.randf() )
		return choices[drawn]

	if selector == null:
		return choices[ point % choices.size() ]
	var chosen = selector.container[ LoomData.bcast_idx( selector.container.size(), point ) ]
	if selector.data_type == LoomData.DataType.Int:
		return choices[ clampi( int( chosen ), 0, choices.size() - 1 ) ]
	var along = _slot_at( thresholds, clampf( float( chosen ), 0.0, 1.0 ) )
	return choices[along]

# --- Mesh entries ------------------------------------------------------------

## Every point picks one LoomMeshSpawnEntry. Entries that agree on everything
## that shapes the drawn instance (see LoomSpawnUtil.entry_group_key) are
## batched together per parent. All settings are validated before any earlier
## output is touched.
func _spawn_from_entries( ctx : LoomData.EvaluationContext, points : LoomData.Data ) -> void:
	var poses := points.getTransformsStream()
	if poses == null:
		setError( "Missing transforms information" )
		return
	var host : Node3D = _host_or_stop( ctx, points )
	if host == null:
		return
	if host.get_tree() == null:
		setError( "Invalid current scene" )
		return

	var point_count : int = points.size()
	var entries : Array = settings.mesh_entries
	var entry_of_point = LoomSpawnUtil.select_entries( self, points, entries, settings.entry_selection, settings.entry_attribute, effective_seed() )
	if entry_of_point == null:
		return

	var colors = null
	if settings.use_vertex_colors and points.container( settings.color_attribute ) != null:
		var color_stream = points.findStream( settings.color_attribute )
		if color_stream != null and color_stream.data_type == LoomData.DataType.Color:
			colors = color_stream.container
			if not _color_count_fits( colors, point_count ):
				return
	var colored : bool = colors != null

	# Usable entries only: index -> batching key, index -> custom data plan.
	var key_of_entry := {}
	var custom_of_entry := {}
	for index in entries.size():
		var candidate = entries[index]
		if candidate == null or candidate.mesh == null:
			continue
		key_of_entry[index] = LoomSpawnUtil.entry_group_key( candidate )
		var plan = LoomSpawnUtil.prepare_custom_data( self, points, candidate.custom_data_attributes )
		if plan == null:
			return
		custom_of_entry[index] = plan

	var default_parent : Node3D = LoomSpawnUtil.resolve_path_parent( self, host, settings.spawn_parent_path )
	var point_parents = _parents_from_attribute( points, host, default_parent )
	if point_parents == null:
		return
	var scene_owner : Node = LoomSpawnUtil.scene_owner_for( host )
	var pool : LoomSpawnPool = _retire_previous( ctx, point_parents, default_parent )

	# Batches in order of first appearance. The key is the entry key followed
	# by the parent; the value remembers the first entry that produced it.
	var batches := {}
	for point in point_count:
		var index : int = entry_of_point[point]
		if index < 0 or not key_of_entry.has( index ):
			continue
		var parent : Node3D = default_parent if point_parents.is_empty() else point_parents[point]
		var batch_key : Array = key_of_entry[index] + [ parent ]
		var batch = batches.get( batch_key )
		if batch == null:
			batch = { "entry": index, "parent": parent, "members": PackedInt32Array() }
			batches[batch_key] = batch
		batch.members.append( point )

	# Collision shapes are built once per mesh and mode, however many batches use them.
	var shape_cache := {}
	for batch_key in batches:
		var batch : Dictionary = batches[batch_key]
		var entry = entries[ batch.entry ]
		var parent : Node3D = batch.parent
		var plan : Array = custom_of_entry[ batch.entry ]

		var pool_key := ""
		if pool != null:
			var entry_key : Array = batch_key.slice( 0, batch_key.size() - 1 )
			pool_key = LoomSpawnUtil.group_pool_key( entry_key, "colors=%d" % int( colored ) )
		var instance : MultiMeshInstance3D = _take_pooled( pool, pool_key, parent )
		var pooled : bool = instance != null
		if not pooled:
			instance = _new_instance( ctx )

		var multimesh : MultiMesh = _empty_multimesh( instance, pooled )
		multimesh.mesh = entry.mesh
		multimesh.transform_format = MultiMesh.TRANSFORM_3D
		multimesh.use_colors = colored
		multimesh.use_custom_data = not plan.is_empty()
		var placed : Array[Transform3D] = _write_instances( multimesh, batch.members, poses, colors, null if plan.is_empty() else plan )
		instance.multimesh = multimesh

		# An entry's own material takes precedence over the colour material.
		_set_color_material( instance, colored and entry.material_override == null )
		LoomSpawnUtil.apply_render_settings( instance, entry )

		if pooled:
			LoomSpawnUtil.clear_collision( instance )
		_place_instance( instance, pooled, parent, scene_owner, pool, pool_key, ctx )

		if entry.has_collision():
			var shape_key : Array = [ entry.mesh, int( entry.collision_mode ) ]
			if not shape_cache.has( shape_key ):
				shape_cache[shape_key] = LoomSpawnUtil.build_collision_shape( entry.mesh, entry.collision_mode )
			LoomSpawnUtil.build_collision( self, instance, entry, shape_cache[shape_key], placed, scene_owner, ctx )

	_release_pool( pool )
	_finish( points )
