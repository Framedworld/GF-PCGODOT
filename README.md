<p align="center"><img src="docs/images/logo.svg" alt="PCGODOT: procedural generation for Godot" width="900"></p>

**Procedural generation for Godot 4. You wire a graph; it builds the level.**

[![A city built step by step from one graph: streets, lots, a river with bridges, a skyline, suburbs, parks, street lights and traffic, then its inputs changed while it regenerates](docs/images/city.gif)](docs/video/pcgodot_build_a_city.mp4)

*One graph of 79 stock nodes builds this city: it is `demo/demos/demo_city.tscn`.
[Watch the video at full quality](docs/video/pcgodot_build_a_city.mp4).*

[![One graph builds the city](docs/store/gallery/00_one_graph.webp)](docs/store/gallery/05_city.webp)

PCGODOT is an editor plugin for building 3D content as graphs of nodes and wires, modelled on Unreal Engine's
PCG framework. Add a `LoomGraphNode3D` to a scene, wire samplers, filters and spawners together, and the result
appears in the 3D viewport as you edit: a forest on a terrain, a fence along a path, a dungeon, a whole city.
The same graph runs in the shipped game. PCGODOT is a fork and substantial expansion of
[Godot Flow](https://github.com/yabadabu/godot_flow) by Juan Abadia.

Needs Godot 4.6 or later. CI runs the test suite on Godot 4.6 and 4.7.

## Results as you wire

![The Godot editor with the city in the 3D viewport and its graph docked below](docs/store/gallery/01_editor.webp)

The graph editor docks at the bottom of the Godot editor, or floats in its own window for a second monitor
(**Make Floating** in its toolbar). Change a setting or a wire and the nodes it affects run again; the viewport
shows the result.

Right-click the graph (or press `Shift+A`) and type to find a node. Drag a wire into empty space and the menu
lists only the nodes that fit it, and connects the one you pick. Reroute dots, comment frames, undo and redo
work as you expect, and a copied selection is JSON on the clipboard, so it pastes into another editor.

## Read a graph like a recipe

![The city graph: 79 nodes in eleven numbered comment frames](docs/store/gallery/02_graph.webp)

167 nodes cover samplers, spatial data and set operations, density, attributes, filters, spawners, loops and
subgraphs. Splines, surfaces and volumes travel on wires as shapes, and combine with Difference, Intersection
and Union before a single point exists. Attribute selectors use Unreal's spellings (`$Position`, `$Scale.y`,
`@Source`). The [node reference](demo/addons/pcgodot/doc/nodes_reference.md) lists every node by category.

To keep a large graph readable, put comment frames around its steps, or collapse a selection into a subgraph:
a graph saved as its own `.tres` file, with inputs, that other graphs reuse with different values. A Loop node
runs a subgraph per point, per data entry, per attribute partition or per chunk.

## Every setting beside the graph

![The Details panel showing the settings of the selected node](docs/store/gallery/03_node_settings.webp)

