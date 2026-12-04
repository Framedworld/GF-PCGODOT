@tool
extends LoomNodeBase

## Creates one node of a built-in class (or of a script) per point, placed with
## the point transform, and copies point attributes onto its properties.

const LoomSpawnNodesNodeSettings = preload("res://addons/pcgodot/nodes/spawn_nodes_settings.gd")

func _init():
	meta_node = {
		"title" : "Spawn Nodes",
		"settings" : LoomSpawnNodesNodeSettings,
		"aliases" : ["Spawn Actor (Nodes)"],
		"category" : "Spawner",
		"ins" : [{ "label" : "In" }],
		"outs" : [{ "label" : "Out" }],
		"is_final" : true,
		"tooltip" : "Dynamically instantiates a raw Godot class or custom script node on each point.\nProperties can be transferred from point attributes to node properties.\nproperty_overrides maps point attributes to (nested) property paths of the node.",
	}

func removeInstancedNodes( root : Node3D, ctx : LoomData.EvaluationContext = null ):
	removeOwnFlowContent( root, ctx )

func _resolve_spawn_parent(root : Node3D) -> Node3D:
	var path = settings.spawn_parent_path.strip_edges()
	if path == "":
		return root
	var n = root.get_node_or_null(path)
	if n is Node3D:
		return n
	setError("Spawn parent path '%s' is invalid or not a Node3D" % path)
	return root

## The class (or script path) to spawn for every point. Without variants that is
## `node_class` for all of them. With variants the pick is random (seeded per
## point), read from the selector attribute, or round-robin, in that order of
## preference.
func _classes_per_point( in_data : LoomData.Data, count : int, selector ) -> PackedStringArray:
	var picks := PackedStringArray()
	picks.resize( count )
	var variants := PackedStringArray()
	for entry in settings.node_class_variants:
		var cleaned := String( entry ).strip_edges()
		if cleaned != "":
			variants.append( cleaned )
	var choices : int = variants.size()
	if choices == 0:
		picks.fill( settings.node_class.strip_edges() )
		return picks

	if settings.randomize_node_variants:
		# A point's own seed keeps its pick stable when points are added or
		# reordered; without a usable seed stream the index stands in for it.
		var seeds = in_data.getContainerChecked( LoomData.AttrSeed, LoomData.DataType.Int )
		if seeds != null and seeds.size() != count:
			seeds = null
		var base_seed : int = effective_seed()
		var dice := RandomNumberGenerator.new()
		for i in count:
			dice.seed = ( int( seeds[i] ) ^ base_seed ) if seeds != null else ( base_seed + i * 811 )
			picks[i] = variants[dice.randi_range( 0, choices - 1 )]
	elif selector != null:
		var keys = selector.container
		var shared : bool = keys.size() == 1
		for i in count:
			var key : int = int( absf( float( keys[0 if shared else i] ) ) )
			picks[i] = variants[key % choices]
	else:
		for i in count:
			picks[i] = variants[i % choices]
	return picks

# Returns whatever the class or script instantiates (not necessarily a Node);
# the caller checks for Node3D.
func _instantiate_class_or_script(class_name_to_spawn : String) -> Object:
	if class_name_to_spawn == "":
		return null
	var is_script_path = class_name_to_spawn.begins_with("res://") and class_name_to_spawn.ends_with(".gd")
	if is_script_path:
		var script = load(class_name_to_spawn)
		if script == null:
			return null
		return script.new()
	if not ClassDB.class_exists(class_name_to_spawn):
		return null
	if not ClassDB.can_instantiate(class_name_to_spawn):
		return null
	return ClassDB.instantiate(class_name_to_spawn)

## The selector attribute's stream, null when none is configured or found, or
## false after reporting that it cannot be used.
func _selector_stream( in_data : LoomData.Data, count : int ) -> Variant:
	var attr_name : String = settings.node_selector_attribute
	if attr_name.strip_edges() == "":
		return null
	var stream = in_data.findStream( attr_name )
	if stream == null:
		return null
	if stream.data_type != LoomData.DataType.Int and stream.data_type != LoomData.DataType.Float:
		setError( "Node selector attribute '%s' must be Int or Float" % attr_name )
		return false
	var held : int = stream.container.size()
	if held != count and held != 1:
		setError( "Node selector attribute '%s' must have %d values or 1 value (got %d)" % [ attr_name, count, held ] )
		return false
	return stream

## Pairs of [property name, container] for every assign_attributes entry whose
## stream exists, or null after reporting a stream of the wrong length.
func _property_feeds( in_data : LoomData.Data, count : int ) -> Variant:
	var feeds : Array = []
	for property_name in settings.assign_attributes:
		var source_name = settings.assign_attributes[property_name]
		var stream = in_data.findStream( source_name )
		if not stream:
			continue
		var held : int = stream.container.size()
		if held != count and held != 1:
			setError( "Assign attribute '%s' must have %d values or 1 value (got %d)" % [ source_name, count, held ] )
			return null
		feeds.append( [ property_name, stream.container ] )
	return feeds

## Node that becomes `owner` of the spawned nodes, so they are saved with the
## scene: the running scene, or else the topmost owned ancestor of `anchor`.
static func _scene_owner_for( anchor : Node, tree : SceneTree ) -> Node:
	if tree.current_scene:
		return tree.current_scene
	var candidate : Node = anchor
	while candidate.get_parent() and candidate.owner:
		candidate = candidate.get_parent()
	return candidate

