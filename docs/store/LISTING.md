# Godot Asset Store listing: PCGODOT 2.1.0

The text, settings and media to enter when the release zip is submitted to the Godot Asset Store. The page is
laid out like Schematic's store page (https://store.godotengine.org/asset/framedworld/schematic/), so the two
listings read as one family: the same description sections, tag style, changelog style and image layout.
Each claim is checked against the repository; the check is noted under "Facts behind the listing". The field
names follow the store's asset management pages (Settings, Media, Versions).

## Fields

| Field | Value |
|---|---|
| Asset name | PCGODOT |
| Asset URL | `pcgodot` (suggested) |
| Publisher | Framedworld (the publisher Schematic is listed under) |
| Version | 2.1.0 (from `addons/pcgodot/plugin.cfg`) |
| Minimum Godot version | 4.6 (no maximum) |
| Asset type | Addon |
| License | Apache-2.0 |
| Link to source code | https://github.com/Framedworld/GF-PCGODOT |
| Issues | https://github.com/Framedworld/GF-PCGODOT/issues |
| Tags | Procedural Generation, Level Design, 3D, Tool, Editor Plugin |
| AI usage disclosure | Required, because AI assistance was used: the confirmed text is below |
| Package | the `pcgodot-2.1.0` zip from the Release package workflow; its root is `addons/pcgodot/` |

## Asset summary

Node-graph procedural generation for Godot 4, modelled on Unreal Engine's PCG framework: scatter, filter and
spawn content with 167 nodes. Wire a graph, watch the 3D viewport fill in, inspect any node's points as a
table, and run the same graph in the shipped game.

## Detailed description

Paste from the line below to the end of "Open source".

**Unreal-style PCG graphs, inside the Godot editor.**

PCGODOT is a node-graph procedural content generation toolkit for Godot 4, modelled on Unreal Engine's PCG
framework. Add a `LoomGraphNode3D` to a scene, wire nodes together, and the result appears in the 3D viewport
as you edit: forests on a terrain, fences along a path, dungeons, a whole city. The same graph runs in the
shipped game.

## Why PCGODOT feels good to work in

- **Results as you wire —** The graph editor docks at the bottom of the Godot editor or floats in its own
  window. Change a node and the viewport regenerates.
- **See the data, not only the result —** Press `D` on a node to draw its points in the 3D viewport, or `A` to
  open them as a table in the Data Inspector.
- **167 nodes, one vocabulary —** Samplers, set operations, density, attributes, filters, spawners, loops and
  subgraphs, with Unreal-style attribute selectors (`$Position`, `$Scale.y`, `@Source`). Coming from Unreal
  PCG, the node names and hotkeys carry over.
- **In the editor and in the game —** Regenerate from a script with a seed and parameters, over several frames
  if needed. `LoomWorld3D` generates a large world in grid cells, on load or around the player.

## Quick start

Requires Godot 4.6 or later.

1. Extract the ZIP into your project and enable **PCGODOT** in Project Settings > Plugins.
2. Add a `LoomGraphNode3D` to a 3D scene and select it. If the graph editor is hidden, click **PCGODOT** at the
   bottom of the editor.
3. Right-click the graph (or press `Shift+A`) to add nodes. Grid, Transform Points and Spawn Meshes make a
   first scatter.

## Good to know

- The addon must stay at `res://addons/pcgodot`.
- The eight tutorial scenes and the demos (city, dungeon, forest and more) are in the GitHub repository's
  `demo/` project, not in this download.
- An optional native library speeds up distance queries, set operations and self-pruning on Windows, Linux,
  macOS, Android and Web. Without it the same nodes run in GDScript with the same results.

## Open source

Licensed under the Apache License 2.0—free for personal and commercial projects. PCGODOT is a fork and
substantial expansion of Godot Flow by Juan Abadia.

GitHub repository, documentation, tutorials and demos → https://github.com/Framedworld/GF-PCGODOT