Select a node and its settings open in the Details panel next to the graph. A setting can also be driven from
outside the node: wire it from a parameter port, bind it to a graph input or a runtime parameter, or override
it on one `LoomGraphNode3D` without duplicating the graph. See
[Overrides and bindings](docs/COMING_FROM_UNREAL_PCG.md#overrides-and-bindings).

## See the data, not only the result

![The Data Inspector listing a node's points as a table](docs/store/gallery/04_data_inspector.webp)

Press `A` on a node to open its output in the Data Inspector: one row per point, one column per attribute,
with sorting and filtering. Click a row and that point is highlighted in the 3D viewport. Press `D` on a node
to draw its points in the viewport as cubes tinted by density, and its splines, surfaces and volumes as lines.
Press `E` to switch a node off and let its input pass through.

## What you can build

| | |
|---|---|
| [![A city at dusk from 79 nodes](docs/store/gallery/05_city.webp)](docs/store/gallery/05_city.webp) | [![Dungeons from rules](docs/store/gallery/06_dungeon.webp)](docs/store/gallery/06_dungeon.webp) |
| [![Scatter a forest](docs/store/gallery/07_forest.webp)](docs/store/gallery/07_forest.webp) | [![Build along a spline](docs/store/gallery/08_colonnade.webp)](docs/store/gallery/08_colonnade.webp) |

Each of these is a scene in the demo project (see [Tutorials and demos](#tutorials-and-demos)). The city is a
street grid cut into lots, a river carved along a `Path3D`, and building heights that rise towards downtown.
The dungeon is rooms, corridors, walls, props and lighting on two levels, from nested subgraphs. The forest is
Epic's PCG forest quick-start, translated node by node.

Terrain can come from a `HeightMapShape3D`, a heightmap image, a mesh, or a Terrain3D or HTerrain node, and
the points sampled on it carry one weight per paint layer, so a graph can put grass on one layer and rocks on
another.

## In the editor and in the game

A `LoomGraphNode3D` generates its graph when the game starts. To drive it from a script:

```gdscript
var pcg : LoomGraphNode3D = $LoomGraphNode3D
pcg.seed = 1234                                  # 0 keeps each node's own seed
pcg.overrides = { "grid/x": 10 }                 # "<node name>/<setting>", this instance only
var outputs := pcg.regenerate({}, { "rows": 3 }) # clean up, then generate; output name -> LoomData.Data
pcg.generated.connect(func(outs): print(outs.keys()))
pcg.generate_async()                             # the same over several frames; emits generated
pcg.cleanup()                                    # frees only what this node spawned
```

For a large world, `LoomWorld3D` generates one graph in grid cells, like Unreal's partitioned PCG component:
on demand, when the scene loads, or around the player as they move. `LoomNodeIO.evaluate()` runs a graph
resource with no node in the scene. Threaded execution and an output cache are opt-in, and give the same
output as a plain run.

The [addon README](demo/addons/pcgodot/README.md) covers baking generated content into a scene, exported
games, and the limits that protect a project from a graph that came from somewhere else. The supported
classes, members and signals are in [docs/API.md](docs/API.md).

## Coming from Unreal PCG

[docs/COMING_FROM_UNREAL_PCG.md](docs/COMING_FROM_UNREAL_PCG.md) has a five-minute orientation, the hotkey
table (`D`, `A` and `E` work as they do in Unreal), a concept dictionary, the Unreal node to PCGODOT node
dictionary, and three classic Unreal tutorials (forest scatter, density-noise clumping, spline fence)
translated node by node.

## What it does not do

- **3D only.** There is no 2D graph node.
- **No GPU execution of the graph.** The Compute Kernel node runs your own compute shader over point streams
  ([docs/COMPUTE_KERNEL.md](docs/COMPUTE_KERNEL.md)). Per-point loops are GDScript; the optional native
  library speeds up distance queries, set operations, self-pruning and sorting.
- **No World Partition equivalent.** `LoomWorld3D` creates its cells when the game runs, or from a button in
  the Inspector. They are not saved or streamed as level data, and nothing generates around the editor camera.
- **No recursive graphs.** A graph that uses itself through a Subgraph or Loop node stops with an error.

[docs/ROADMAP.md](docs/ROADMAP.md) is the full list of what does not translate from Unreal PCG, or only
partly.

## Installing it in your own project

1. Download **PCGODOT** from the [Godot Asset Store](https://store.godotengine.org/), or the release zip from
   this repository's [Releases](https://github.com/Framedworld/GF-PCGODOT/releases), and unzip it into your
   project. The files must end up in `res://addons/pcgodot/`: the addon does not work from another folder.
2. **Project → Project Settings → Plugins**: enable **PCGODOT**.
3. Add a `LoomGraphNode3D` to a 3D scene and select it. If the graph editor is hidden, click **PCGODOT** at the
   bottom of the editor.
4. Right-click the graph (or press `Shift+A`), type `grid` and press Return. Add **Transform Points** and
   **Spawn Meshes** the same way and wire the three in that order: a grid of meshes appears in the viewport.

To update, close the editor, replace the whole `addons/pcgodot` folder and reopen. Keep your own nodes and
graphs outside that folder.

The release zip includes an optional native library for Windows, Linux, macOS, Android and Web. Without it
the same nodes run in GDScript and give the same results. Copying `demo/addons/pcgodot/` from a clone also
works, without the native library.

## Tutorials and demos

![Tutorial 4, the spline fence, open in the editor](docs/store/gallery/09_tutorials.webp)

The tutorials and demos are in this repository's `demo/` project, not in the release zip. Clone the
repository, open `demo/` in Godot 4.6 or later, open a scene and select its `PCG` node to see the graph.

Eight tutorial scenes in `demo/tutorials/` each teach one thing. [docs/TUTORIALS.md](docs/TUTORIALS.md) walks
through them step by step.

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

Thirteen larger scenes are in `demo/demos/`:

| Scene | Shows |
|---|---|
| `demo_city` | A city at dusk from one graph of 79 stock nodes: streets, lots, a river with quays and bridges, a skyline, suburbs thinning out to the horizon, parks, lights and traffic. Move the river or change the three graph inputs (`skyline_height`, `park_share`, `trees_per_lot`) and it regenerates |
| `demo_dungeon` | A dungeon on two levels (rooms, corridors, walls, props, lighting) from nested subgraphs |
| `demo_ue_forest` | Epic's PCG forest quick-start, translated: scan terrain, surface sample, density noise, density filter, transform, spawn |
| `demo_flashy_colonnade` | A helical colonnade with scattered rubble |
| `demo_hierarchical` | A `LoomWorld3D` streams trees (64 m cells) and rocks kept clear of them (16 m cells) around a moving generation source |
| `demo_regenerate` | Collapsed subgraphs and regeneration |
| `demo_terrain_layers` | Read a paint mask into a `layer_*` weight, then filter on it |
| `demo_density_difference` | A Difference that lowers density where shapes overlap, in place of removing points |
| `demo_subdivide_segment` | Slice a spline into sized, oriented segment points |
| `demo_rotator_op` | Combine, invert, lerp and rotate-around-axis rotation operations |
| `demo_attribute_domains` | Per-data (`@Data`) and per-point attributes |
| `demo_grid_size` | A `grid_size` marker in a plain `LoomGraphNode3D`, where it passes data through |
| `demo_compute_kernel` | A GLSL compute shader over point streams, with a CPU fallback |

The dungeon uses the bundled subset (about 6 MB) of the CC0
[KayKit Dungeon Remastered](https://kaylousberg.itch.io/kaykit-dungeon-remastered) pack. Every other scene
uses primitive meshes only. A fresh clone has no native library, so the demos run in GDScript, with the same
results.

## Your own nodes

A node is one script extending `LoomNodeBase` plus a settings script extending `LoomNodeSettings`. Keep them
in a folder of your project, outside the addon, and list that folder in
**Project Settings → Pcgodot → Node Directories** (`pcgodot/node_directories`). The add-node menu and the
game both find nodes there, in exported games too.

[docs/CUSTOM_NODES.md](docs/CUSTOM_NODES.md) has a complete, tested example and the rules that keep saved
graphs loading.

## Schematic integration

If you also use [Schematic](https://github.com/Framedworld/schematic-for-godot) (visual scripting for Godot),
PCGODOT adds 17 nodes to Schematic's action menu under **PCGODOT**: Run Generation, Regenerate, Regenerate
With Seed, Generate Over Frames, Wait Until Generated, Clear Generated Content, setters for the seed and the
overrides, and readers for the state and the outputs. They compile to plain calls on `LoomGraphNode3D`, so
nothing extra runs in the game. Schematic's own graph nodes (run a graph resource, read and write point data)
appear in the same category; they need a Schematic version that knows the `Loom*` class names. Neither addon
depends on the other.

## Documentation

- [Wiki](wiki/Home.md): guides, recipes, troubleshooting, and every node with its ports and settings.
- [Tutorials](docs/TUTORIALS.md): the eight tutorial scenes, step by step.
- [Coming from Unreal PCG](docs/COMING_FROM_UNREAL_PCG.md): orientation, hotkeys, the node dictionary,
  translated tutorials.
- [Node reference](demo/addons/pcgodot/doc/nodes_reference.md): every node, by category.
- [Scripting API](docs/API.md): the supported classes, members and signals.
- [Writing your own nodes](docs/CUSTOM_NODES.md): a tested example and the compatibility rules.
- [Compute Kernel node](docs/COMPUTE_KERNEL.md): your own GLSL compute shader over point streams.
- [Known gaps](docs/ROADMAP.md): what does not translate from Unreal PCG yet.
- [Upgrade notes](docs/DEPRECATIONS.md): changes in 2.0.0, and the checklist for projects coming from Godot
  Flow.
- [Developer notes](docs/DEVELOPMENT.md): architecture, tests, the native library and the release package,
  for working on the addon itself.

## Coming from Godot Flow

Every class was renamed from `Flow*` to `Loom*` (`FlowGraphNode3D` is now `LoomGraphNode3D`), with no
compatibility shim. Saved graphs and scenes load unchanged. The project settings moved from `flow_nodes/*` to
`pcgodot/*`; the editor moves saved values the first time it opens the project.
[docs/DEPRECATIONS.md](docs/DEPRECATIONS.md#coming-from-godot-flow) has the checklist, the full rename table
and the behaviour changes node by node.

## Building the native library

The native library is optional and the repository commits no binaries. To build it for your machine:

```bash
git submodule update --init   # pulls godot-cpp
scons                          # debug build for this platform (works in the editor)
scons target=template_release  # export-template build
```

`scons` puts the library in `demo/addons/pcgodot/bin/`. The **Release package** workflow builds it for every
supported platform and assembles the zip that goes to the Asset Store.
[docs/DEVELOPMENT.md](docs/DEVELOPMENT.md#native-library-and-release-package) has the details.

## Tests

The GdUnit4 suites are in `demo/tests`. From `demo/`:

```bash
godot --headless --path . --import   # once, and after adding scripts
godot --headless --path . -s res://addons/gdUnit4/bin/GdUnitCmdTool.gd --ignoreHeadlessMode -a res://tests
```

CI runs the whole suite on Linux with Godot 4.6 and 4.7 and the native library, and runs the golden, node and
acceleration suites again without it. The golden suite evaluates every graph in the demo project and compares
a hash of every output with a checked-in baseline, so a change in what any node produces is caught. The
baselines are recorded on Linux; [docs/DEVELOPMENT.md](docs/DEVELOPMENT.md#testing) says how to run them on
another platform. What headless tests cannot see (drawing, the mouse, undo, the 3D viewport) is in the
[manual editor check](docs/MANUAL_EDITOR_CHECK.md).

## Licence

Licensed under the Apache License 2.0: see [LICENSE](LICENSE) and [NOTICE](NOTICE). Free for personal and
commercial projects.

- Copyright 2026 Framedworld.
- PCGODOT is a fork and substantial expansion of [Godot Flow](https://github.com/yabadabu/godot_flow) by Juan
  Abadia (yabadabu), Apache 2.0. The original copyright and attributions are preserved.
- The demo dungeon assets are from
  [KayKit Dungeon Remastered](https://kaylousberg.itch.io/kaykit-dungeon-remastered) by Kay Lousberg, CC0 1.0.
