@tool
extends LoomNodeBase

## Scene source for splines: lists the Path3D nodes of the owner's scene that
## have a curve, as a node stream with the matching Curve3D resources beside it.

const _WANTED_CLASS := "Path3D"

func _init():
	meta_node = {
		"title" : "Scan Splines",
		"settings" : LoomScanSplinesNodeSettings,
		"aliases" : ["Get Spline Data"],
		"category" : "Input",
		"scans_scene" : true,
		"ins" : [],
		"outs" : [{ "label" : "Out", "data_type" : LoomData.DataType.NodePath }],
		"tooltip" : "Finds the Path3D nodes of the scene. The output has a 'node' stream and a 'curve' stream holding each node's Curve3D resource.\nA group name and/or a metadata key whose value must be true narrow the search. Turn 'recursive' off to look only at the direct children of the scene root.",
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

## The Path3D nodes that pass the metadata test, in scan order.
func _matching_paths( ctx : LoomData.EvaluationContext ) -> Array[ Node3D ]:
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
	var paths = filterOutGeneratedNodes( _matching_paths( ctx ) )
	# A curve is edited in place, so its identity alone is not enough: the point
	# count and the baked length change with almost every edit of its shape.
	var curve_state := []
	for path in paths:
		var shape : Curve3D = path.curve
		if shape == null:
			curve_state.append( 0 )
			continue
		curve_state.append( shape.get_instance_id() )
		curve_state.append( shape.get_point_count() )
		curve_state.append( shape.get_baked_length() )
	return hashSceneNodesForFingerprint( ctx, paths, curve_state )

func execute( ctx : LoomData.EvaluationContext ):
	# Without an owner the error is reported, and the two empty streams are still
	# emitted so that downstream nodes see the usual schema.
	reportMissingOwner( ctx )
	var with_curve : Array[ Node3D ] = []
	var curves := []
	# Samplers read path.curve without checking, so a Path3D that has none is
	# left out of both streams.
	for path in _matching_paths( ctx ):
		if path.curve == null:
			continue
		with_curve.append( path )
		curves.append( path.curve )
	var result := LoomData.Data.new()
	result.registerStream( "node", with_curve, LoomData.DataType.NodePath )
	result.registerStream( "curve", curves, LoomData.DataType.Resource )
	set_output( 0, result )