## Version 2.1.0 changelog

Put the release date on the first line, as Schematic's changelog does.

Released 28 December 2026.

2.1.0 adds a Validate button to the graph editor. It checks the open graph for wiring mistakes without running
it and lists them under the canvas; click a problem to go to its node. It finds required inputs with nothing
connected, nodes that lead to no output, several places writing the same graph output, wires between port types
that do not match, and Subgraph and Loop nodes with a missing graph.

Saved graphs load unchanged and existing seeds give the same results. To update, replace the `addons/pcgodot`
folder.

## Version 2.0.1 changelog

2.0.1 is the first version on the store, so its changelog also carries the 2.0.0 notes.

Released 6 December 2026.

2.0.1 fixes Snap to Grid: an input with no points (for example after a filter that kept none) now passes
through instead of reporting a missing position stream. Otherwise it is PCGODOT 2.0.0, the first release, a
fork and substantial expansion of Godot Flow.

**Graph editor**

- A redesigned editor that docks at the bottom of the Godot editor or floats in its own window, with a details
  panel for the selected node.
- Spatial data (splines, surfaces, volumes and their composites) travels on wires and is drawn in the 3D
  viewport.

**Generation**

- A compiled, cached executor with opt-in threaded execution and an output cache.
- Hierarchical and runtime generation with `LoomWorld3D`, and terrain adapters (heightmaps, meshes, Terrain3D,
  HTerrain) that carry paint-layer weights.
- New attribute types (Vector2, Vector4, Transform, Int64, Double), many new nodes, richer spawners (collision,
  selectors, spline meshes, pooling) and loops (per entry, partition or chunk).

**Coming from Godot Flow**

- Every class was renamed from `Flow*` to `Loom*`, with no compatibility shim. Saved graphs and scenes load
  unchanged; `docs/DEPRECATIONS.md` in the repository has the rename table.
- The project settings moved from `flow_nodes/*` to `pcgodot/*`. Saved values are kept: the editor moves them
  the first time it opens the project.

Needs Godot 4.6 or later. Extract the ZIP into your project and enable PCGODOT in Project Settings > Plugins.
To update, replace the `addons/pcgodot` folder.

## AI usage disclosure (confirmed by the publisher, 2026-12-05)

The plugin's code, tests and documentation were written with help from an AI agent. The screenshots and video
are real captures of the plugin running in the Godot editor; the logo, and the layout and captions of the store
images and video, were also made with AI assistance.

The store's field holds at most 256 characters, so the store carries this shortened form (251 characters):

> The plugin's code, tests and docs were written with help from an AI agent. The screenshots and video are real
> captures of the plugin in the Godot editor; the logo, and the layout and captions of the store images and
> video, were also made with AI help.

## Media

In the order Schematic's page uses: the video first, then the gallery cards. Every image is 1920 × 1080.
`tools/make_store_cards.py` builds the images from `gallery/captions.json` and the captures in `gallery/src/`.

| File | Use |
|---|---|
| `pcgodot_points_city_forest.mp4` | Video, first in the gallery (55 s): the city's eight steps, then the meadow forest's eight, each shown first as points in the `D` view and then as the meshes spawned on them. The store takes a YouTube link, not a file: https://youtu.be/3OuKiipV-Ao |
| `covers/thumbnail.webp` | Thumbnail: the meadow demo, its points on the left turning into the spawned forest on the right, over the logo |
| `covers/featured.webp` | Image for the featured page (optional): the thumbnail with the city render inset |
| `gallery/00_points.webp` | "Points in, a world out.": four steps of the meadow graph (scatter, noise, filter and cut, spawn) |
| `gallery/01_scatter.webp` | Every graph starts with points: Surface Sampler's points on the meadow |
| `gallery/02_noise.webp` | Shape them with noise: the points shaded by their noise density |
| `gallery/03_filter_and_cut.webp` | Filter, then cut a spline out: the dense points left, the road cleared |
| `gallery/04_spawn.webp` | Spawn meshes on what is left: trees, rocks, bushes and posts |
| `gallery/05_see_the_points.webp` | See any node's points: the whole editor, `D` on the Difference node |
| `gallery/06_city.webp` | A city at dusk from 79 nodes |
| `gallery/07_dungeon.webp` | Dungeons from rules: the dungeon demo in the editor |
| `gallery/08_colonnade.webp` | Build along a spline: the helical colonnade |
| `gallery/09_tutorials.webp` | Learn it step by step: tutorial 4, the spline fence |

