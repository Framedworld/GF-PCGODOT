<p align="center"><img src="docs/images/logo.svg" alt="PCGODOT: procedural generation for Godot" width="900"></p>

**Procedural generation for Godot 4. You wire a graph; it builds the level.**

[![A city built step by step from one graph: streets, lots, a river with bridges, a skyline, suburbs, parks, street lights and traffic, then its inputs changed while it regenerates](docs/images/city.gif)](https://youtu.be/3OuKiipV-Ao)

*One graph of 79 stock nodes builds this city: it is `demo/demos/demo_city.tscn`.
[Watch the points build a city and a forest](https://youtu.be/3OuKiipV-Ao) (55 s, YouTube).*

PCGODOT is an editor plugin for building 3D content as graphs of nodes and wires, modelled on Unreal Engine's
PCG framework: a forest on a terrain, a fence along a path, a dungeon, a whole city. It needs Godot 4.6 or later.

**[Install](#install)** · **[How it works](#how-it-works)** · **[Tutorials and demos](#tutorials-and-demos)** ·
**[Documentation](#documentation)** · **[Coming from Unreal PCG](#coming-from-unreal-pcg-or-godot-flow)**

## How it works

![Four views of one meadow: points scattered on it, the points shaded by noise, only the dense ones left with the road cut out, then trees, rocks and bushes spawned on them](docs/store/gallery/00_points.webp)

A graph works on **points**. Each point has a position, a rotation, a size, a density and any attribute you
add. The meadow above is `demo/demos/demo_points.tscn`, and its graph does four things:

1. **Scatter.** Surface Sampler puts points on the meadow mesh.
2. **Noise.** Noise writes a density into every point.
3. **Filter and cut.** Density Filter keeps the dense points. Difference removes those on the road, using
   points sampled along its `Path3D`.
4. **Spawn.** Spawn Meshes puts a tree on each point that is left, and rocks and bushes in the meadow.

167 nodes cover samplers, spatial data and set operations, density, attributes, filters, spawners, loops and
subgraphs. The [node reference](demo/addons/pcgodot/doc/nodes_reference.md) lists them by category.

## In the editor

![The Godot editor: the meadow in the 3D viewport showing one node's points as cubes, its graph docked below with that node selected](docs/store/gallery/05_see_the_points.webp)

The graph editor docks at the bottom of the Godot editor, or floats in its own window (**Make Floating**).
Change a setting or a wire and the nodes it affects run again; the viewport shows the result.

| Key | Does |
|---|---|
| `D` | Draw the selected node's points in the viewport, as cubes shaded by density |
| `A` | Open the node's output in the Data Inspector: one row per point, one column per attribute |
| `E` | Switch the node off and let its input pass through |
| `Shift+A` or right-click | Search for a node to add. Drag a wire into empty space to list only the nodes that fit |

- **Details panel.** Select a node and its settings open beside the graph. A setting can come from a wire, a
  graph input, a runtime parameter, or an override on one `LoomGraphNode3D`
  ([overrides and bindings](docs/COMING_FROM_UNREAL_PCG.md#overrides-and-bindings)).
- **Large graphs.** Comment frames, reroute dots, and subgraphs: a selection saved as its own `.tres` that other
  graphs reuse with different inputs. A Loop node runs a subgraph per point, per entry or per partition.
- **Shapes before points.** Splines, surfaces and volumes travel on wires, and combine with Difference,
  Intersection and Union before a single point exists.
- **Terrain.** A `HeightMapShape3D`, a heightmap image, a mesh, or a Terrain3D or HTerrain node, with one weight
  per paint layer on each point.

## What you can build

| | |
|---|---|
| [![A city at dusk from 79 nodes](docs/store/gallery/06_city.webp)](docs/store/gallery/06_city.webp) | [![Dungeons from rules](docs/store/gallery/07_dungeon.webp)](docs/store/gallery/07_dungeon.webp) |
| [![Build along a spline](docs/store/gallery/08_colonnade.webp)](docs/store/gallery/08_colonnade.webp) | [![Spawn meshes on what is left](docs/store/gallery/04_spawn.webp)](docs/store/gallery/04_spawn.webp) |

Each is a scene in the demo project: the city (79 nodes), the dungeon (nested subgraphs on two levels), the
colonnade (points along a spline) and the meadow above (20 nodes).

## Install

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
the same nodes run in GDScript and give the same results.

## In your game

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

- `LoomWorld3D` generates one graph in grid cells, like Unreal's partitioned PCG component: on demand, when the
  scene loads, or around the player.
- `LoomNodeIO.evaluate()` runs a graph resource with no node in the scene.
- Threaded execution and an output cache are opt-in, and give the same output as a plain run.

The [addon README](demo/addons/pcgodot/README.md) covers baking generated content into a scene, exported
games, and the limits that protect a project from a graph that came from somewhere else. The supported
classes, members and signals are in [docs/API.md](docs/API.md).

## Tutorials and demos

The tutorials and demos are in this repository's `demo/` project, not in the release zip. Clone the
repository, open `demo/` in Godot 4.6 or later, open a scene and select its `PCG` node to see the graph.
[docs/TUTORIALS.md](docs/TUTORIALS.md) walks through the eight tutorial scenes in `demo/tutorials/` step by
step.

<details>
<summary><b>The eight tutorials</b></summary>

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

</details>

<details>
<summary><b>The fourteen demo scenes</b></summary>

| Scene | Shows |
|---|---|
| `demo_points` | The meadow above: scatter, noise, a density filter, a road cut out with Difference, then trees, rocks, bushes and posts. Press `D` on any node to see its points |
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

</details>

The dungeon uses the bundled subset (about 6 MB) of the CC0
[KayKit Dungeon Remastered](https://kaylousberg.itch.io/kaykit-dungeon-remastered) pack. Every other scene
uses meshes built from primitives or by script. A fresh clone has no native library, so the demos run in
GDScript, with the same results.

## Documentation

- [Wiki](wiki/Home.md): guides, recipes, troubleshooting, and every node with its ports and settings.
- [Tutorials](docs/TUTORIALS.md): the eight tutorial scenes, step by step.
- [Coming from Unreal PCG](docs/COMING_FROM_UNREAL_PCG.md): orientation, hotkeys, the node dictionary,
  translated tutorials.
- [Node reference](demo/addons/pcgodot/doc/nodes_reference.md): every node, by category.
- [Scripting API](docs/API.md): the supported classes, members and signals.
- [Writing your own nodes](docs/CUSTOM_NODES.md): one script extending `LoomNodeBase` and one extending
  `LoomNodeSettings`, kept outside the addon and listed in **Project Settings → Pcgodot → Node Directories**.
- [Compute Kernel node](docs/COMPUTE_KERNEL.md): your own GLSL compute shader over point streams.
- [Known gaps](docs/ROADMAP.md): what does not translate from Unreal PCG yet.
- [Upgrade notes](docs/DEPRECATIONS.md): changes in each release, and the checklist for projects coming from
  Godot Flow.
- [Developer notes](docs/DEVELOPMENT.md): architecture, tests, the native library and the release package.

## Coming from Unreal PCG or Godot Flow

**Unreal PCG.** [docs/COMING_FROM_UNREAL_PCG.md](docs/COMING_FROM_UNREAL_PCG.md) has a five-minute
orientation, the hotkeys (`D`, `A` and `E` work as they do in Unreal), a concept dictionary, the Unreal node
to PCGODOT node dictionary, and three classic Unreal tutorials translated node by node. Attribute selectors
use Unreal's spellings (`$Position`, `$Scale.y`, `@Source`).

**Godot Flow.** PCGODOT is a fork and substantial expansion of
[Godot Flow](https://github.com/yabadabu/godot_flow) by Juan Abadia. Every class was renamed from `Flow*` to
`Loom*` (`FlowGraphNode3D` is now `LoomGraphNode3D`), with no compatibility shim; saved graphs and scenes load
unchanged, and the editor moves `flow_nodes/*` project settings to `pcgodot/*` the first time it opens the
project. [docs/DEPRECATIONS.md](docs/DEPRECATIONS.md#coming-from-godot-flow) has the checklist and the full
rename table.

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

## Schematic integration

If you also use [Schematic](https://github.com/Framedworld/schematic-for-godot) (visual scripting for Godot),
PCGODOT adds 17 nodes to Schematic's action menu under **PCGODOT**: Run Generation, Regenerate, Regenerate
With Seed, Generate Over Frames, Wait Until Generated, Clear Generated Content, setters for the seed and the
overrides, and readers for the state and the outputs. They compile to plain calls on `LoomGraphNode3D`, so
nothing extra runs in the game. Schematic's own graph nodes (run a graph resource, read and write point data)
appear in the same category; they need a Schematic version that knows the `Loom*` class names. Neither addon
depends on the other.

## Working on PCGODOT

### Building the native library

The native library is optional and the repository commits no binaries. To build it for your machine:

```bash
git submodule update --init   # pulls godot-cpp
scons                          # debug build for this platform (works in the editor)
scons target=template_release  # export-template build
```

`scons` puts the library in `demo/addons/pcgodot/bin/`. The **Release package** workflow builds it for every
supported platform and assembles the zip that goes to the Asset Store.
[docs/DEVELOPMENT.md](docs/DEVELOPMENT.md#native-library-and-release-package) has the details.

### Tests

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
