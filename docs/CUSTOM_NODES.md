# Writing your own nodes

A PCGODOT node is two GDScript files in a folder of your project: the node script
(`<template>.gd`, which extends `LoomNodeBase`) and its settings
(`<template>_settings.gd`, which extends `LoomNodeSettings`). Nothing has to be
registered by hand once the folder is listed in a project setting. This page builds
a complete node, then explains each part. The two files below were run as shown, in
a project that contains only the addon, both in the editor and in an exported game.

- [A complete node](#a-complete-node)
- [Where node scripts live](#where-node-scripts-live)
- [execute(), inputs, outputs and bulks](#execute-inputs-outputs-and-bulks)
- [meta_node](#meta_node)
- [Settings and parameter ports](#settings-and-parameter-ports)
- [Keeping saved graphs loading](#keeping-saved-graphs-loading)
- [Randomness, the scene and threads](#randomness-the-scene-and-threads)

For the full list of helpers, see [API.md](API.md#loomnodebase).

---

## A complete node

"Raise Points" moves every point of its input up by an amount and records the offset
in an attribute. The amount is a setting that can also be wired from another node.

**1. Create the folder `res://game/pcg_nodes/` and list it in the project setting.**
In **Project Settings → General**, find **Pcgodot → Node Directories** and add
`res://game/pcg_nodes`. (The setting is there once the PCGODOT plugin is enabled.)
`project.godot` then contains:

```ini
[pcgodot]

node_directories=PackedStringArray("res://game/pcg_nodes")
```

**2. `res://game/pcg_nodes/mygame_raise_points_settings.gd`**

```gdscript
@tool
class_name MyGameRaisePointsSettings
extends LoomNodeSettings

## Settings of the Raise Points node. The group name must equal the node's
## meta_node "title": only properties after it become parameter ports.
@export_group("Raise Points")

## How far every point moves up, in metres.
@export var amount : float = 1.0
## Name of the Float attribute that records the offset ("" writes none).
@export var offset_attribute : String = "raised"

func _init() -> void:
	super._init()
	resource_name = "Raise Points Settings"
```

**3. `res://game/pcg_nodes/mygame_raise_points.gd`**

```gdscript
@tool
extends LoomNodeBase

## Raise Points: moves every point of its input up by `amount` and records the
## offset in a Float attribute.

func _init() -> void:
	meta_node = {
		"title": "Raise Points",
		"category": "My Game",
		"hue": 0.62,
		"tooltip": "Moves every point up by Amount and records the offset in an attribute.",
		"settings": MyGameRaisePointsSettings,
		"ins": [ { "label": "In" } ],
		"outs": [ { "label": "Out" } ],
		"pure": true,
	}

func execute(ctx : LoomData.EvaluationContext) -> void:
	# Runs once per bulk; `inputs` holds this bulk's data.
	var source : LoomData.Data = require_input(0, ctx, "In")
	if source == null:
		return
	# getSettingValue reads a wire into the Amount parameter port when there is
	# one, else the saved value (overrides and bindings are already applied).
	var amount : float = float(getSettingValue(ctx, "amount", settings.amount))

	# Never change an input in place: other nodes may read the same Data.
	# duplicate() copies every stream, so the copy can be edited freely.
	var result : LoomData.Data = source.duplicate()
	var positions = result.getContainerChecked("position", LoomData.DataType.Vector)
	if positions == null:
		setError("In has no position stream")
		return
	# Packed arrays are shared by reference: this edits the stream in `result`.
	for i in positions.size():
		positions[i] += Vector3(0.0, amount, 0.0)

	if not settings.offset_attribute.is_empty():
		var offsets := PackedFloat32Array()
		offsets.resize(positions.size())
		offsets.fill(amount)
		result.registerStream(settings.offset_attribute, offsets, LoomData.DataType.Float)

	# Output 0 starts this bulk's outputs; set it exactly once per execute().
	set_output(0, result)
```

**4. Use it.** Open a graph (select a `LoomGraphNode3D`), right-click the canvas: the
node is in the **My Game** submenu as **Raise Points**. Wire `Grid → Raise Points →
Output`. In the sidebar, **Amount** and **Offset Attribute** are under "Raise Points",
and the node shows a parameter port for each when you expand its options.

What the node does when it runs, as checked:

| Graph | Result |
|---|---|
| Grid 3 × 2 → Raise Points → Output | 6 points at y = 1, a `raised` stream of 1.0 |
| the same, with `overrides = { "raise/amount": 5.0 }` on the `LoomGraphNode3D` | y = 5 |
| a Float graph input `lift` wired into the Amount port, run with `{ "lift": 7.0 }` | y = 7 (the input's default without it) |
| two Grids (2 and 3 points) wired into In | `execute()` runs twice, once per bulk; both come out raised |
| In not connected | no output, `last_errors` = `[{ "node": "raise", "template": "mygame_raise_points", "message": "In not connected" }]` |

The template id is the file name without `.gd`: `mygame_raise_points`. It is saved in
every graph that uses the node, so do not rename the file once graphs use it (see
[Keeping saved graphs loading](#keeping-saved-graphs-loading)).

---

## Where node scripts live

Keep your nodes **outside** `res://addons/pcgodot/`, so the addon can be updated by
replacing its folder. Templates are looked up in this order; the first folder that
has `<template>.gd` wins, in the editor and in the game alike:

1. `res://addons/pcgodot/nodes` (the stock nodes),
2. the folders in the project setting `pcgodot/node_directories`,
3. folders added with `LoomNodeRegistry.register_node_directory("res://...")`.

Use the **project setting**. It is read by the editor and by the game, so an
exported game finds your nodes with no code. If you call
`register_node_directory()` instead, call it where it also runs in the game: an
autoload's `_init()` or `_ready()`, or before your first `generate()`. An
`EditorPlugin` alone is not enough: editor plugins do not run in exported games,
and graphs using your nodes then fail with "Node template 'X' of node 'N' was not
found" (also listed in `last_errors`).

When the editor opens a graph whose node script it cannot find, it keeps the node as
a "Missing: <template>" placeholder: the node does not run, but its settings and
wires are saved unchanged, so nothing is lost while the script is missing.

Rules for the files in a node folder:

- Every `.gd` file that does not end in `_settings.gd` is treated as a node script.
  Name settings files `<template>_settings.gd`, and keep helper scripts in another
  folder (the editor warns "Skipping non-PCG-node script" for each one it finds).
- The template id is the file name. Prefix it with your project
  (`mygame_room_loop.gd`). Do not reuse a template name that a folder earlier in
  the list already provides (a stock node, or another addon's): your script is
  ignored in the editor and in the game, and reported as an error ("Node script ...
  is ignored: template '...' is already provided by ...").
- `input_*` and `output_*` names are reserved for the graph parameter nodes: a
  script of yours with such a name is ignored and reported as an error.

---

## execute(), inputs, outputs and bulks

A node instance is a `RefCounted` created fresh for every run. Do not keep state
between runs in member variables, and never `free()` one.

Data on a wire is a list of **bulks**: one `LoomData.Data` per bulk. A node that
wires two outputs into the same input receives two bulks there. Your node runs
`execute(ctx)` **once per bulk of input 0**; during each call `get_input(i)` returns
that bulk's Data on input `i` (or null when nothing is connected). Parameter ports
always read the first bulk of their source.

- `require_input(port, ctx, "In")` returns the input or null; on null it has already
  reported "In not connected" (silently emitting an empty output in the editor's
  preview of a graph opened without a node), so just `return`.
- `set_output(port, data)` writes an output of the current bulk. **Output 0 starts a
  new bulk**, so set output 0 first and then the other outputs; setting output 0
  twice in one `execute()` produces two bulks (that is how a node splits its input
  into several entries). Setting output 1 before output 0 is an error.
- `setError("...")` reports a problem: the editor shows it on the node, and at run
  time it lands in `LoomGraphNode3D.last_errors` / `LoomNodeIO.last_errors`. Prefer
  it to `push_error`, and usually emit nothing after it.
- Never change an input `Data` or its arrays: the same Data can feed other nodes,
  and the output cache keeps it. `duplicate()` it (or `cloneStream(name)` the one
  stream you change) first.

`LoomData.Data` holds named streams of equal length: `position`, `rotation` (Euler
degrees), `size`, `density`, `seed` and any attribute you add. Read with
`findStream(name)`, `container(name)`, `value_at(name, i)`; write with
`registerStream(name, container, data_type)`. See [API.md](API.md#loomdata).

---

## meta_node

`meta_node` is a Dictionary set in `_init()`. It is read when the editor lists the
node and every time the node runs.

| Key | Type | What it does |
|---|---|---|
| `title` | String | The node's title in the add-node menu and on the canvas, and the name of the settings group whose properties become parameter ports (see below). Required in practice. |
| `tooltip` | String | Tooltip of the node and of its add-node menu entry. |
| `category` | String | Add-node submenu, and the title-bar colour when no `hue`/`color` is set. `Sampler`/`Generator`, `Spatial`, `Filter`, `Density`/`Math`, `Metadata`/`Attribute`, `Spawner`/`Transform`, `ControlFlow`/`Utility`/`Debug`, `Input`/`Output` (case, spaces, `_`, `-` and a plural `s` ignored) get the Unreal-style colours; any other category gets a colour derived from the template name. Without a category the node goes to **Utility**. |
| `hue` | float 0..1 | Title-bar hue. Wins over `category`. Give every node of one project category the same hue. |
| `color` | Color | Title-bar colour (its hue is used). Wins over `hue` and `category`. |
| `aliases` | Array of String | Other names for the node (the stock nodes list their Unreal names). Kept for reference; the add-node menu does not search them. |
| `settings` | Script | The settings class (a `class_name` or a `preload`ed script) extending `LoomNodeSettings`. Without it the node gets plain `LoomNodeSettings` (common settings only). |
| `ins` | Array of Dictionary | Input ports, in order. Each: `label` (shown text), optional `data_type` (a `LoomData.DataType`: colours the port and limits hand-drawn wires to outputs of the same type; leave it out for point data, as the stock nodes do), optional `multiple_connections` (default true; false makes a new wire replace the old one), optional `optional` (default false; true for an input the node works without, so that **Validate** does not report it when it is not connected; override `is_input_required(port)` when that depends on the settings). The number of entries is the number of flow inputs; parameter ports come after them. |
| `outs` | Array of Dictionary | Output ports, in order: `label`, optional `data_type`. |
| `pure` | bool | True when the output depends only on settings, seed and inputs: the node may run on a worker thread (`threaded`) and its output may be cached (`output_cache`). False or absent: main thread, never cached. |
| `main_thread` | bool | Forces (true) or allows (false) main-thread execution regardless of `pure`. `"pure": true, "main_thread": true` means cacheable but never on a worker. |
| `logs` | bool | True when the node may print engine errors or warnings outside `setError` (`push_warning`, helpers that `push_error`). Threaded mode then runs it on the calling thread, one at a time, because script Loggers are not thread-safe. |
| `is_final` | bool | The node is an execution root: it runs even when no Output node depends on it (spawners, side effects). Non-final nodes that nothing downstream needs are skipped. |
| `scans_scene` | bool | The node reads the scene tree. The editor dock then re-runs it after any scene edit. Do not combine with `pure`. |
| `queries_physics` | bool | The node queries physics. The dock re-runs it when a collision object of the scene changes. Do not combine with `pure`. |
| `hide_inputs` | bool | No parameter ports for the node's settings. |
| `auto_register` | bool | False hides the node from the add-node menu (graphs that already use it still load). |
| `trace` | bool | Prints how parameter ports are found and read, for debugging. (The per-node `trace` setting in Common Settings prints the inputs of each bulk.) |

A node that writes into the scene (spawns nodes) must not be `pure`, should be
`is_final`, should tag what it creates with `tagFlowContent(node, ctx)` so `cleanup()`
removes it, and should call `handleMissingOwner(ctx)` first so it reports a clear
error when the graph runs without a `LoomGraphNode3D`. Look at
`addons/pcgodot/nodes/spawn_scenes.gd` for a full example.

---

## Settings and parameter ports

- The settings class must extend `LoomNodeSettings` and should have `@tool` and a
  `class_name` unique in your project. Call `super._init()` in its `_init()`.
- Every `@export` property is saved in the graph and shown in the sidebar under the
  `@export_group` / `@export_category` it follows.
- **Parameter ports** are offered only for the stored, editable properties declared
  **after an `@export_group` or `@export_category` named exactly like
  `meta_node.title`** ("Raise Points" above), up to the common settings; later
  groups of your own (`@export_group("Advanced")`) are included. Properties declared
  before that group get no port, and a typo in the group name silently gives the node
  no parameter ports at all.
- Read every setting that can have a port with `getSettingValue(ctx, "name", default)`;
  reading `settings.name` directly ignores a wire into its port. Overrides and
  `$param` bindings are applied to `settings` before `execute()`, so both forms see
  them.
- Override `exposedAsInputNode(prop) -> bool` in the node script to keep a setting
  from becoming a port.
- The common settings (`random_seed`, `disabled`, `debug_*`, `inspect_enabled`,
  `title`, `bindings`, `trace`) come from `LoomNodeSettings`; do not redeclare them.

---

## Keeping saved graphs loading

Graphs save each node's template id, its settings by property name, and wires to
parameter ports by **port index** (the position of the setting among the node's
parameter ports). So, once graphs use a node:

- **Keep the file name** (the template id). To rename, keep the old name loading
  with `LoomNodeRegistry.template_aliases["old_name"] = "new_name"` set before graphs
  load (in an autoload), and re-save the graphs.
- **Only append settings.** Add new properties at the end of the node's group.
  Inserting or reordering properties moves the parameter-port indices, and saved
  wires then land on the wrong setting.
- **Do not rename or remove a property.** A saved value under the old name is
  dropped silently, and removing a property moves the ports after it. Keep the old
  property where it is (its tooltip can say it is unused) and read it in
  `execute()` if needed.
- **Only append enum members.** Enum settings are saved as integers, so inserting a
  member changes the meaning of every saved value after it.
- Give a new property the default that reproduces the old behaviour, since graphs
  saved before it existed load with the default.

---

## Randomness, the scene and threads

- Use the node's `rng` (seeded per run) or `effective_seed()`, never
  `settings.random_seed` directly: `effective_seed()` applies the graph seed of
  `LoomGraphNode3D.seed`, so two components with different seeds differ. For
  per-point randomness that does not shift when points are added or reordered, seed
  each point with `LoomData.resolve_seed(seed_stream, positions, i, effective_seed())`.
- `ctx.owner` is the `LoomGraphNode3D` (or any `Node3D` passed to
  `LoomNodeIO.evaluate`), and may be null. Nodes that touch the scene must not be
  `pure`.
- A `pure` node may run on a worker thread: it must not touch the scene tree,
  physics, rendering, `ctx.owner`, `ctx.variables` or `ctx.runtime_params`, and must
  guard any static cache with a `Mutex`.
- `scans_scene` and `queries_physics` also work for a node inside a subgraph or a
  loop body: the editor re-runs that subgraph or loop node after a scene edit, as it
  does for the stock scene-reading nodes.
