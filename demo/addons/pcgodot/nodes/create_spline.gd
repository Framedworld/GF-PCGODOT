@tool
extends LoomNodeBase

## Builds one Path3D under the owner whose curve passes through every input
## point in order, and outputs that node. Interior points get symmetric handles
## that follow the direction between their two neighbours.

## Length of each bezier handle of an interior point.
const _HANDLE_LENGTH := 0.5

func _init():
	meta_node = {
		"title" : "Create Spline",
		"settings" : LoomCreateSplineNodeSettings,
		"ins" : [{ "label": "In" }],
		"outs" : [{ "label" : "Splines", "data_type": LoomData.DataType.NodePath }],
		"tooltip" : "Creates a single spline (Path3D) that runs through the input points in their order.",
		"aliases" : ["Create Spline"],
		"category" : "Spatial",
	}

## A curve through `anchors`. The two end points keep zero handles, so the
## curve starts and ends without overshoot.
static func _curve_through( anchors : PackedVector3Array ) -> Curve3D:
	var curve := Curve3D.new()
	var last := anchors.size() - 1
	for at in anchors.size():
		if at == 0 or at == last:
			curve.add_point( anchors[at] )
			continue
		var handle := ( anchors[at + 1] - anchors[at - 1] ).normalized() * _HANDLE_LENGTH
		curve.add_point( anchors[at], -handle, handle )
	return curve

func execute( ctx : LoomData.EvaluationContext ):
	var source : LoomData.Data = require_input( 0, ctx )
	if source == null:
		return
	if handleMissingOwner( ctx ):
		return
	var transforms := source.getTransformsStream()
	if transforms == null:
		setError( "Invalid input. Missing required attributes %s/%s/%s" % [ LoomData.AttrPosition, LoomData.AttrRotation, LoomData.AttrSize ] )
		return

	var parent = ctx.owner
	if parent == null or parent.get_tree() == null:
		# An editor preview without a scene has nowhere to put the node; that
		# is not worth an error while a graph is being edited.
		if Engine.is_editor_hint():
			set_output( 0, LoomData.Data.new() )
		else:
			setError( "Create Spline needs a scene owner to spawn the Path3D under" )
		return

	# The spline of the previous evaluation of this node is replaced, not kept.
	removeOwnFlowContent( parent, ctx )

	var edited_scene = parent.get_tree().current_scene
	var spline := Path3D.new()
	spline.name = "Spline"
	# Asking for a readable name makes a second spline "Spline2" straight away,
	# instead of an "@Path3D@N" name that would have to be fixed afterwards.
	parent.add_child( spline, true )
	# Ownership only sticks once the node is inside the tree.
	assignSpawnOwner( spline, edited_scene if edited_scene else parent, ctx )
	tagFlowContent( spline, ctx )
	spline.curve = _curve_through( transforms.positions )

	var result := LoomData.Data.new()
	result.registerStream( "node", [ spline ], LoomData.DataType.NodePath )
	set_output( 0, result )
