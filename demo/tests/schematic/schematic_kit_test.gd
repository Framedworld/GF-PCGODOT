# schematic_kit_test.gd
# The Schematic kit (addons/pcgodot/schematic_kit.gd). Schematic is not part of
# this project, so the kit is loaded with a stand-in for the `kit` object, its
# templates are checked against the rules in Schematic's docs/KITS.md, and the
# GDScript the nodes compile to is run against a real LoomGraphNode3D.
class_name SchematicKitTest extends GdUnitTestSuite

const Kit := preload("res://addons/pcgodot/schematic_kit.gd")
const TestGraph := preload("res://tests/evaluator/support/test_graph.gd")

## Ids are stored in users' graphs. Adding one is fine; renaming or removing one
## breaks those graphs, and must fail here.
const PUBLISHED_IDS := [
	"generate", "regenerate", "regenerate_with_seed", "generate_async", "wait_until_generated", "cleanup",
	"set_seed", "get_seed", "set_override", "clear_overrides", "set_graph",
	"is_generating", "last_outputs", "has_errors", "last_errors", "output_data", "output_point_count",
]

const TEMPLATE_KEYS := ["title", "cat", "tip", "search", "ins", "outs", "lines", "exprs", "helper", "pure", "latent", "node", "always", "for"]

class Recorder:
	var addon := "pcgodot"
	var kit_name := "PCGODOT"
	var templates := {}
	func template(id: String, t: Dictionary) -> void:
		templates[id] = t
	func full_id(id: String) -> String:
		return addon + ":" + id

func _templates() -> Dictionary:
	var recorder := Recorder.new()
	Kit.register(recorder)
	return recorder.templates

func test_kit_declares_its_api() -> void:
	assert_int(Kit.KIT_API).is_equal(1)
	assert_str(Kit.KIT_NAME).is_equal("PCGODOT")

func test_published_ids_are_still_there() -> void:
	var templates := _templates()
	for id in PUBLISHED_IDS:
		assert_bool(templates.has(id)).override_failure_message("node id '%s' is missing" % id).is_true()

func test_templates_follow_the_kit_contract() -> void:
	var placeholder := RegEx.create_from_string("\\{([A-Za-z_][A-Za-z0-9_]*)\\}")
	var templates := _templates()
	for id in templates:
		var t : Dictionary = templates[id]
		assert_bool(t.has("title")).override_failure_message("%s: no title" % id).is_true()
		for key in t:
			assert_bool(TEMPLATE_KEYS.has(key)).override_failure_message("%s: unknown key %s" % [id, key]).is_true()
		var in_ids := []
		for pin in t.get("ins", []):
			assert_int(pin.size()).override_failure_message("%s: input pin needs 4 parts" % id).is_equal(4)
			in_ids.append(pin[0])
		var texts : Array = t.get("lines", []).duplicate()
		for pin in t.get("outs", []):
			assert_int(pin.size()).override_failure_message("%s: output pin needs 3 parts" % id).is_equal(3)
			assert_bool(t.get("exprs", {}).has(pin[0])).override_failure_message("%s: output %s has no expression" % [id, pin[0]]).is_true()
		texts.append_array(t.get("exprs", {}).values())
		for text in texts:
			for found in placeholder.search_all(text):
				var name := found.get_string(1)
				assert_bool(name == "id" or in_ids.has(name)).override_failure_message("%s: placeholder {%s} names no input" % [id, name]).is_true()
		if t.get("pure", false):
			assert_bool(t.has("lines")).override_failure_message("%s: a pure node cannot have lines" % id).is_false()
		if t.get("latent", false):
			assert_bool("\n".join(t.lines).contains("await")).override_failure_message("%s: a latent node needs an await" % id).is_true()

func test_every_target_member_exists_on_the_component() -> void:
	# Each `{target}.<member>` the kit writes must be a real member of LoomGraphNode3D.
	var member := RegEx.create_from_string("\\{target\\}\\.([A-Za-z_][A-Za-z0-9_]*)")
	var host := LoomGraphNode3D.new()
	var templates := _templates()
	for id in templates:
		var t : Dictionary = templates[id]
		var texts : Array = t.get("lines", []).duplicate()
		texts.append_array(t.get("exprs", {}).values())
		for text in texts:
			for found in member.search_all(text):
				var name := found.get_string(1)
				assert_bool(host.has_method(name) or name in host or host.has_signal(name)) \
					.override_failure_message("%s: LoomGraphNode3D has no member '%s'" % [id, name]).is_true()
	host.free()

## What Schematic generates for: Set Graph Override, Regenerate With Seed,
## Generate Over Frames, Wait Until Generated, then Generation Output Point Count (compiled with Schematic
## 0.5.0 and pasted here).
const GENERATED := """extends Node
func reroll(pcg: Node, new_seed: int) -> int:
	pcg.overrides["scatter" + "/" + "x"] = 5
	pcg.seed = new_seed
	var __gen_outputs_4: Dictionary = pcg.regenerate({}, {})
	var outputs_4: Dictionary = __gen_outputs_4
	pcg.generate_async({}, {})
	if pcg.is_generating():
		await pcg.generated
	if pcg.is_generating():
		await pcg.generated
	return pcgodot_output_count(outputs_4, "points")
func pcgodot_output_count(outputs: Dictionary, output_name: String) -> int:
	var data: Variant = outputs.get(output_name)
	return int(data.size()) if data != null else 0
"""

func test_generated_code_drives_a_component() -> void:
	var graph : LoomGraphResource = TestGraph.new() \
		.node("scatter", "grid", {"x": 2, "y": 1, "z": 3}) \
		.node("out", "output", {"name": "points"}) \
		.link("scatter", 0, "out", 0) \
		.build()
	var pcg : LoomGraphNode3D = auto_free(LoomGraphNode3D.new())
	pcg.generate_on_ready = false
	pcg.graph = graph
	add_child(pcg)

	var script := GDScript.new()
	script.source_code = GENERATED
	assert_int(script.reload()).is_equal(OK)
	var runner : Node = auto_free(Node.new())
	runner.set_script(script)
	add_child(runner)

	var count : int = await runner.reroll(pcg, 7)
	assert_int(count).is_equal(15)	# x overridden to 5, z = 3
	assert_int(pcg.seed).is_equal(7)
	assert_bool(pcg.is_generating()).is_false()
	assert_array(pcg.last_errors).is_empty()
	assert_int(pcg.last_outputs["points"].size()).is_equal(15)
