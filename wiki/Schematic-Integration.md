# Schematic integration

[Schematic](https://github.com/Framedworld/schematic-for-godot) is a visual scripting addon for Godot. When both addons
are installed, PCGODOT adds 17 nodes to Schematic's action menu under **PCGODOT**. Neither addon needs the other.

| Job | Nodes |
|---|---|
| Generate | Run Generation, Regenerate, Regenerate With Seed, Generate Over Frames, Wait Until Generated, Clear Generated Content |
| Configure | Set Generation Seed, Get Generation Seed, Set Graph Override, Clear Graph Overrides, Set Generation Graph |
| Read state | Is Generating, Generation Has Errors, Last Generation Errors |
| Read results | Last Generation Outputs, Generation Output, Generation Output Point Count |

Each takes a `LoomGraphNode3D` as its generator and compiles to plain calls on it, so nothing extra runs in the game.
They do the same as the calls in [Generating at run time](Generating-at-Run-Time.md).

Schematic's own graph nodes, which run a graph resource and read or write point data, appear in the same category. They
need a Schematic version that knows the `Loom*` class names.
