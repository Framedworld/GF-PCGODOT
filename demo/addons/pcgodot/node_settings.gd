@tool
class_name LoomNodeSettings
extends Resource

## Settings of one graph node, saved with the graph. Every node script declares
## a subclass with its own exported properties; the ones below are shared by all
## nodes and shown under "Common Settings".

enum eDebugMode {
	## Sized according to the point's local scale.
	EXTENDS,
	## Sized using a fixed absolute scale defined by debug_scale.
	ABSOLUTE,
}

@export_group("Common Settings")
## The random seed used to ensure deterministic behavior for nodes that generate random or pseudo-random data.
@export var random_seed: int = 12345

## If enabled, allows inspection of this node's output data within the editor.
@export var inspect_enabled: bool = false

## If enabled, debug visualizer instances (e.g. 3D boxes) are drawn in the editor viewport for this node.
@export var debug_enabled: bool = false
## The method used to determine the scale of debug visualizer instances.
@export var debug_mode : eDebugMode = eDebugMode.EXTENDS
## The absolute scale factor applied to debug visualizer instances when debug_mode is set to ABSOLUTE.
@export var debug_scale : float = 1.0
## The index of the execution bulk (or execution pass) to display debug visuals for.
@export var debug_bulk: int = 0
## The index of the output port/stream array within the selected debug_bulk to display debug visuals for.
@export var debug_output: int = 0

## The base color used to render debug visualizer instances. If an attribute modulation stream is active,
## its alpha channel is used to modulate the resulting grayscale color opacity.
@export var debug_color : Color = Color.WHITE
## The name of a specific attribute stream (e.g., "density", "weight", "noise") used to modulate the debug color.
## If left blank, the visualizer automatically falls back to modulating by the last added stream or predefined defaults.
@export var debug_modulate_by : String

## A descriptive custom title for this node in the flow editor graph.
@export var title: String = ""
## If true, this node is bypassed during execution, and debug drawing is disabled.
@export var disabled: bool = false
## If enabled, prints performance timing logs (in microseconds) for the debug drawing loop to the console.
@export var trace: bool = false

## $param bindings: "property_name" -> "param_name". At evaluation time each listed
## setting of this node takes the value of the named parameter, looked up first in the
## graph inputs, then in the runtime params, then in the flow variables (a leading "$"
## on the parameter name is optional). When the parameter is absent the saved value is
## kept, so the graph still runs without it (e.g. in the editor). A wired parameter port
## and a per-instance override (LoomGraphNode3D.overrides) both take precedence.
## "dict_property/key" binds one entry of a Dictionary setting (e.g. "args/theme" on
## an Expression node, where a bare existing args key such as "theme" also works).
@export var bindings : Dictionary = {}

func _init():
	# Set default values when resource is created
	resource_name = "Node Settings"
	# Stable default seed: UE PCG graphs are deterministic by default, so a
	# fresh node must produce the same result every time. Per-point seeds
	# (LoomData.point_seed) decorrelate nodes that share this default.
	# Seeds stored in saved .tres files are unaffected.
	random_seed = 12345

## Hook: return false to keep property `name` from being offered as a
## parameter port of the node.
func exposeParam( name : String ) -> bool:
	return true

## Override in subclasses to declare which String properties are attribute selectors.
## Each entry: { "prop": "property_name", "port": input_port_index }
## The inspector will render these as dropdowns populated from the input data's stream names.
func _get_attribute_selector_props() -> Array[Dictionary]:
	return []