## Frees something that was instantiated but cannot be used as a spawned node.
static func _discard( instance : Object ) -> void:
	if instance is Node:
		instance.queue_free()
	elif not ( instance is RefCounted ):
		instance.free()

func execute( ctx : LoomData.EvaluationContext ):
	var in_data : LoomData.Data = require_input( 0, ctx )
	if in_data == null:
		return
	if handleMissingOwner( ctx ):
		return
	var count : int = in_data.size()
	if count == 0:
		set_output( 0, in_data )
		return
	var too_many := LoomLimits.check_spawned( count, "Spawn Nodes" )
	if too_many != "":
		setError( too_many )
		return
	var unsafe := LoomSpawnUtil.check_assignments( settings.assign_attributes, settings.assign_target_path )
	if unsafe != "":
		setError( unsafe )
		return
	var anchor = ctx.owner
	if not anchor:
		# An editor preview without an owner has nowhere to spawn: pass through.
		if Engine.is_editor_hint():
			set_output( 0, in_data )
		else:
			setError( "Failed to find root" )
		return
	var placements := in_data.getTransformsStream()
	if placements == null:
		setError( "Missing required transforms stream" )
		return

	var default_parent : Node3D = _resolve_spawn_parent( anchor )
	# One parent per point when a parent attribute is set (Create Target Node).
	var parent_per_point : Array = []
	if settings.spawn_parent_attribute.strip_edges() != "":
		var resolved := LoomSpawnUtil.resolve_attribute_parents( self, in_data, settings.spawn_parent_attribute, anchor, default_parent )
		if not resolved.ok:
			return
		parent_per_point = resolved.parents

	var stale_parents : Array = LoomSpawnUtil.unique_parents( parent_per_point + previousContentParents( ctx ), default_parent )
	var pool : LoomSpawnPool = null
	if settings.clear_previous_instances:
		if settings.reuse_instances:
			pool = LoomSpawnPool.collect( self, stale_parents, ctx )
		else:
			for stale_parent in stale_parents:
				removeInstancedNodes( stale_parent, ctx )

	var tree : SceneTree = anchor.get_tree()
	if not tree:
		_release_pool( pool )
		setError( "Invalid current scene" )
		return
	var scene_owner : Node = _scene_owner_for( anchor, tree )

	var selector = _selector_stream( in_data, count )
	if selector is bool:
		_release_pool( pool )
		return
	var feeds = _property_feeds( in_data, count )
	if feeds == null:
		_release_pool( pool )
		return
	var overrides : Array = []
	if not settings.property_overrides.is_empty():
		var prepared = LoomSpawnUtil.prepare_property_overrides( self, in_data, settings.property_overrides )
		if prepared == null:
			_release_pool( pool )
			return
		overrides = prepared
	var override_problems := {}

	var classes := _classes_per_point( in_data, count, selector )
	var target_path : String = settings.assign_target_path.strip_edges()
	var share_parent : bool = parent_per_point.is_empty()
	# Spawned nodes are named after their class; most points share a few classes.
	var name_stems := {}

	for i in count:
		var spawn_class : String = classes[i]
		var parent : Node3D = default_parent if share_parent else parent_per_point[i]
		var pool_key := ""
		var spawned : Node3D = null
		if pool != null:
			pool_key = "class|" + spawn_class
			spawned = pool.take( pool_key, parent ) as Node3D
		var recycled : bool = spawned != null
		if not recycled:
			var instance : Object = _instantiate_class_or_script( spawn_class )
			if not instance:
				_release_pool( pool )
				setError( "Failed to instantiate '%s'" % spawn_class )
				return
			spawned = instance as Node3D
			if not spawned:
				_discard( instance )
				_release_pool( pool )
				setError( "Instantiated node '%s' is not a Node3D subclass" % spawn_class )
				return

		spawned.transform = placements.atIndex( i )
		if not name_stems.has( spawn_class ):
			name_stems[spawn_class] = spawn_class.get_file().get_basename()
		LoomSpawnUtil.set_spawned_name( spawned, "%s_%04d" % [ name_stems[spawn_class], i ] )
		if recycled:
			LoomSpawnUtil.claim_spawned( self, spawned, scene_owner, ctx )
		else:
			LoomSpawnUtil.add_spawned_child( parent, spawned )
			assignSpawnOwner( spawned, scene_owner, ctx )
			tagFlowContent( spawned, ctx )
			if pool != null:
				LoomSpawnPool.tag( spawned, pool_key )

		if not feeds.is_empty():
			var receiver : Node = LoomSpawnUtil.inner_receiver( spawned, target_path )
			for feed in feeds:
				var values = feed[1]
				receiver.set( feed[0], values[i if values.size() > 1 else 0] )
		if not overrides.is_empty():
			LoomSpawnUtil.apply_property_overrides( spawned, overrides, i, override_problems )

	_release_pool( pool )
	LoomSpawnUtil.report_override_problems( self, override_problems )
	if Engine.is_editor_hint():
		editor_mark_scene_unsaved()
	set_output( 0, in_data )

func _release_pool( pool : LoomSpawnPool ) -> void:
	if pool != null:
		pool.release_unused()