Not store fields, kept here for other uses: `icon.png` (512 × 512 square icon; `docs/images/icon.png` is the
256 × 256 copy), `logo.png` (2400 × 640 banner; the README uses `docs/images/logo.svg`), and the two other
videos, `pcgodot_build_a_dungeon.mp4` (32 s) and `pcgodot_helical_colonnade.mp4` (38 s, with sound). The previous
store video, `pcgodot_build_a_city.mp4` (38 s, https://youtu.be/-FBdaRtMQrQ), is the city built step by step with
the graph on screen.

## Facts behind the listing

| Claim | Where it is checked |
|---|---|
| 167 nodes | `addons/pcgodot/nodes/*.gd` without `*_settings.gd`: 167 files; README says the same |
| Godot 4.6 or later | README ("the docked editor uses `EditorDock`, which first shipped in 4.6"); plugin.cfg description |
| Apache-2.0 | `LICENSE`, `addons/pcgodot/LICENSE`, `NOTICE` |
| Native library platforms | `.github/workflows/release_package.yml` matrix: Linux and Windows x86_64 and arm64, macOS universal, Android arm64 and x86_64, Web with and without threads. The zip lists only the libraries that built; a missing one falls back to GDScript (workflow warning text) |
| Tutorials and demos are not in the zip | the package step copies `demo/addons/pcgodot` only; `docs/TUTORIALS.md` lists eight scenes in `demo/tutorials/`; `demo/demos/` has 14 scenes |
| Must stay at `res://addons/pcgodot` | scripts preload `res://addons/pcgodot/...` paths |
| Own window for the graph editor | toolbar's Make Floating button (`editor/loom_float_window.gd`); needs the editor's multi-window mode |
| Details panel | `editor/loom_details_panel.gd` |
| `D` and `A` hotkeys, `Shift+A` add-node menu | README, "Coming from Unreal PCG" paragraph |
| Grid, Transform Points, Spawn Meshes make a first scatter | `docs/TUTORIALS.md`, tutorial 1 |
| City from 79 nodes | README demo table; the graph editor's status line reads "79 nodes" with `demo_city` open |
| Dungeon, colonnade and meadow captions | README demo table rows for `demo_dungeon`, `demo_flashy_colonnade`, `demo_points`; the meadow's counts and spacings are in `graphs/graph_points.tres` |
| Fork of Godot Flow | `NOTICE` |
| License file carries a copyright statement | `LICENSE` and `addons/pcgodot/LICENSE` end with "Copyright 2026 Framedworld" (store requirement) |
| Thumbnail is 16:9 | `covers/thumbnail.webp` is 1920 × 1080 (store guideline: "must be 16:9 aspect ratio") |
| Tags | all five already exist on the store (searches for `#proceduralgeneration`, `#leveldesign`, `#3d`, `#tool`, `#editorplugin` return tagged assets); none is the asset's name. `PCG`, `Node Graph` and `Scatter` were dropped: the first two do not exist as tags, the third has three assets |
| Images are real captures | `gallery/src/*.webp` are unedited editor captures. The `pts_*` and `points_*` images are the editor's own `D` debug draw and spawned meshes, rendered from the edited scene's world through a fixed camera; `points_split.webp` blends two of them along a diagonal. The city and colonnade renders come from `docs/images/` |
