# Your first graph

This takes about five minutes and ends with a field of randomly turned boxes. You need a project with
[PCGODOT installed](Installation.md).

## 1. Add a generator

1. Open a 3D scene and add a child node of type **LoomGraphNode3D**. It comes with an empty graph.
2. Select it. If the graph editor does not show, click **PCGODOT** at the bottom of the Godot editor.

## 2. Wire three nodes

1. Right-click the canvas, or press `Shift+A`. Type `grid` and press Return.
2. Add **Transform Points** and **Spawn Meshes** the same way.
3. Drag a wire from the output of each node to the input of the next: Grid → Transform Points → Spawn Meshes.

A grid of cubes appears in the 3D viewport. Almost every graph has this shape: a node that **makes** points, nodes that
**change** them, and a node that **spawns** something on each one.

## 3. Change the settings

Click a node to see its settings in the Details panel on the right. The graph runs again after each change while
**Auto** is on in the toolbar; otherwise press **Generate**.

| Node | Setting | Try |
|---|---|---|
| Grid | `x`, `z` | 10 and 10 |
| Grid | `step` | (2, 1, 2) |
| Transform Points | `offset_min`, `offset_max` | (-0.6, 0, -0.6) and (0.6, 0, 0.6) |
| Transform Points | `rotation_max` | (0, 360, 0); Y is up in Godot, so this turns each box on the ground |
| Transform Points | `scale_min`, `scale_max` | (0.5, 0.5, 0.5) and (1.5, 1.5, 1.5) |
| Spawn Meshes | `mesh` | any mesh of yours |

## 4. Look at the data

- Hover a node and press `D`. Its points are drawn in the viewport. Press `D` again to hide them.
- Press `A` on a node. The Data Inspector opens with one row per point and one column per attribute.

These two keys answer most questions about why a graph does what it does.

## 5. Save it

The graph is saved with the scene. To use it in other scenes, save the node's **Graph** property as a `.tres` file from
the Inspector and assign that file to another `LoomGraphNode3D`.

When the game runs, the node generates its graph once at start. What you see in the editor is a preview and is not
stored in the scene; to store it, see [baking](Generating-at-Run-Time.md#bake-or-generate).

## Next steps

- [Tutorials](../docs/TUTORIALS.md): eight scenes that add a few nodes at a time.
- [Core concepts](Core-Concepts.md): what points, density and attributes are.
- [Recipes](Recipes.md): node chains to copy.
