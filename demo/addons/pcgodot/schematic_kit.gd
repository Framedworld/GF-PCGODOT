## Schematic kit for PCGODOT.
##
## Schematic (visual scripting for Godot) loads this file when both addons are
## installed and adds the nodes below to its action menu, so a Schematic can
## drive a generator (a LoomGraphNode3D) without hand-written code. Each
## node compiles to the plain GDScript in its `lines` / `exprs`. PCGODOT itself
## never loads this file and does not depend on Schematic.
##
## These nodes control the component: generate, regenerate, clean up, seed,
## overrides, waiting for a generation. Schematic's built-in graph and data nodes cover
## the data side (running a graph resource, reading and writing point data).
##
## Node ids are saved in users' graphs: do not rename them.

const KIT_API := 1
const KIT_NAME := "PCGODOT"
const KIT_VERSION := "2.0.0"

const _CAT := "PCGODOT"
const _TARGET := ["target", "Generator", "LoomGraphNode3D", ""]


static func register(kit) -> void:
	# --- running a generation ---------------------------------------------------
	kit.template("generate", {
		"title": "Run Generation",
		"cat": _CAT,
		"tip": "Runs the node's graph now and returns its outputs by name. Content from an earlier run stays; use Regenerate to replace it.",
		"search": "pcg procedural generate run evaluate execute graph spawn",
		"ins": [_TARGET, ["params", "Runtime Params", "Dictionary", "{}"]],
		"outs": [["outputs", "Outputs", "Dictionary"]],
		"lines": ["var __gen_outputs_{id}: Dictionary = {target}.generate({}, {params})"],
		"exprs": {"outputs": "__gen_outputs_{id}"},
	})
	kit.template("regenerate", {
		"title": "Regenerate",
		"cat": _CAT,
		"tip": "Removes what the node generated before, then runs its graph again and returns the outputs by name.",
		"search": "pcg procedural regenerate rebuild refresh reroll run graph",
		"ins": [_TARGET, ["params", "Runtime Params", "Dictionary", "{}"]],
		"outs": [["outputs", "Outputs", "Dictionary"]],
		"lines": ["var __gen_outputs_{id}: Dictionary = {target}.regenerate({}, {params})"],
		"exprs": {"outputs": "__gen_outputs_{id}"},
	})
	kit.template("regenerate_with_seed", {
		"title": "Regenerate With Seed",
		"cat": _CAT,
		"tip": "Sets the node's seed, then regenerates. The same seed always gives the same result; 0 keeps each graph node's own seed.",
		"search": "pcg procedural seed random reroll regenerate variation",
		"ins": [_TARGET, ["seed", "Seed", "int", "1"], ["params", "Runtime Params", "Dictionary", "{}"]],
		"outs": [["outputs", "Outputs", "Dictionary"]],
		"lines": ["{target}.seed = {seed}", "var __gen_outputs_{id}: Dictionary = {target}.regenerate({}, {params})"],
		"exprs": {"outputs": "__gen_outputs_{id}"},
	})
	kit.template("generate_async", {
		"title": "Generate Over Frames",
		"cat": _CAT,
		"latent": true,
		"for": ["Node"],
		"tip": "Spreads the generation over several frames (the node's frame budget) and continues when it has finished.",
		"search": "pcg procedural async background frames time sliced wait generate",
		"ins": [_TARGET, ["params", "Runtime Params", "Dictionary", "{}"]],
		"outs": [["outputs", "Outputs", "Dictionary"]],
		"lines": ["{target}.generate_async({}, {params})", "if {target}.is_generating():", "\tawait {target}.generated"],
		"exprs": {"outputs": "{target}.last_outputs"},
	})
	kit.template("wait_until_generated", {
		"title": "Wait Until Generated",
		"cat": _CAT,
		"latent": true,
		"for": ["Node"],
		"tip": "Continues at once when the node is idle; otherwise waits for the generation in progress to finish.",
		"search": "pcg procedural wait await finished done generated signal",
		"ins": [_TARGET],
		"lines": ["if {target}.is_generating():", "\tawait {target}.generated"],
	})
	kit.template("cleanup", {
		"title": "Clear Generated Content",
		"cat": _CAT,
		"tip": "Removes everything this node generated. Content of other generators is left alone.",
		"search": "pcg procedural clear remove delete cleanup reset spawned",
		"ins": [_TARGET],
		"lines": ["{target}.cleanup()"],
	})

	# --- settings ---------------------------------------------------------------
	kit.template("set_seed", {
		"title": "Set Generation Seed",
		"cat": _CAT + "|Settings",
		"tip": "Sets the node's seed for its next generation. 0 keeps each graph node's own seed.",
		"search": "pcg procedural seed random",
		"ins": [_TARGET, ["seed", "Seed", "int", "1"]],
		"lines": ["{target}.seed = {seed}"],
	})
	kit.template("get_seed", {
		"title": "Get Generation Seed",
		"cat": _CAT + "|Settings",
		"pure": true,
		"search": "pcg procedural seed random",
		"ins": [_TARGET],
		"outs": [["seed", "Seed", "int"]],
		"exprs": {"seed": "{target}.seed"},
	})
	kit.template("set_override", {
		"title": "Set Graph Override",
		"cat": _CAT + "|Settings",
		"tip": "Overrides one setting of one graph node for this generator only, from its next generation on. Graph Node is the node's name in the graph, Setting the property name.",
		"search": "pcg procedural override setting property parameter node",
		"ins": [_TARGET, ["node", "Graph Node", "String", "\"\""], ["setting", "Setting", "String", "\"\""], ["value", "Value", "any", ""]],
		"lines": ["{target}.overrides[{node} + \"/\" + {setting}] = {value}"],
	})
	kit.template("clear_overrides", {
		"title": "Clear Graph Overrides",
		"cat": _CAT + "|Settings",
		"search": "pcg procedural override reset clear",
		"ins": [_TARGET],
		"lines": ["{target}.overrides.clear()"],
	})
	kit.template("set_graph", {
		"title": "Set Generation Graph",
		"cat": _CAT + "|Settings",
		"tip": "Gives the node another graph to run. It does not generate by itself.",
		"search": "pcg procedural graph resource assign swap",
		"ins": [_TARGET, ["graph", "Graph", "LoomGraphResource", ""]],
		"lines": ["{target}.graph = {graph}"],
	})

	# --- state and results --------------------------------------------------------
	kit.template("is_generating", {
		"title": "Is Generating",
		"cat": _CAT + "|State",
		"pure": true,
		"search": "pcg procedural busy running generating",
		"ins": [_TARGET],
		"outs": [["busy", "Generating", "bool"]],
		"exprs": {"busy": "{target}.is_generating()"},
	})
	kit.template("last_outputs", {
		"title": "Last Generation Outputs",
		"cat": _CAT + "|State",
		"pure": true,
		"tip": "The outputs of the node's most recent generation, by name.",
		"search": "pcg procedural outputs result last",
		"ins": [_TARGET],
		"outs": [["outputs", "Outputs", "Dictionary"]],
		"exprs": {"outputs": "{target}.last_outputs"},
	})
	kit.template("has_errors", {
		"title": "Generation Has Errors",
		"cat": _CAT + "|State",
		"pure": true,
		"tip": "Whether any graph node reported an error during the most recent generation.",
		"search": "pcg procedural error failed problem",
		"ins": [_TARGET],
		"outs": [["failed", "Has Errors", "bool"]],
		"exprs": {"failed": "(not {target}.last_errors.is_empty())"},
	})
	kit.template("last_errors", {
		"title": "Last Generation Errors",
		"cat": _CAT + "|State",
		"pure": true,
		"tip": "The errors of the most recent generation: one dictionary per error, with the keys node, template and message.",
		"search": "pcg procedural error message failed problem",
		"ins": [_TARGET],
		"outs": [["errors", "Errors", "Array"]],
		"exprs": {"errors": "{target}.last_errors"},
	})
	kit.template("output_data", {
		"title": "Generation Output",
		"cat": _CAT + "|State",
		"pure": true,
		"tip": "One named output from an outputs dictionary (null when there is none of that name). Wire it into the Flow Data nodes to read its points.",
		"search": "pcg procedural output data points named result",
		"ins": [["outputs", "Outputs", "Dictionary", "{}"], ["name", "Name", "String", "\"points\""]],
		"outs": [["data", "Flow Data", "any"]],
		"exprs": {"data": "{outputs}.get({name})"},
	})
	kit.template("output_point_count", {
		"title": "Generation Output Point Count",
		"cat": _CAT + "|State",
		"pure": true,
		"tip": "How many points a named output holds (0 when there is no output of that name).",
		"search": "pcg procedural output count size number points",
		"ins": [["outputs", "Outputs", "Dictionary", "{}"], ["name", "Name", "String", "\"points\""]],
		"outs": [["count", "Count", "int"]],
		"exprs": {"count": "pcgodot_output_count({outputs}, {name})"},
		"helper": ["pcgodot_output_count", "func pcgodot_output_count(outputs: Dictionary, output_name: String) -> int:", [
			[1, "var data: Variant = outputs.get(output_name)"],
			[1, "return int(data.size()) if data != null else 0"]]],
	})
