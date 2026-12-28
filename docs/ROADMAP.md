# Known gaps against Unreal PCG

[COMING_FROM_UNREAL_PCG.md](COMING_FROM_UNREAL_PCG.md) documents what translates
today. This page lists what does **not**, or only partly, as of version 2.0.0, so you
find out here rather than at step 7 of a tutorial.

**Hierarchical and runtime generation**
- Cells are not saved or streamed as level data: there is no World Partition equivalent. `LoomWorld3D` creates its cell components at run time (or from the inspector's Generate All button) and never saves them.
- No editor-viewport generation source: in the editor nothing generates on its own; use Generate All, or run the scene.
- Grid sizes cannot be overridden at run time: levels come from the saved `cell_size` of each `grid_size` marker when the graph compiles, so overrides and `$param` bindings of `cell_size` are not seen.
- Markers inside subgraphs are pass-throughs: a subgraph node runs on its own level and its inner graph runs whole within that cell.
- A finer cell sees only the coarser cell that contains it (as in Unreal), so a fine point near a coarse cell's edge can miss a coarse point just across it.
- `grid_fill_bounds` (unless `world_anchored`), `sample_points` and the count and point-input modes of `surface_sampler` are not world-aligned, so they give different points through cells than in one piece.
- Time slicing is per node, so one heavy node can overrun `frame_budget_ms`. Frame times with heavy graphs, and cameras or players as sources in a real game loop, have not been measured.

**Execution and performance**
- No GPU execution of the graph. `compute_kernel` is the escape hatch, as Custom HLSL is in Unreal ([COMPUTE_KERNEL.md](COMPUTE_KERNEL.md)); its GPU path has not been verified on hardware by the test suite.
- Per-point hot loops are GDScript. The native library covers the spatial queries and stream sorting only.
- Threaded mode is limited by GDScript. Anything that touches the scene tree, physics or rendering, spawns, or reads graph variables or runtime params stays on the main thread. Graphs of many small nodes do not get faster; compute-bound independent branches do.
- Threaded mode and script Loggers: errors printed outside `setError` reach every `OS.add_logger` Logger on the worker thread. The nodes known to log that way run one at a time, which is a mitigation, not a fix.
- The output cache keys resources referenced from settings by identity: after editing a Curve or Mesh in place, call `LoomOutputCache.clear()`. Data fingerprints are 32-bit hashes plus sizes, so a collision is possible in principle.

**Spatial data and terrain**
- Points against a shape use an axis-aligned bounds box (point rotation is ignored, Unreal tests the rotated box), and the overlap is exact only for axis-aligned boxes and spheres; other shapes are tested at 15 fixed samples and can miss a small shape inside a large point box.
- Surfaces are sampled along the world vertical (heightfields along their local Y). Vertical walls (XY / YZ polygon surfaces) can be projected onto and density-tested, but the surface sampler finds no hits on them.
- Convex collision shapes become the box of their points in `get_volume_data`; capsules and cylinders are meshed.
- The Terrain3D and HTerrain adapters were run once against the real plugins (Terrain3D v1.0.2 and HTerrain 1.8.1, Godot 4.7.1 on Windows). Other plugin versions, Linux and macOS, and performance on large terrains are unchecked. Terrain3D reports a zero Y extent in its bounds until the plugin refreshes its height range (the surface still samples real heights). Terrain3D without readable regions needs explicit `terrain_bounds`.
- Terrain layer lookups take the nearest-lower texel (no filtering); Terrain3D layers are snapshotted at vertex spacing. A union composite exposes one operand's layers, not the layers of the operand that was hit. An HTerrain snapshot reads every cell (about 263 000 calls for a 513² terrain).
- No pin colour per spatial kind; spline and surface outputs reuse the NodePath and NodeMesh colours.

**Attribute types**
- `math_op`, `sort`, `reduce`, `attribute_filter_range`, `attribute_noise`, `mutate_seed`, `point_neighborhood`, `texture_sampler`, `sample_terrain_layers` and `compute_kernel` reject Vector2, Vector4, Transform, Int64 and Double with an "unsupported type" error; cast first with `attribute_cast`, or use `vector_op` / `trig_op`.
- `scan_nodes` and `get_property_from_object_path` skip Vector2, Vector4, Quaternion and Transform3D metas and properties.
- Exposed node settings of type `int` or `float` are Int or Float ports, never Int64 or Double: GDScript properties carry no 64-bit distinction.
- `partition` keys Double values by their string form, so values that differ only after about 14 significant digits share a partition.
- Transform attributes compose as rotation times scale (`make_transform_attribute`, `transform_op`), while the point transform helpers use scale then rotation; the two agree for uniform scale only.
- No `$Transform` virtual selector (use `make_transform_attribute` with its defaults), no `@LastCreated`, no swizzles (`$Position.ZYX`).
- `merge_attributes` and `gather` follow Unreal's documented behaviour, not checked against the engine.

**Spawners**
- `LoomMeshSpawnEntry` has one material override (no per-slot overrides), no per-instance LOD or world-position-offset settings, and packs at most four custom-data floats.
- `spawn_spline_mesh` has no per-point roll or scale interpolation from spline attributes and does not carry blend shapes. On composite spline data it spawns every spline part whole: the other operand of an intersection or difference does not clip the meshes.
- Instance pooling reuses content across repeated `generate()` calls only; `regenerate()` and `cleanup()` free everything.

**Nodes and loops**
- Discard Points On Irregular Surface measures the input point cloud (neighbours inside each point's X/Z footprint), not physics traces against the world.
- Get Property From Object Path reads object paths from its settings, not from an input attribute, and does not extract structs or object references.
- Proxy has no node. Named reroutes are `set_variable` / `get_variable`.
- `loop` has one feedback parameter (Unreal allows several feedback pins). Points, Partitions and Chunks iterate per input entry; only Entries spans all entries of the pin. Index keys in Chunks and Entries mode shift when an earlier iteration is removed (use `key_attribute` in Entries mode for stable seeds). `subgraph` has no skip or stop policy for an unusable dynamic graph.

**Editor**
- The add-node menu searches node titles, template names and categories. An Unreal node name finds a node only where the names match or an alias template exists (`copy_points`, `mesh_sampler`, ...); the [node dictionary](COMING_FROM_UNREAL_PCG.md#the-node-dictionary) covers the rest.
- **Validate** checks one graph at a time: it does not open nested graphs, does not know per-instance overrides or values wired into parameter ports, and compares declared port types only (an untyped port accepts anything, as when wiring by hand).
- No "Run with…" panel for seed, inputs and runtime params.
- A link dropped by a port rebuild (a mode setting turned off) is not restored by undoing the setting change.
