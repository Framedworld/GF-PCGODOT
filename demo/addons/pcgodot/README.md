# PCGODOT

Unreal PCG-style procedural content generation for Godot: build scatter systems,
spline fences, dungeons and runtime world generation as node graphs in a graph
editor docked in the Godot editor, and run them in the editor or in your game.

Version 2.0.0. Apache License 2.0 (see `LICENSE` and `NOTICE` in this folder).
Documentation, demos and source: <https://github.com/Framedworld/GF-PCGODOT>

## Requirements

- **Godot 4.6 or newer** (standard or .NET build; the addon is GDScript). The docked
  editor uses API that first shipped in 4.6.
- No other addon. The optional native library speeds up some nodes (see
  [Native library](#native-library-optional)); everything works without it.

## Install

1. Download **PCGODOT** from the [Godot Asset Store](https://store.godotengine.org/), or
   the release zip from GitHub, and unzip it into your project. Either way the files must
   end up in **`res://addons/pcgodot/`**: the addon loads its own scripts from that path,
   so it does not work from another folder.
2. **Project → Project Settings → Plugins**: enable **PCGODOT**.

Updating: close the editor, replace the whole `res://addons/pcgodot/` folder, reopen.
Keep your own nodes and graphs outside that folder. Read the upgrade notes
(`docs/DEPRECATIONS.md`, link below) when you update. Coming from Godot Flow: every
`Flow*` class is now `Loom*`; see the checklist there.

## Your first graph

1. Open any 3D scene. Add a child node of type **LoomGraphNode3D** (Add Child Node →
   search "LoomGraphNode3D"). It comes with an empty graph.
2. Select the node. If the graph editor is hidden, click **PCGODOT** at the bottom of the editor to view its graph.
3. Right-click the canvas (or press `Shift+A`), type `grid` and press Return to add
   **Grid**; add **Transform Points** and **Spawn Meshes** the same way.
4. Drag a wire from each node's output to the next node's input. The graph runs as you
   edit (toggle **Auto** in the panel's toolbar, or press **Generate**):
   a grid of cubes appears under the `LoomGraphNode3D` in the viewport.
5. Click a node to edit its settings in the Details panel on the right: Grid's `x`/`z` counts,
   Transform Points' random offset and rotation ranges, Spawn Meshes' mesh.
6. Press `D` on a node to draw its points in the viewport, `A` to see its data as a
   table, `F` to frame the graph.

The graph is saved with the scene. To reuse it, save the node's **Graph** property as a
`.tres` file from the inspector and assign that file to other `LoomGraphNode3D`s.

When the game runs, every `LoomGraphNode3D` generates its graph once on `_ready`
(turn off **Generate On Ready** to drive it from code). While **Generate On Ready** is
on, what you see in the editor is a preview: it is not saved into the scene (the game
generates it again) and does not mark the scene unsaved. To **bake** the content into
the scene instead, turn **Generate On Ready** off: the previewed content is then saved
with the scene and loaded as is. **Transient Output** keeps spawned content out of the
saved scene in every case.

## Runtime API

```gdscript
var pcg : LoomGraphNode3D = $LoomGraphNode3D
pcg.seed = 1234                                  # 0 keeps each node's own seed
pcg.overrides = { "grid/x": 10 }                 # "<node name>/<setting>", this instance only
var outputs := pcg.regenerate({}, { "rows": 3 }) # cleanup() + generate(); output name -> LoomData.Data
if not pcg.last_errors.is_empty():               # [{ node, template, message }, ...]
	push_warning(str(pcg.last_errors))
pcg.generated.connect(func(outs): print(outs.keys()))
pcg.generate_async()                             # spread over frames; emits generated
pcg.cancel_generation()                          # stop it early; emits generation_cancelled
pcg.cleanup()                                    # frees only what this node spawned

# Run a graph resource without a node in the scene:
var result := LoomNodeIO.evaluate(load("res://my_graph.tres"), { "width": 12 }, 1234)
```

| `LoomGraphNode3D` | |
|---|---|
| `generate(inputs := {}, params := {}) -> Dictionary` | Run synchronously, return the outputs (`output name -> LoomData.Data`). |
| `regenerate(...)` | `cleanup()` then `generate()`. |
| `generate_async(...)` | The same over several frames (`frame_budget_ms`); listen to `generated`. A new generation or `cleanup()` cancels an unfinished one. |
| `cancel_generation()` | Stop an unfinished `generate_async()`; emits `generation_cancelled`. |
| `cleanup()` | Free everything this node spawned; emits `cleaned_up`. |
| `seed`, `args`, `params`, `overrides` | Graph seed, graph input values, runtime parameters, per-instance setting overrides. |
| `last_outputs`, `last_errors` | Results of the last generation; `last_errors` is an `Array[Dictionary]` of `{ node, template, message }`. |
| `generated(outputs)`, `generation_cancelled`, `cleaned_up` | Signals. |
| `generate_on_ready`, `transient_output`, `is_output_transient()` | Whether the graph runs at game start, and whether spawned content is kept out of the saved scene. |
| `threaded`, `output_cache` | Opt-in speed-ups with identical output. |

`LoomWorld3D` generates one graph over a large world in grid cells, on demand or
around moving generation sources. The full list of supported classes and members is
in `docs/API.md`; everything not listed there is internal and may change.

## Exported games

- Graphs, nodes and generated content work in exported games. With
  `generate_on_ready` on, spawned nodes are created at run time; content you baked
  into the scene (`generate_on_ready` off) is exported like any other node.
- Data files that nodes read as plain files (the `.csv` / `.tsv` / `.txt` tables of
  **Load Data Table**, the `.json` assets of **Load PCG Data Asset**) are added to the
  export automatically when a graph names them in its settings. A path that is only
  known at run time (bound to a parameter, set from code) is not seen: export such a
  `.csv` with Import As **Keep File (exported as is)**, and other files through the
  export preset's **Filters to export non-resource files**. The error in the exported
  game says which.
- A game that turns on `output_cache` should call `LoomOutputCache.clear()` when it
  changes level, so the cached data is released.
- Your own node scripts are found through the project setting
  `pcgodot/node_directories`, which is exported with the project. If you register
  node folders from code instead, do it in an autoload, not only in an editor plugin
  (editor plugins do not run in exported games).

## Graphs from other sources

A graph can come from a pasted clipboard or a downloaded asset, so the addon limits
what one can do:

- **Size limits.** Project settings `pcgodot/limits/max_points` (default
  10,000,000 points per node: Grid, Duplicate Point, Copy, Copy Points, Grammar
  Expand) and `pcgodot/limits/max_spawned_instances` (default 1,000,000 per
  spawner run: Spawn Scenes, Spawn Meshes, Spawn Nodes). A node that would go over a
  limit reports an error and creates nothing; `0` means unlimited.
- **Expression node.** Only math, random-number, conversion and printing functions
  and value-type constructors (`Vector3(...)`, `Color(...)`) can be called; anything
  else is the error "Function 'x' can't be used in an expression". Resource and Node
  values are never passed to an expression.
- **Files outside the project.** Nodes that load resources by path (Get Property From
  Object Path, Load PCG Data Asset, Points From Imported Scene, Load Alembic File,
  Compute Kernel shader files) refuse `user://` paths and absolute file paths unless
  `pcgodot/limits/allow_user_resource_paths` is on: loading a resource can run a
  script embedded in it.
- **Spawners and Apply On Actor** never write `script`, `owner`, `scene_file_path`
  or the `flow_owner` meta, and spawner property paths stay inside the spawned
  instance.

A graph that uses itself through Subgraph or Loop nodes fails at once ("runs
itself"): recursive graphs are not supported. A node whose script is not installed is
kept in the editor as a "Missing: <template>" placeholder that saves its settings and
wires unchanged, and is reported in `last_errors` at run time.

## Native library (optional)

`addons/pcgodot/bin/` holds a small native library that speeds up nearest-point
queries, overlap tests and sorting (Distance, Difference, Self Pruning, Relax, Sort,
...). Without it the same nodes run in GDScript and give the same results.

The release package contains it for:

| Platform | Architectures |
|---|---|
| Windows | x86_64, arm64 |
| Linux | x86_64, arm64 |
| macOS | universal (x86_64 + arm64) |
| Android | arm64, x86_64 |
| Web | wasm32, with and without thread support (needs **Extensions Support** enabled in the Web export preset) |
| iOS | none: runs on the GDScript fallback |

`bin/pcgodot.gdextension` lists exactly the libraries in your copy. On a platform
without one (iOS, 32-bit targets, or a copy built from source for fewer platforms),
Godot prints errors like these at every editor start and game launch:

```
ERROR: No GDExtension library found for current OS and architecture (...) in configuration file: res://addons/pcgodot/bin/pcgodot.gdextension
ERROR: GDExtension dynamic library not found: 'res://addons/pcgodot/bin/pcgodot.gdextension'.
```

They are harmless: the addon uses the GDScript fallback. To get rid of them, delete the
`addons/pcgodot/bin/` folder and restart the editor (the first restart prints them one
last time). That turns the native library off on every platform of the project.
Excluding the folder from an export preset does not remove the errors.

## Your own nodes

A node is one script extending `LoomNodeBase` plus a settings script extending
`LoomNodeSettings`, in a folder of your project listed in
**Project Settings → Pcgodot → Node Directories**. `docs/CUSTOM_NODES.md` has a
complete, tested example and the rules for keeping saved graphs loading.

## Documentation

- Getting started, tutorials and demo scenes: <https://github.com/Framedworld/GF-PCGODOT#readme>
- Coming from Unreal PCG: <https://github.com/Framedworld/GF-PCGODOT/blob/main/docs/COMING_FROM_UNREAL_PCG.md>
- Every node: `doc/nodes_reference.md` in this folder
- Scripting API: <https://github.com/Framedworld/GF-PCGODOT/blob/main/docs/API.md>
- Writing nodes: <https://github.com/Framedworld/GF-PCGODOT/blob/main/docs/CUSTOM_NODES.md>
- Upgrade notes: <https://github.com/Framedworld/GF-PCGODOT/blob/main/docs/DEPRECATIONS.md>
- Known gaps against Unreal PCG: <https://github.com/Framedworld/GF-PCGODOT/blob/main/docs/ROADMAP.md>
- Issues: <https://github.com/Framedworld/GF-PCGODOT/issues>
