@tool
extends LoomNodeBase

## Scene source for meshes: lists the MeshInstance3D nodes of the owner's scene
## that carry a mesh, as a node stream with the matching mesh resources beside it.

const _WANTED_CLASS := "MeshInstance3D"

func _init():
	meta_node = {
		"title" : "Scan Meshes",
		"settings" : LoomScanMeshesNodeSettings,
		"aliases" : ["Get Landscape Data", "Get Primitive Data"],
		"category" : "Input",
		"scans_scene" : true,
		"ins" : [],
		"outs" : [{ "label" : "Out", "data_type" : LoomData.DataType.NodeMesh }],
		"tooltip" : "Finds the MeshInstance3D nodes of the scene. The output has a 'node' stream and a 'mesh' stream holding each node's Mesh resource.\nA group name and/or a metadata key whose value must be true narrow the search. Turn 'recursive' off to look only at the direct children of the scene root.",
	}

## Every node below `top`, parents before their children, siblings in tree order.
static func _subtree_in_tree_order( top : Node ) -> Array[Node]:
	var found : Array[Node] = []
	var pending : Array[Node] = top.get_children()
	pending.reverse()
	while not pending.is_empty():
		var current : Node = pending.pop_back()
		found.append( current )
		var below := current.get_children()
		below.reverse()
		pending.append_array( below )
	return found

## Nodes the settings let the scan look at, before any per-node test.
func _scan_candidates( ctx : LoomData.EvaluationContext ) -> Array[Node]:
	var group = getSettingValue( ctx, "group_name" )
	var deep : bool = getSettingValue( ctx, "recursive", true )
	if group:
		# Groups are a scene tree service: an owner outside the tree has none.
		if not ctx.owner.is_inside_tree():
			return []
		return ctx.owner.get_tree().get_nodes_in_group( group )
	var top = getSceneRootNode3d( ctx.owner )
	return _subtree_in_tree_order( top ) if deep else top.get_children()

## The MeshInstance3D nodes that pass the metadata test, in scan order.
func _matching_instances( ctx : LoomData.EvaluationContext ) -> Array[ Node3D ]:
	var accepted : Array[ Node3D ] = []
	if ctx.owner == null:
		return accepted
	var candidates := _scan_candidates( ctx )
	var flag_key : StringName = settings.required_meta_bool
	if settings.trace:
		print( "all_nodes", candidates )
	for candidate in candidates:
		var spatial := candidate as Node3D
		if spatial == null:
			continue
		if not spatial.is_class( _WANTED_CLASS ):
			if settings.trace:
				print( "%s.%s discarted by class_name %s" % [ spatial.name, spatial.get_class(), _WANTED_CLASS ] )
			continue
		if flag_key != &"":
			if not spatial.has_meta( flag_key ) or not bool( spatial.get_meta( flag_key ) ):
				continue
		accepted.append( spatial )
	return accepted

func computeSceneFingerprint( ctx : LoomData.EvaluationContext ) -> Variant:
	var instances = filterOutGeneratedNodes( _matching_instances( ctx ) )
	# Swapping the mesh resource of an instance must dirty the node too.
	var mesh_ids := []
	for instance in instances:
		mesh_ids.append( instance.mesh.get_instance_id() if instance.mesh else 0 )
	return hashSceneNodesForFingerprint( ctx, instances, mesh_ids )

func execute( ctx : LoomData.EvaluationContext ):
	# Without an owner the error is reported, and the two empty streams are still
	# emitted so that downstream nodes see the usual schema.
	reportMissingOwner( ctx )
	var with_mesh : Array[ Node3D ] = []
	var meshes := []
	# An instance without a mesh would put a null in the resource stream; leaving
	# it out of both streams keeps them the same length.
	for instance in _matching_instances( ctx ):
		if instance.mesh == null:
			continue
		with_mesh.append( instance )
		meshes.append( instance.mesh )
	var result := LoomData.Data.new()
	result.registerStream( "node", with_mesh, LoomData.DataType.NodeMesh )
	result.registerStream( "mesh", meshes, LoomData.DataType.Resource )
	set_output( 0, result )
