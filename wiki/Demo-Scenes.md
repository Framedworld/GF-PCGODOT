# Demo scenes

The demos and the [tutorials](../docs/TUTORIALS.md) are in the repository's `demo/` project, not in the release zip.
Clone the repository, open `demo/` in Godot 4.6 or later, open a scene from `demo/demos/` and select the node that holds
the graph.

| | |
|---|---|
| ![The city demo](../docs/images/demo_city.jpg) | ![The dungeon demo](../docs/images/demo_dungeon.webp) |
| ![The forest demo](../docs/images/demo_ue_forest.webp) | ![The colonnade demo](../docs/images/demo_flashy_colonnade.jpg) |

## Showcases

| Scene | What to look at |
|---|---|
| `demo_points` | A meadow in four steps: scatter, noise, a density filter with a road cut out, then trees, rocks, bushes and posts. Press `D` on any node to see its points |
| `demo_city` | One graph of 79 stock nodes: streets, lots, a river with bridges, a skyline, suburbs, parks and traffic. Move the river, or change the inputs `skyline_height`, `park_share` and `trees_per_lot` |
| `demo_dungeon` | Rooms, corridors, walls, props and lights on two levels, from nested subgraphs |
| `demo_ue_forest` | Epic's PCG forest quick-start, translated node by node |
| `demo_flashy_colonnade` | Columns and rubble along a helix |
| `demo_hierarchical` | A `LoomWorld3D` that streams trees and rocks around a moving source. See [Large worlds](Large-Worlds.md) |

## One idea each

| Scene | Shows |
|---|---|
| `demo_regenerate` | Collapsed subgraphs and regeneration |
| `demo_terrain_layers` | Reading a paint mask into a weight, then filtering on it |
| `demo_density_difference` | A Difference that lowers density at overlaps and removes nothing |
| `demo_subdivide_segment` | Slicing a spline into sized, turned pieces |
| `demo_rotator_op` | Combining, inverting, blending and turning rotations |
| `demo_attribute_domains` | Values per data entry (`@data`) and per point |
| `demo_grid_size` | A Grid Size node in a plain `LoomGraphNode3D`, where it passes data through |
| `demo_compute_kernel` | A compute shader over points, which passes them through when there is no GPU |

A fresh clone has no native library, so the demos run in GDScript with the same results. The dungeon uses part of the CC0
[KayKit Dungeon Remastered](https://kaylousberg.itch.io/kaykit-dungeon-remastered) pack by Kay Lousberg; the other scenes
need no asset pack.

[Watch the city being built](../docs/video/pcgodot_build_a_city.mp4) (38 seconds).
