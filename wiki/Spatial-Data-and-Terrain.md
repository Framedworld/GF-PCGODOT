# Spatial data and terrain

Splines, surfaces and volumes can travel on wires as **shapes**. A shape is a description with no points in it, so you
can combine shapes first and sample the result.

## Get a shape

| Node | Reads |
|---|---|
| [Get Spline Data](Nodes-Input.md#get-spline-data-get_spline_data) | `Path3D` nodes. As a volume, a spline is a tube of `tube_half_width` |
| [Get Surface Data](Nodes-Input.md#get-surface-data-get_surface_data) | Meshes, `HeightMapShape3D`, a heightmap image, or a terrain plugin |
| [Get Volume Data](Nodes-Input.md#get-volume-data-get_volume_data) | Collision shapes, CSG nodes and closed meshes |
| [Get Execution Bounds](Nodes-Spatial.md#get-execution-bounds-get_execution_bounds) | The area the graph runs in |

Set `group_name` to read only the nodes in a Godot group. Left empty, the node reads the whole scene.

## Combine shapes

**Difference**, **Intersection** and **Union** accept two shapes, points and a shape, or two sets of points.

- **Two shapes** give a new shape. Terrain minus a road tube gives the terrain with the road cut out.
- **Points and a shape** keep or drop points. The point counts as its bounds box, so a large tree whose box touches the
  road is removed. Set `overlap_mode` to PointCenter to test only the centre.
- **Two sets of points** compare their boxes.

With `density_function` on Binary, points are removed. The other functions keep every point and lower its density, so
add a [Density Filter](Nodes-Filter.md#density-filter-density_filter) before the spawner.

## Turn a shape into points

| Node | Works on |
|---|---|
| Surface Sampler | Surfaces, at `points_per_square_meter` |
| Sample Spline | Splines, by distance or at random; `fill_curve` fills the area inside a closed one |
| Volume Sampler | Volumes, one point per voxel |
| To Point | Any shape, with a method that suits it |

Surface Sampler aligns its candidates to the world, so points stay where they are when the sampled area grows. It looks
straight down: **vertical walls get no points**. Use Sample Mesh for those.

Points already in the air can be dropped onto the ground with **Projection**, using physics colliders or a surface.

## Terrain

Get Surface Data reads a `HeightMapShape3D`, terrain meshes, or a heightmap image. For a terrain plugin, set `source` to
Terrain. It finds a Terrain3D or HTerrain node by itself when the scene has exactly one; otherwise name it in
`terrain_node_path`.

The terrain's paint layers come along. Surface Sampler writes one attribute per layer, `layer_` plus the layer's name,
from 0 to 1. To put grass only where grass is painted, add an
[Attribute Filter Range](Nodes-Filter.md#attribute-filter-range-attribute_filter_range) on that attribute.
[Sample Terrain Layers](Nodes-Sampler.md#sample-terrain-layers-sample_terrain_layers) writes the same weights onto points you already have, from a terrain or from
mask textures.

The Terrain3D and HTerrain support was checked against Terrain3D v1.0.2 and HTerrain 1.8.1 on Windows. Other versions
and platforms are unchecked, so look at the sampled heights before you rely on them. The
[known gaps](../docs/ROADMAP.md) list the details.

`demo_terrain_layers` and `demo_density_difference` in the demo project show paint layers and soft edges.
