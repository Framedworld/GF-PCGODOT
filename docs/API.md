# PCGODOT scripting API

This page lists the part of PCGODOT that game code and custom nodes may rely on.
These names and signatures follow the deprecation policy in
[DEPRECATIONS.md](DEPRECATIONS.md#policy): a rename or removal keeps a shim for one
release and is listed there. **Everything else in the addon is internal** (classes,
methods and members not listed here, anything starting with `_`, the editor classes,
the executor and compiled-graph classes) and may change in any release without notice.

Every class below is a global class (`class_name`), so it can be used from any script
once the addon is in `res://addons/pcgodot/`.

- [LoomGraphNode3D](#loomgraphnode3d): run a graph from a scene
- [LoomNodeIO.evaluate](#loomnodeioevaluate): run a graph without a node
- [LoomGraphResource and LoomGraphParameter](#loomgraphresource-and-loomgraphparameter): the saved graph
- [LoomWorld3D](#loomworld3d): partitioned and runtime generation
- [LoomNodeBase](#loomnodebase): writing a node
- [LoomNodeSettings](#loomnodesettings): a node's settings
- [LoomData](#loomdata): the data on the wires
- [LoomNodeRegistry](#loomnoderegistry): where node scripts are found
- [LoomOutputCache](#loomoutputcache)

The precedence of a node setting's value at run time, highest first: a wire into the
setting's parameter port, a per-instance override (`overrides`), a `$param` binding
(`LoomNodeSettings.bindings`), the value saved in the graph.

---

## LoomGraphNode3D

`extends Node3D`. The PCG component: holds a graph, generates it, owns what it spawned.

| Member | Description |
|---|---|
| `graph : LoomGraphResource` | The graph to run. |
| `args : Dictionary` | Values of the graph's input parameters, `name -> value` (a `LoomData.Data` or a plain value). |
| `seed : int = 0` | Graph seed. `0` keeps each node's own `random_seed`; any other value derives every random node's seed from it, nested subgraphs and loops included. |
| `params : Dictionary` | Runtime parameters for every generation (what `$param` bindings and `get_*` runtime-param nodes read). |
| `overrides : Dictionary` | Per-instance setting overrides: `"<node name>/<property>" -> value`, `"<graph basename>:<node name>/<property>"` for a node inside one subgraph, `"<node name>/<dict property>/<key>"` for one entry of a Dictionary setting. |
| `generate_on_ready : bool = true` | Generate when the node enters the running game (never in the editor). |
| `transient_output : bool = false` | Spawned nodes get no owner, so they are not saved with the scene. |
| `async_generation : bool = false`, `frame_budget_ms : float = 4.0` | Make `execute()` time-sliced, at most `frame_budget_ms` per frame. |
| `threaded : bool = false` | Run independent pure nodes on `WorkerThreadPool`. Same output as a plain run. See the Logger warning in the [README](../README.md#architecture). |
| `output_cache : bool = false` | Reuse outputs of pure nodes whose settings, seed and inputs did not change (`LoomOutputCache`). Same output as a plain run. |
| `last_outputs : Dictionary` | Outputs of the most recent generation, `output name -> LoomData.Data`. |
| `last_errors : Array` | Node errors of the most recent generation, nested graphs included: `[{ "node", "template", "message" }, ...]`. Set before `generated` is emitted; empty on success. |

| Method | Description |
|---|---|
| `generate(inputs := {}, extra_params := {}) -> Dictionary` | Runs the graph synchronously and returns its outputs. `inputs` are merged over `args`, `extra_params` over `params`. Does not remove earlier output (see `regenerate`). |
| `generate_async(inputs := {}, extra_params := {}) -> void` | The same, spread over frames; listen to `generated`. |
| `regenerate(inputs := {}, extra_params := {}) -> Dictionary` | `cleanup()`, then `generate()`. |
| `cleanup() -> void` | Frees every node this component spawned (and only those), then emits `cleaned_up`. |
| `is_generating() -> bool` | True while a generation is in progress. |
| `execute() -> void` | `generate()` (or `generate_async()` when `async_generation`) with default arguments. |

| Signal | Description |
|---|---|
| `generated(outputs : Dictionary)` | After every synchronous or asynchronous generation. |
| `cleaned_up` | After `cleanup()`. |

Spawned nodes carry the meta `flow_owner` = `{ "component": <instance id>, "node": <node name> }`.

## LoomNodeIO.evaluate

```gdscript
static func evaluate(graph : LoomGraphResource, inputs : Dictionary = {}, seed : int = 0,
		params : Dictionary = {}, owner : Node3D = null, overrides : Dictionary = {}) -> Dictionary
static var last_errors : Array
```

Runs `graph` without a `LoomGraphNode3D` and returns its outputs. Without an `owner`,
spawners and scene scanners report "needs an owner node" and pass their input through
(or output nothing); pass any `Node3D` as `owner` to let them spawn under it.
`LoomNodeIO.last_errors` holds the node errors of the most recent top-level run, in
the same shape as `LoomGraphNode3D.last_errors`.

## LoomGraphResource and LoomGraphParameter

`LoomGraphResource` (`extends Resource`) is a saved graph (`.tres`).

| Member | Description |
|---|---|
| `in_params : Array[LoomGraphParameter]`, `out_params : Array[LoomGraphParameter]` | The graph's input and output parameters. |
| `data : Dictionary` | The serialised nodes, links and frames. Read it if you must; write it only through the editor (its layout is versioned and migrated on load). |
| `signal in_params_changed` | A parameter list or `data` changed. |

`LoomGraphParameter` (`extends Resource`): `name : String`, `data_type : LoomData.DataType`,
the default value in the `cte_<type>` property of its type (`cte_float`, `cte_int`,
`cte_vector`, `cte_string`, ...; `LoomGraphParameter.value_property_name(type)` names
it) and `get_default_value()`.

## LoomWorld3D

`extends Node3D`. Generates one graph over `world_bounds` in grid cells: nodes
downstream of a `grid_size` marker run once per cell of that size. Members: `graph`,
`seed`, `args`, `params`, `overrides`, `world_bounds : AABB`,
`generation_mode : GenerationMode` (`Manual`, `OnLoad`, `Runtime`),
`generation_radius : Dictionary` (grid size -> radius), `frame_budget_ms`,
`sources : Array[NodePath]`, `threaded`, `output_cache`.
Methods: `generate_all()`, `generate_bounds(aabb)`, `generate_cell(level, coord, force := false) -> Dictionary`,
`cleanup_cell(level, coord)`, `cleanup_all()`, `queue_all()`, `queue_bounds(aabb)`,
`get_levels() -> PackedInt32Array`, `get_cells(state := CellState.NONE) -> Array[Vector3i]`,
`get_cell_state(level, coord)`, `get_cell_outputs(level, coord)`, `get_cell_errors(level, coord)`,
`get_cell_component(level, coord)`, `get_cell_bounds(level, coord)`, `get_cell_at(world_pos, level)`,
`is_busy()`. Signals: `cell_generated(level, coord)`, `cell_cleaned_up(level, coord)`,
`all_generated`. In `Runtime` mode, cells are generated around generation sources: any
`Node3D` in the group `flow_generation_source`, a `LoomGenerationSource` node (it joins
that group itself; `enabled`, `radius_scale`), or the nodes in `sources`.

## LoomNodeBase

`extends RefCounted`. The base of every node script. A fresh instance is created for
each run and dropped afterwards; never `free()` one. [CUSTOM_NODES.md](CUSTOM_NODES.md)
walks through writing one.

**Override**

| Method | Description |
|---|---|
| `_init()` | Set `meta_node` (title, ports, settings class, ...). |
| `execute(ctx : LoomData.EvaluationContext)` | The node's work. Called once per bulk of input 0 with `inputs` holding that bulk. |
| `executedDisabled(ctx)` | What the node does when disabled (default: input 0 to output 0 per bulk). |
| `computeSceneFingerprint(ctx) -> Variant` | Editor only: a hash of the scene state the node reads, so the dock re-runs it only when that changed. The default follows the `scans_scene` / `queries_physics` meta flags. |
| `exposedAsInputNode(prop) -> bool` | Return false to keep a setting from becoming a parameter port. |
| `widget_init`, `widget_ready`, `widget_gui_input`, `widget_exit_tree`, `widget_refresh`, `widget_draw`, `widget_script` | Optional editor UI hooks, documented at the top of `node.gd`. |

**Use from `execute()`**

| Member | Description |
|---|---|
| `settings : LoomNodeSettings` | This run's settings (overrides and bindings applied). |
| `meta_node : Dictionary` | See [CUSTOM_NODES.md](CUSTOM_NODES.md#meta_node). |
| `name : StringName` | The node's name in the graph. |
| `rng : RandomNumberGenerator` | Seeded with `effective_seed()` before `execute()`. |
| `effective_seed() -> int` | The node's seed after the graph seed is applied. Use it, not `settings.random_seed`. |
| `get_input(idx)` | Input `idx` of this bulk: a `LoomData.Data`, or null when not connected. |
| `get_optional_input(idx)` | The same, but a port the node does not have reads as null instead of an error. |
| `require_input(port, ctx, label := "Input") -> LoomData.Data` | Input `port`, or null after reporting "`<label>` not connected" (silent in an editor preview of a graph opened on its own). Return when it is null. |
| `getSettingValue(ctx, name, default := null)` | Setting `name`, or the value wired into its parameter port. Read every setting that can have a port through this. |
| `set_output(port, data : LoomData.Data)` | Writes output `port` of the current bulk. Output 0 starts a new bulk, so set it first and once per bulk. |
| `setError(message : String)` | Reports an error: shown on the node in the editor, recorded in `last_errors` at run time. `""` clears it. |
| `newStream(size, name, init_value, data_type) -> Dictionary`, `newFloatStream(size, name, init_value)` | A stream Dictionary filled with a value or a `Callable(index)`. |
| `handleMissingOwner(ctx) -> bool`, `reportMissingOwner(ctx) -> bool` | For nodes that need a scene: true (after reporting) when `ctx.owner` is null; `handleMissingOwner` also passes input 0 through. |
| `tagFlowContent(node : Node, ctx)` | Marks a node you spawned as this component's content, so `cleanup()` frees it. |
| `removeOwnFlowContent(parent : Node, ctx, filter := Callable())` | Frees this node's content under `parent` from an earlier run. |
| `static derive_seed(graph_seed, node_seed) -> int`, `static is_ownerless_preview(ctx) -> bool` | Seed derivation; whether this is an editor preview with no owner. |

## LoomNodeSettings

`extends Resource`. Base of every node's settings class. Shared properties ("Common
Settings"): `random_seed : int = 12345`, `disabled`, `title`, `bindings : Dictionary`
(`"property" -> "param_name"`), and the debug and inspection switches
(`debug_enabled`, `inspect_enabled`, `debug_mode`, `debug_scale`, `debug_color`, ...).

## LoomData

`LoomData` is a namespace class.

- `LoomData.DataType`: `Bool`, `Int`, `Float`, `Vector`, `String`, `Resource`,
  `NodeMesh`, `NodePath`, `Color`, `Quaternion`, `Vector2` (10), `Vector4` (11),
  `Transform` (12), `Int64` (13), `Double` (14), `Invalid` (999). The values are saved
  in graphs and never change.
- Canonical stream names: `AttrPosition` (`position`), `AttrRotation` (`rotation`,
  Euler degrees), `AttrSize` (`size`), `AttrRotationQuat`, `AttrDensity`, `AttrSeed`,
  `AttrNormal`, `AttrBoundsMin`, `AttrBoundsMax`, `AttrSteepness`.
- `LoomData.point_seed(pos, node_seed) -> int`, `LoomData.resolve_seed(point_seeds, positions, i, node_seed) -> int`:
  per-point seeds (a `seed` stream if present, else the position hash, else the index).
- `LoomData.basisFromNormal(normal, up := Vector3.UP, axis := "z") -> Basis`.

**`LoomData.Data`**: one entry on a wire, a set of named streams of equal length
(one value per point) plus tags and per-data attributes.

| Member | Description |
|---|---|
| `Data.new()`, `Data.scalar(name, value, data_type := Invalid) -> Data` | An empty Data; a one-value Data (for graph inputs). |
| `size() -> int` | Number of points. |
| `findStream(name)` | The stream `{ name, data_type, container }` for a name or selector (`position.x`, `$Density`, `@last`, `@data.<name>`), or null. |
| `container(name)`, `first(name, default := null)`, `value_at(name, i, default := null)` | A stream's packed array; its first value; the value for point `i` (one-value streams broadcast). |
| `hasStream(name) -> bool`, `getContainerChecked(name, data_type)` | Whether a stored stream exists; its container when its type matches, else null. |
| `registerStream(name, container, data_type := Invalid)`, `addStream(name, data_type)`, `delStream(name)` | Add or replace a stream, add an empty one sized to the points, remove one. |
| `addCommonStreams(n)` | Adds `position`, `rotation` (zero) and `size` (one) for `n` points. |
| `duplicate() -> Data`, `cloneStream(name)` | A copy with its own containers; give one stream its own container. Never change an input in place: duplicate first. |
| `filter(indices : PackedInt32Array) -> Data`, `emptyLike() -> Data` | The given points, in that order; the same streams with no points. |
| `tags : PackedStringArray`, `set_data_attr(name, value, data_type := Invalid)`, `get_data_attr(name, default := null)` | Tags; per-data attributes (`@data.<name>`). |
| `shape : LoomSpatial`, `has_shape() -> bool` | Spatial data (spline, surface, volume) carried instead of or next to points. |

**`LoomData.EvaluationContext`**: passed to `execute()`. `owner : Node3D` (may be
null), `seed : int`, `runtime_params : Dictionary`, `variables : Dictionary`,
`graph : LoomGraphResource`, `preview : bool` (editor dock preview), and during
`LoomWorld3D` generation `bounds : AABB`, `has_bounds`, `grid_size`, `cell_coord`,
`hierarchy_level`.

## LoomNodeRegistry

```gdscript
const SETTING_NODE_DIRECTORIES := "flow_nodes/node_directories"
static func register_node_directory(directory_path : String) -> void
static func unregister_node_directory(directory_path : String) -> void
static func get_node_directories() -> Array[String]
static var template_aliases : Dictionary   # "old_template" -> "new_template"
```

Templates are looked up in `res://addons/pcgodot/nodes`, then the directories in the
`flow_nodes/node_directories` project setting, then the registered ones; the first
`<dir>/<template>.gd` wins. Prefer the project setting: it works in the editor and in
exported games with no code. See [CUSTOM_NODES.md](CUSTOM_NODES.md#where-node-scripts-live).

## LoomOutputCache

`static func clear()`: call it after editing in place a resource that a node setting
references (a `Curve`, a `Mesh`), when `output_cache` is on. `static var max_entries : int = 1024`.
