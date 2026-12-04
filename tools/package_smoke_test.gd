extends SceneTree

## Smoke test for the Asset Store package. The release workflow copies the
## packaged addons/pcgodot into an empty project with only this script next to
## it, imports the project, and runs:
##
##   godot --headless --path <project> --script res://package_smoke_test.gd
##
## It builds a small graph in code (Grid -> Transform Points -> Output), runs it
## through a LoomGraphNode3D as a game would, and exits with code 1 when the
## output is wrong or a node reported an error. The workflow also fails on any
## ERROR line in the log, which catches script and GDExtension load errors.
## With the environment variable PCGODOT_EXPECT_NATIVE=1 it also fails when
## the native library did not load.

func _initialize() -> void:
	var failures := PackedStringArray()

	var graph := LoomGraphResource.new()
	graph.data = {
		"type": "flow_graph_nodes",
		"version": 2,
		"min_pos": Vector2.ZERO,
		"nodes": [
			_node(&"grid", "grid", { "x": 3, "y": 1, "z": 2 }),
			_node(&"move", "transform_points", {}),
			_node(&"out", "output", { "name": "points", "data_type": LoomData.DataType.Vector }),
		],
		"links": [
			_link(&"grid", 0, &"move", 0),
			_link(&"move", 0, &"out", 0),
		],
		"frames": [],
	}

	var component := LoomGraphNode3D.new()
	component.generate_on_ready = false
	component.graph = graph
	component.seed = 1234
	root.add_child(component)

	var outputs : Dictionary = component.generate()
	var points = outputs.get("points")
	if not (points is LoomData.Data):
		failures.append("the graph produced no 'points' output (outputs: %s)" % [ outputs.keys() ])
	elif points.size() != 6:
		failures.append("expected 6 points from a 3 x 2 grid, got %d" % points.size())
	if not component.last_errors.is_empty():
		failures.append("node errors: %s" % [ component.last_errors ])

	# The same graph without a node in the scene.
	var direct : Dictionary = LoomNodeIO.evaluate(graph, {}, 1234)
	if not (direct.get("points") is LoomData.Data) or direct.points.size() != 6:
		failures.append("LoomNodeIO.evaluate did not return the 6 grid points")

	component.cleanup()
	component.queue_free()

	# The release workflow runs this next to the Linux library it just built.
	if OS.get_environment("PCGODOT_EXPECT_NATIVE") == "1" and not LoomAccel.is_native():
		failures.append("the native library did not load (PCGODOT_EXPECT_NATIVE=1)")

	if failures.is_empty():
		print("PCGODOT package smoke test PASSED (native library loaded: %s)" % LoomAccel.is_native())
		quit(0)
	else:
		for failure in failures:
			printerr("PCGODOT package smoke test: " + failure)
		quit(1)


func _node(node_name : StringName, template : String, settings : Dictionary) -> Dictionary:
	return {
		"name": node_name,
		"template": template,
		"settings": settings,
		"position": Vector2.ZERO,
		"args_port": {},
		"show_disconnected_inputs": false,
	}


func _link(from_node : StringName, from_port : int, to_node : StringName, to_port : int) -> Dictionary:
	return {
		"from_node": from_node,
		"from_port": from_port,
		"to_node": to_node,
		"to_port": to_port,
		"keep_alive": false,
	}
