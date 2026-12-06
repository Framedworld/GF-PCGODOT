<p align="center"><img src="docs/images/logo.svg" alt="PCGODOT: procedural generation for Godot" width="900"></p>

[![Godot Engine](https://img.shields.io/badge/Godot-4.6%2B-%23478cbf?style=flat&logo=godot-engine&logoColor=white)](https://godotengine.org)
[![License](https://img.shields.io/badge/License-Apache%202.0-blue.svg)](LICENSE)

**Unreal PCG-style node-graph procedural content for Godot 4.** Build scatter systems, spline fences, dungeons, and full level-generation pipelines in a visual graph editor docked inside the Godot editor — with the data model, hotkeys, and node vocabulary Unreal PCG users already know.

PCGODOT is a fork and major expansion of [Godot Flow](https://github.com/yabadabu/godot_flow) by yabadabu.

![PCGODOT graph editor](docs/images/demo_flashy_colonnade_ui.png)

### 🎬 Demo Video

https://github.com/user-attachments/assets/fe29dea7-82c0-481c-a022-46050b05642d

---

## Coming from Unreal PCG?

**Read [docs/COMING_FROM_UNREAL_PCG.md](docs/COMING_FROM_UNREAL_PCG.md).** It has a 5-minute orientation, a hotkey table (D/A/E work exactly as in UE), a concept dictionary (`$Density` → `density`, `$Seed` → `seed`, `@Last` → `@last`, ...), a full UE-node → PCGODOT-node dictionary, and three classic UE tutorials (forest scatter, density-noise clumping, spline fence) translated node by node. The add-node menu (right-click or `Shift+A`) is organised by category; the dictionary gives the PCGODOT name and category of each UE node.

For what does **not** translate yet (GPU execution, partition cells saved as level data, an editor-viewport generation source, ...), see the honest gap list in [docs/ROADMAP.md](docs/ROADMAP.md).

---

## What's new in 2.0.0

2.0.0 is the first PCGODOT release. Compared with Godot Flow it brings the addon's architecture and vocabulary much closer to Unreal PCG:

* A compiled, cached **executor** with opt-in threaded execution and an output cache (same output as a plain run).
* **Spatial data** (splines, surfaces, volumes and their composites) as first-class wire data, drawn in the 3D viewport.
* **Hierarchical and runtime generation** with `LoomWorld3D`, and **terrain adapters** (heightmaps, meshes, Terrain3D, HTerrain) that carry paint-layer weights.
* New **attribute types** (Vector2, Vector4, Transform, Int64, Double), many new nodes, richer **spawners** (collision, selectors, spline meshes, pooling) and **loops** (per entry, partition or chunk).
* A **node conformance harness** and a [manual editor check](docs/MANUAL_EDITOR_CHECK.md) for what headless tests cannot see.

**Coming from Godot Flow**

* **Every class was renamed**: `Flow*` is now `Loom*` (`FlowGraphNode3D` → `LoomGraphNode3D`, `FlowData` → `LoomData`, ...), and the classes without a prefix gained one (`NodeSettings` → `LoomNodeSettings`, `GridNodeSettings` → `LoomGridNodeSettings`, `GraphInputParameter` → `LoomGraphParameter`). There is no compatibility shim. [docs/DEPRECATIONS.md](docs/DEPRECATIONS.md#coming-from-godot-flow) has a checklist, the full rename table and search-and-replace expressions. Saved graphs and scenes load unchanged.
* Node scripts are stateless `RefCounted` **elements** now; the editor shows them through a separate `LoomNodeWidget`. Keep `extends LoomNodeBase` in your own nodes, and do not call `free()` on a node element.
* Graphs saved by earlier versions are migrated in memory when they load (graph format v2) and are written in the new format on the next save. Behaviour changes are listed node by node in [docs/DEPRECATIONS.md](docs/DEPRECATIONS.md).
* The addon needs **Godot 4.6 or newer**.

---

## Features

* **167 node templates** covering samplers, spatial data and set operations, density workflows, attribute/metadata ops, filters, spawners, control flow, and generators — see the [Node Library Reference](demo/addons/pcgodot/doc/nodes_reference.md) (every script in `nodes/` except the `*_settings.gd` resources, UE-named alias templates such as `copy_points` and `mesh_sampler` included).
* **UE PCG parity core**: per-point `density` (0..1, sampler-initialized) and `seed` (position-derived, deterministic) streams, optional per-point `bounds_min`/`bounds_max`/`steepness`; `density_filter`, `attribute_noise`, `normal_to_density`, and `projection` nodes; UE-named alias templates (`copy_points`, `mesh_sampler`, ...).
* **Spatial data**: splines, surfaces (meshes, heightmaps, polygons) and volumes (collision shapes, CSG, meshes) travel on the wire as shapes, combine with Difference / Intersection / Union before any point exists, and become points through Surface Sampler, Volume Sampler, Spline Sampler or To Point. Points tested against a shape use their bounds box, as in Unreal (`overlap_mode`).
* **Hierarchical and runtime generation**: `LoomWorld3D` generates one graph over a world in grid cells, like Unreal's partitioned PCG component. `grid_size` markers put nodes on levels (the rest run once, Unbounded), coarse cells feed the finer cells they contain, each cell is its own `LoomGraphNode3D`, and cells are generated on demand, on load, or at runtime around generation sources (per-level radii, cleanup hysteresis, frame budget, pooling). `get_execution_bounds` and `cull_points_outside_bounds` give graphs the cell bounds.
* **Terrain adapters**: `get_surface_data` reads `HeightMapShape3D` collision, heightmap images with splat layers, terrain meshes, and Terrain3D / HTerrain nodes (detected by their methods; the suite uses fakes of the plugin APIs, and a manual run against the real plugins passed on Windows), and Surface Sampler writes one `layer_<name>` weight per paint layer onto the points.
* **Attribute types**: Bool, Int, Int64, Float, Double, Vector2, Vector, Vector4, Color, Quaternion, Transform, String and object references, with `attribute_cast`, `compare_op`, `copy_attribute`, `vector_op` / `trig_op` / `transform_op` / `bitwise_op` / `attribute_string_op`, and UE selector aliases (`$Position`, `$Scale.y`, `$BoundsMin`, `@Source`).
* **Spawners**: `spawn_meshes` mesh entries (weights, materials, shadows, visibility ranges, render layers, per-instance custom data, collision) with weighted / by-attribute / cycling selectors, `spawn_spline_mesh`, `spawn_scenes` / `spawn_nodes` with attribute-driven property overrides, `create_target_node` containers, and opt-in instance pooling.
* **Unreal-style executor**: stateless node elements, a compiled graph cached per resource, synchronous / time-sliced / threaded execution, and an output cache. Threading and caching are opt-in and give the same output as a plain run.
* **Editor-docked graph editor** ("PCGODOT" bottom panel) with a searchable add-node menu (right-click or `Shift+A`, type to filter), a Details panel for the selected node's settings, drag-wire-to-empty-space node creation, reroute dots (double-click a wire), comment frames, undo/redo, and JSON clipboard copy/paste.
* **Interactive 3D debugging**: press `D` on any node to draw its points as density-tinted cubes in the viewport, and its splines, surfaces, volumes and composites as lines; press `A` for a spreadsheet Data Inspector (a column per vector component, sorting, filtering, a summary for shape-only data) where clicking a row highlights the point in 3D.
* **Subgraphs & loops**: nest graphs as `.tres` resources with parameter pins and per-instance overrides, collapse any selection into a subgraph, and iterate with `loop` per point, per data entry (Unreal's Loop), per attribute partition or per chunk, with iteration index and key as runtime params, key-stable seeds, merged or per-iteration output, feedback, and a graph picked per iteration (`graph_attribute`; `subgraph` too).
* **Attribute selector syntax**: component access (`position.x`), `@last`, `@data.<name>` per-data attributes, virtual streams (`index`, `front`/`up`/`right`), Yaw/Pitch/Roll and `$Position`-style aliases.
* **Optional native acceleration**: a small C++ GDExtension (nearest-point and box-overlap indexes, sort orders) speeds up distance queries, difference/intersection and self-pruning. Without it the addon uses GDScript implementations that return the same results, so it runs on any platform out of the box.
* **Runtime execution**: `LoomGraphNode3D` works like a UE PCG Component — `generate()` / `generate_async()` / `cleanup()` / `regenerate()`, a graph `seed`, per-instance `overrides`, `threaded` and `output_cache` options, a `generated` signal, `last_outputs` and `last_errors` — and `LoomNodeIO.evaluate()` runs a graph from code without any node in the scene.

---

## Quick Start

### Try the demos

1. Clone the repo and open the **`demo/`** folder as a project in **Godot 4.6 or newer** (the docked editor uses `EditorDock`, which first shipped in 4.6).
2. Open `demo/tutorials/01_first_scatter.tscn` and work through the [tutorials](docs/TUTORIALS.md), or open a showcase scene in `demo/demos/`.
3. Select the `PCG` node (a `LoomGraphNode3D`) in the scene tree. If the graph editor is hidden, click **PCGODOT** at the bottom of the editor to view its graph.
4. Right-click the canvas (or `Shift+A`) and type to find a node; click a node to edit its settings in the Details panel on the right; press `D` on a node to see its points in 3D, `A` to inspect its data table, `F` to zoom-fit.

A fresh clone has no native library, so the demos run on the GDScript fallback (same results); see [Building the Native Extension](#building-the-native-extension).

### Use it in your own project

1. Get the addon: download **PCGODOT** from the [Godot Asset Store](https://store.godotengine.org/), or the release package from GitHub, and unzip it into your project. The files must end up in **`res://addons/pcgodot/`**; the addon does not work from another folder. (Copying `demo/addons/pcgodot/` from a clone also works, without the native library.)
2. **Project → Project Settings → Plugins**: enable **PCGODOT**.
3. In a 3D scene, add a **`LoomGraphNode3D`** node and select it. If the graph editor is hidden, click **PCGODOT** at the bottom of the editor to view the empty graph. Add **Sampler → Grid**, **Spatial → Transform Points** and **Spawner → Spawn Meshes**, and wire them in that order: a grid of meshes appears in the viewport.
4. Keep your own nodes and graphs outside `addons/pcgodot/`, so an update can replace that folder.

The [addon README](demo/addons/pcgodot/README.md) (also shipped in the package) covers installing, the first graph, the runtime API, exported games and the native library platforms in more detail. The scripting API is in [docs/API.md](docs/API.md).

### Runtime execution

```gdscript
# A LoomGraphNode3D generates on _ready (disable with generate_on_ready = false).
var pcg : LoomGraphNode3D = $LoomGraphNode3D
pcg.seed = 1234                               # 0 = legacy: each node keeps its own random_seed
pcg.overrides = { "scatter/x": 5 }            # "<node name>/<setting>", this instance only
pcg.threaded = true                           # opt-in: pure nodes on WorkerThreadPool, same output
pcg.output_cache = true                       # opt-in: reuse outputs of unchanged pure nodes
pcg.generated.connect(func(outputs): print(outputs.keys()))

# generate(inputs, runtime_params). A setting bound to "$rows" in the node's
# Common Settings > bindings (for example { "z": "$rows" }) reads runtime_params.rows.
var outputs := pcg.regenerate({}, { "rows": 3 })   # cleanup() + generate(); name -> LoomData.Data
var count : int = outputs["points"].size()         # Data.size / first / container / get_data_attr
if not pcg.last_errors.is_empty():                  # [{ node, template, message }, ...]
	push_warning(str(pcg.last_errors))
pcg.cleanup()                                 # frees only this component's spawned nodes

# Or evaluate a graph resource directly: no node in the scene. Spawners and scene
# scanners then report "needs an owner node" and pass their input through.
var result := LoomNodeIO.evaluate(preload("res://graphs/my_graph.tres"),
		{ "width": 12 }, 1234, { "difficulty": 2 })
```

`execute()` still works (it is `generate()` without arguments). Set
`async_generation = true` (with `frame_budget_ms`) or call `generate_async()` to
spread a generation over frames; a new generation, `cleanup()` or
`cancel_generation()` cancels an unfinished one and emits `generation_cancelled`.

With `generate_on_ready` on (the default), the content you see in the editor is a
preview: it is not saved into the scene, because the game generates it again at
start. To bake it into the scene, turn `generate_on_ready` off; the previewed content
is then saved with the scene. `transient_output = true` keeps spawned nodes out of the
saved scene in every case. See [docs/API.md](docs/API.md) for the full public API,
and the [addon README](demo/addons/pcgodot/README.md#graphs-from-other-sources) for
the size limits and other protections against graphs from untrusted sources.

### Hierarchical and runtime generation

`LoomWorld3D` generates one graph over a world in cells (Unreal's partitioned PCG
component). Nodes downstream of a `grid_size` marker run once per cell of its size;
the rest run once for the whole world.

```gdscript
var world := LoomWorld3D.new()                    # Manual mode: nothing runs on its own
world.graph = load("res://graphs/my_world.tres")
world.world_bounds = AABB(Vector3(-128, -16, -128), Vector3(256, 32, 256))
scene_root.add_child(world)
world.cell_generated.connect(func(level, coord): print("generated L", level, " ", coord))
print(world.get_levels())                         # coarsest first: 0 (Unbounded), then the grid sizes
world.generate_bounds(AABB(Vector3(-16, -16, -16), Vector3(32, 32, 32)))
print(world.get_cells(LoomWorld3D.CellState.Generated).size(), " cells")
world.cleanup_all()
```

With `demo/graphs/graph_hierarchical.tres` (markers of 64 and 16) this prints
`[0, 64, 16]`, then the Unbounded cell, four 64 cells and four 16 cells, then
`9 cells`. Set `generation_mode` to `OnLoad` or `Runtime` before the node enters the
tree to generate every cell over the first frames, or the cells around generation
sources (any `Node3D` in the group `flow_generation_source`, or a
`LoomGenerationSource` child of the player) as they move. `demos/demo_hierarchical.tscn`
streams cells around an orbiting source; in the editor, `LoomWorld3D`'s inspector has
Generate All and Cleanup All buttons.

To tune one instance without duplicating its graph, set `overrides` on the
`LoomGraphNode3D` (`{"scatter/num_points": 200}`, or
`{"my_subgraph:scatter/num_points": 200}` to target a node inside one subgraph).
To drive a node setting from a graph input, runtime param or flow variable, add
`"property" -> "$param"` to that node's `bindings` (Common Settings). A wired
parameter port beats an override, which beats a binding, which beats the saved
value. See [Overrides and bindings](docs/COMING_FROM_UNREAL_PCG.md#overrides-and-bindings).

### Architecture

The addon follows Unreal PCG's split between settings, stateless elements and a
compiled, cached task graph. [Coming From Unreal PCG](docs/COMING_FROM_UNREAL_PCG.md#architecture-how-unreals-pcg-model-maps-here)
has the full mapping; in short:

* **Elements and widgets.** A node script (`nodes/<template>.gd`, `extends LoomNodeBase`)
  is a `RefCounted` runtime element: settings in, `execute(ctx)`, data out. Every run
  creates fresh elements and drops them afterwards. The editor shows each element
  through a `LoomNodeWidget` (a `GraphNode`), which owns the ports, colours, error
  text and debug draw; nodes with custom UI implement optional `widget_*` hooks.
* **Compiled graph and executor.** `LoomCompiledGraph.for_graph(graph)` parses a
  `LoomGraphResource` once (descriptors, links, execution order, migrated data) and
  keeps it until `graph.data` changes. `LoomExecutor` runs it synchronously
  (`generate()`, `LoomNodeIO.evaluate()`), time-sliced (`generate_async()`,
  `LoomNodeIO.begin_evaluation()`), or threaded. The editor dock runs each node
  through the same executor code as the runtime.
* **Threaded and output-cache modes (opt-in, off by default).** `threaded = true` runs
  independent pure nodes on `WorkerThreadPool`; nodes that touch the scene, physics,
  rendering or graph variables stay on the main thread in their usual order.
  `output_cache = true` stores the outputs of pure nodes in `LoomOutputCache`, keyed by
  settings, seed and input content, and hands out copies. `LoomNodeTraits` says which
  nodes are pure; unknown third-party nodes are treated as main-thread and uncached.
  Both modes produce exactly the output of a plain run. Call `LoomOutputCache.clear()`
  after editing a Curve or Mesh that a node setting references in place, and when the
  game changes level (cached entries keep their data alive).

  > **Warning: script Loggers and threaded mode.** Errors and warnings a node prints
  > outside its own `setError` (a `push_error` from a `LoomData` helper, a
  > `push_warning`, an engine error) are raised on the worker thread, and Godot calls
  > every script `Logger` (`OS.add_logger`) on the raising thread. A Logger that is not
  > thread-safe can then corrupt memory and crash the process. Threaded mode runs the
  > nodes known to log this way one at a time (`LoomNodeTraits.LOGGING_TEMPLATES`), but
  > any pure node can still print an unforeseen engine error from a worker. Keep
  > `threaded` off, or make your Loggers thread-safe, when you register one.
* **Spatial data.** A `LoomData.Data` can carry a `LoomSpatial` shape on `Data.shape`
  (spline, polygon / mesh / heightfield surface, box / sphere / mesh volume, or a
  union / intersection / difference composite) instead of, or next to, point
  streams. Shapes are immutable and are sampled only when a sampler or To Point asks
  for points.
* **Hierarchical generation.** `LoomCompiledGraph` assigns every node a level from the
  `grid_size` markers upstream of it (the smallest size wins; no marker means the
  Unbounded level). `LoomWorld3D` runs each level per cell through a
  `LoomGraphNode3D` child (`LoomCell_L<size>_<x>_<z>`), coarse levels first, handing
  coarser outputs whole to the finer cells they contain. Cell ownership is half-open
  on X and Z, so `cull_points_outside_bounds` de-duplicates world-aligned scatter:
  Surface Sampler on surface data, Volume Sampler and To Point on volumes, and
  `grid_fill_bounds` with `world_anchored` give the same points through cells as in
  one piece; `sample_points` and the default `grid_fill_bounds` do not. Cleaned-up
  cell components are pooled.
* **Terrain adapters.** `LoomTerrainAdapter` (`terrain/`) reads heights, normals and
  paint-layer weights from `HeightMapShape3D`, heightmap images, meshes, and
  Terrain3D / HTerrain by duck typing, and builds a surface shape carrying the layers.
  The suite tests the two plugin adapters against fake classes that implement the
  plugin methods they call; they were also checked once against the real plugins
  (Terrain3D v1.0.2, HTerrain 1.8.1, Godot 4.7.1, Windows).
* **Loops.** `loop.iteration_mode` (Points, Entries, Partitions, Chunks),
  `output_mode` (Merge, Collection), per-iteration runtime params
  (`iteration_index`, `iteration_count`, `iteration_key`) and seeds derived from the
  iteration key; `graph_attribute` picks the graph per iteration.
* **Spawner descriptors.** `spawn_meshes.mesh_entries` holds `LoomMeshSpawnEntry`
  resources (mesh, weight, material, shadow, visibility range, layers, GI, custom
  data, collision). Everything a spawner creates carries `flow_owner` meta, so
  `cleanup()` frees exactly one component's output.
* **Runtime API.** `LoomGraphNode3D` (`generate`, `generate_async`, `cancel_generation`,
  `cleanup`, `regenerate`, `seed`, `args`, `params`, `overrides`, `threaded`,
  `output_cache`, `generated`, `generation_cancelled`, `last_outputs`, `last_errors`),
  `LoomWorld3D` for partitioned
  generation, and `LoomNodeIO.evaluate` for owner-less runs, as in the examples above.

### Schematic integration

If you also use [Schematic](https://github.com/Framedworld/schematic-for-godot) (visual scripting for Godot), the addon's `schematic_kit.gd` adds 17 nodes to Schematic's action menu under **PCGODOT**: Run Generation, Regenerate, Regenerate With Seed, Generate Over Frames, Wait Until Generated, Clear Generated Content, seed and override setters, and state and output readers. They compile to plain calls on `LoomGraphNode3D`, so nothing extra runs in the game. Schematic's built-in graph nodes (run a graph resource, read and write point data, write a graph node as a Schematic) appear in the same category; they need a Schematic version that knows the `Loom*` class names. Neither addon depends on the other.

### Your own nodes

Keep project nodes **outside** the addon folder so the addon can be upgraded by
replacing its directory, and list their folders in
**Project Settings → Pcgodot → Node Directories** (`pcgodot/node_directories`).
The editor's add-node menu and the runtime both find templates there, also in
exported games:

```ini
# project.godot
[pcgodot]
node_directories=PackedStringArray("res://game/pcg_nodes")
```

A node is `<dir>/<template>.gd` extending `LoomNodeBase` plus a settings script
extending `LoomNodeSettings`; its `meta_node` dictionary sets the title, category,
colour, ports and execution traits. [docs/CUSTOM_NODES.md](docs/CUSTOM_NODES.md) has a
complete, tested example, the `meta_node` key table, how settings become parameter
ports, and the rules that keep saved graphs loading (append settings, never rename a
template, and never reuse the name of a stock template: the first node directory
wins, in the editor as in the game, and the duplicate is reported as an error). A
node whose script is missing stays in the graph as a "Missing: <template>"
placeholder until the script is back.

---

## Tutorials and Demo Scenes

### Tutorials

Eight scenes in `demo/tutorials/`, one common feature set each, with numbered comment frames in every graph. Step-by-step notes are in [docs/TUTORIALS.md](docs/TUTORIALS.md).

| Scene | Shows |
|---|---|
| `01_first_scatter` | Grid → Transform Points → Spawn Meshes: the shape of every graph |
| `02_surface_scatter` | Scatter on a mesh, then thin it with density noise and a density filter |
| `03_attributes_and_filters` | Per-point attributes, splitting a stream with Filter, size driven by an attribute |
| `04_spline_fence` | Posts along a `Path3D` and a rail mesh bent along it |
| `05_exclusion_zones` | Clear a strip around a road with Difference; remove overlaps with Self Pruning |
| `06_subgraphs_and_parameters` | One subgraph used twice with different parameter values |
| `07_weighted_variety` | Weighted mesh variants and per-instance colour |
| `08_runtime_generation` | Regenerate from a script with a seed and runtime parameters |

### Showcase demos

Larger scenes in `demo/demos/`:

| Scene | Shows |
|---|---|
| `demo_ue_forest` | **Epic's PCG forest quick-start, translated** — scan terrain → surface sample → density noise → density filter → transform → spawn ([tutorial walkthrough](docs/COMING_FROM_UNREAL_PCG.md)) |
| `demo_dungeon` | Full procedural dungeon (rooms, corridors, walls, props, lighting, two levels) via nested subgraphs, built from the bundled CC0 KayKit meshes |
| `demo_city` | A city at dusk from one graph of 37 stock nodes: street grid → lots → a river carved along a `Path3D` → building heights from the distance to downtown → towers, parks and street lights. Move the river or change the three graph inputs (`skyline_height`, `park_share`, `trees_per_lot`) and it regenerates |
| `demo_flashy_colonnade` | Helical colonnade architecture + rubble scatter |
| `demo_hierarchical` | Hierarchical and runtime generation — a `LoomWorld3D` streams trees (64 cells) and rocks kept clear of them (16 cells) around an orbiting generation source |
| `demo_regenerate` | Collapsed subgraphs + regeneration |
| `demo_rotator_op` | Combine/Invert/Lerp/RotateAroundAxis rotation ops (Euler or quaternion) |
| `demo_density_difference` | Density-aware Difference — overlap *attenuates* density instead of hard-removing points |
| `demo_subdivide_segment` | Slice a spline into sized, oriented sub-segment points |
| `demo_attribute_domains` | Per-data (`@Data`) vs per-point attributes via `add_attribute` domains |
| `demo_terrain_layers` | Paint-layer sampling — read a mask texture into a `layer_*` weight, then filter on it |
| `demo_grid_size` | A `grid_size` marker in a plain `LoomGraphNode3D`, where it is a pass-through (see `demo_hierarchical` for per-cell execution) |
| `demo_compute_kernel` | Escape hatch: run a GLSL compute shader over point streams (graceful CPU fallback) |

> **Assets:** the repository bundles the demo-referenced subset (~6 MB) of the CC0 [KayKit Dungeon Remastered](https://kaylousberg.itch.io/kaykit-dungeon-remastered) pack, so `demo_dungeon` works out of the box on a fresh clone. The tutorials and all other demos are self-contained (primitive meshes only).

---

## Gallery

| | |
|---|---|
| **City at dusk** — one graph of stock nodes: street grid, lots, a river carved along a `Path3D`, a skyline that rises downtown, parks and street lights ![City demo](docs/images/demo_city.jpg) | **The city graph** — 37 nodes in nine comment frames, with three graph inputs ![City graph](docs/images/demo_city_graph.png) |
| **UE PCG forest quick-start** — scan terrain → sample → density noise → filter → spawn ![UE Forest Demo](docs/images/demo_ue_forest.webp) | **Procedural dungeon** — rooms, corridors, props, lighting via nested subgraphs (KayKit CC0 assets) ![Dungeon Demo](docs/images/demo_dungeon.webp) |
| **Tutorial 2: surface scatter** with density noise and a density filter ![Surface scatter](docs/images/tutorials/02_surface_scatter.jpg) | **Tutorial 5: exclusion zones** — trees cleared around a road ![Exclusion zones](docs/images/tutorials/05_exclusion_zones.jpg) |
| **Tutorial 7: weighted variants** with per-instance colour ![Weighted variety](docs/images/tutorials/07_weighted_variety.jpg) | **Collapse to subgraph** — the subgraph opens in its own tab, its inputs in the Details panel ![Subgraph Collapse](docs/images/demo_subgraph_collapsed.png) |
| **Procedural colonnade + rubble** ![Helical Colonnade](docs/images/demo_flashy_colonnade.jpg) | **Tutorial 4: spline fence** — posts and a bent rail along a `Path3D` ![Spline fence](docs/images/tutorials/04_spline_fence.jpg) |
| **Hierarchical world** — a `LoomWorld3D` streams trees (64 m cells) and rocks (16 m cells) around a moving generation source ![Hierarchical world](docs/images/demo_hierarchical.jpg) | **Viewport debug draw for shapes** — heightfield, mesh surface, spline polygon and a Difference composite (press `D`) ![Debug draw of shapes](docs/images/debug_draw_shapes.png) |

---

## Documentation

* **[Coming From Unreal PCG](docs/COMING_FROM_UNREAL_PCG.md)** — orientation, hotkeys, concept dictionary, the full UE→PCGODOT node dictionary, translated tutorials.
* **[Known gaps](docs/ROADMAP.md)** — honest list of UE PCG features not covered yet.
* **[Node Library Reference](demo/addons/pcgodot/doc/nodes_reference.md)** — every node, by category, linked to source.
* **[Scripting API](docs/API.md)** — the supported classes, members and signals for game code and custom nodes.
* **[Writing your own nodes](docs/CUSTOM_NODES.md)** — a tested example node, the `meta_node` keys and the compatibility rules.
* **[Upgrade notes and deprecations](docs/DEPRECATIONS.md)** — the Godot Flow → PCGODOT rename table, removed or renamed scripts, templates and semantics, and the deprecation policy.
* **[Compute Kernel node](docs/COMPUTE_KERNEL.md)** — running your own GLSL compute shader over point streams.
* **[Developer notes](docs/DEVELOPMENT.md)** — architecture, tests, golden baselines, the native library and graph migrations, for working on the addon itself.
* **[Manual editor check](docs/MANUAL_EDITOR_CHECK.md)** — the 40-minute check list for what the headless tests cannot see (drawing, mouse, inspector, undo, the 3D viewport).

---

## Building the Native Extension

The native library is optional. The repository commits no binaries: on a fresh clone the nodes run on the GDScript implementations behind `LoomAccel`, which return the same results as the native ones (the `gdunit_fallback` CI job checks this against the golden baseline). To build the library for your machine:

```bash
git submodule update --init   # pulls godot-cpp
scons                          # editor/debug build for this platform
scons target=template_release  # export-template build
```

`scons` puts the library in `demo/addons/pcgodot/bin/` and writes `bin/pcgodot.gdextension` listing what is there (`tools/make_gdextension.py`). The C++ source is in `demo/addons/pcgodot/native/src/`: `LoomPointIndex` (k-d tree), `LoomBoxIndex` (hashed grid) and `LoomSort`, built against the bundled `godot-cpp` bindings (MIT, see [NOTICE](NOTICE)).

### Asset Store package

The **Release package** workflow (`.github/workflows/release_package.yml`, run from the Actions tab) builds the native library in debug and release for Windows and Linux (x86_64, arm64), macOS (universal), Android (arm64, x86_64) and Web (with and without threads), writes a `pcgodot.gdextension` that lists exactly the libraries built, smoke-tests the package in an empty Godot 4.6 project (import, editor start with the plugin enabled, a small graph run; any `ERROR` line fails the job), and uploads a `pcgodot-<version>` artifact whose root is `addons/pcgodot/`. That artifact is the file to upload as a version on the Godot Asset Store. It leaves out the demos, the tests and the C++ sources.

---

## Testing & CI

The GdUnit4 suites live in `demo/tests`: `nodes/` per-node semantics, `evaluator/` graph-level behaviour of `LoomNodeIO.evaluate_graph`, `executor/` the compiled graph, executor modes, node traits, output cache and widget, `executor/conformance/` the node conformance harness, `editor/` a headless editor smoke harness that runs every golden graph through the dock and compares it with the runtime (plus the type plumbing, Data Inspector model, debug-draw line builder and mode-dependent ports), `spatial/` shapes and the shape-aware nodes, `terrain/` the terrain adapters (Terrain3D and HTerrain against fakes of their APIs), `world/` hierarchical and runtime generation (levels, cells, partition invariance, the scheduler with an injected clock and fake sources), `spawn/` the spawners, `attributes/` the attribute types and selector aliases, `runtime/` the component API and the seed-zero back-compat check, `stabilization/` regression tests for the stabilization fixes, and `golden/` whole-graph regression. From `demo/`:

```bash
godot --headless --path . -s res://addons/gdUnit4/bin/GdUnitCmdTool.gd --ignoreHeadlessMode -a res://tests
# a narrower run: -a res://tests/executor
```

`executor/executor_modes_golden_test.gd` runs the whole golden set threaded and with the output cache cold and warm, and requires the same hashes as the plain run. The **node conformance harness** (`executor/conformance/`) runs every registered template, with default settings and synthetic inputs (points with every attribute type, empty and single-point data, attribute sets, one Data per shape class), and fails on input mutation, non-determinism, a worker-thread result that differs from the main thread, or a cache hit that differs from a fresh run; new nodes are covered as soon as they have a traits row. `godot --headless --path . -s res://tests/executor/conformance/tools/conformance_report.gd` prints its per-template table. What the headless suites cannot see (drawing, mouse, inspector, undo, the 3D viewport) is in the [manual editor check](docs/MANUAL_EDITOR_CHECK.md). `demo/tests/perf/executor_benchmark.gd`, `loop_benchmark.gd`, `cleanup_benchmark.gd` and `node_benchmark.gd` are benchmark scripts, not tests: `godot --headless --path . -s res://tests/perf/executor_benchmark.gd`. `node_benchmark.gd` times node cases, data-layer primitives and the executor phases at 1k, 10k and 100k points, and `exact_fingerprint.gd` prints a SHA-256 of the raw output of every golden graph and node, to check that an optimization changes no bit.

CI runs the same `res://tests` tree in the `gdunit_validate` job with the freshly built Linux GDExtension. The **golden-output harness** (`demo/tests/golden`) evaluates every graph in `demo/graphs`, `demo/demos` and `demo/tutorials` (including the graphs embedded in scenes), and compares a per-node hash of every output stream, the spawned-node count and the node errors against the checked-in `baseline.json`; a failure names the graph, node, port and stream that drifted. After an intended output change, regenerate it with `FLOW_GOLDEN_UPDATE=1` and review the diff. Game projects can copy the harness and point it at their own graphs with `FLOW_GOLDEN_GRAPH_DIRS` / `FLOW_GOLDEN_BASELINE` to check a re-baseline of the addon before and after; see [demo/tests/golden/README.md](demo/tests/golden/README.md).

**Tested on:** CI runs the suite on Godot 4.6 and 4.7 (Linux). Before the 2.0.0 release the suite was also run on Windows 11 with Godot 4.7.1: the full suite (2,699 cases, 0 failures; the golden and seed-zero baselines pass off Linux as `PLATFORM_NOISE` warnings), real-editor automation of the dock, Data Inspector, undo/redo and viewport debug draw, and the Terrain3D v1.0.2 and HTerrain 1.8.1 adapters against the real plugins.

---

## License & Attributions

Licensed under the **Apache License 2.0** — see [LICENSE](LICENSE).

* Copyright 2026 Framedworld.
* PCGODOT is a fork and substantial expansion of **[Godot Flow](https://github.com/yabadabu/godot_flow)** by yabadabu (Apache 2.0); original copyright and attributions are preserved. See [NOTICE](NOTICE).
* Demo dungeon assets are from **[KayKit Dungeon Remastered](https://kaylousberg.itch.io/kaykit-dungeon-remastered)** by Kay Lousberg, licensed **CC0 1.0** (public domain) — the demo-referenced subset is bundled; the full pack is a free download.
