# The graph editor

![The Godot editor with the city in the viewport and its graph below](../docs/images/editor.webp)

Select a `LoomGraphNode3D` and its graph opens in the **PCGODOT** panel at the bottom of the Godot editor. Each open
graph has its own tab.

## Toolbar

- Open, save and reload a graph resource, or show it in the FileSystem dock.
- **Generate** runs the graph now. **Auto** runs it after every change.
- **Validate** checks the graph for wiring mistakes without running it and lists them under the canvas: required inputs
  with nothing connected, nodes that lead to no output, port types that do not match, missing subgraphs. Click a problem
  to go to its node. It checks one graph at a time and does not open nested graphs.
- **Inspect** opens the Data Inspector for the selected node.
- **Inputs** shows the graph's [parameters](Parameters-and-Overrides.md).
- Arrange the selected nodes, show the background grid, show the minimap, or colour nodes by category.
- Show or hide the Details panel, and open the editor's own settings.
- **Make Floating** moves the graph editor into its own window, for example on a second monitor. It needs Godot's
  multi-window mode (**Editor Settings → Interface → Multi Window**).

## Hotkeys

| Key | Action |
|---|---|
| Right-click, or `Shift+A` | Add a node |
| Right-drag | Pan |
| `D` | Draw the node's data in the 3D viewport |
| `Alt+D` | Clear every debug drawing |
| `A` | Open the Data Inspector on the node |
| `E` | Disable the node: its input passes through |
| `R` | Run the selected nodes again |
| `T` | Print the node's execution to the console |
| `C` | Put a comment frame around the selection |
| `F` or `Home` | Zoom to fit |
| `X` or `Delete` | Delete the selection |
| `Ctrl+C` / `Ctrl+X` / `Ctrl+V` / `Ctrl+D` | Copy, cut, paste, duplicate |
| `Ctrl+Z` | Undo |
| `Ctrl+Shift+Z` or `Ctrl+Y` | Redo |
| Double-click a wire | Insert a reroute dot |
| `Ctrl+click` or `Alt+click` a wire | Remove the wire |

`D`, `A`, `E` and `T` act on the node under the mouse first, then on the selection.

## Adding nodes

The add-node menu searches node titles, template names and categories. Several words narrow the search. It does not
search the Unreal names listed as "Also known as" in the [node reference](Node-Reference.md), so look a node up there
if its Unreal name finds nothing.

Drag a wire into empty space and the menu lists only the nodes that fit it, then connects the one you pick.

A copied selection is JSON on the clipboard, so you can paste it into another project's editor.

## The Details panel

![The Details panel with the settings of the selected node](../docs/images/node_settings.webp)

Select a node to edit its settings here, not in Godot's Inspector. Many settings can also be driven by a wire: open the
node's parameter ports with the toggle at its bottom edge. See
[Parameters and overrides](Parameters-and-Overrides.md).

### Common settings

Every node has these, under Node, Debug and Bindings:

| Setting | What it does |
|---|---|
| `title` | Your own name for the node on the canvas |
| `disabled` | The node does not run and passes its input through (`E`) |
| `random_seed` | Seed for the node's random choices; 12345 in a new node |
| `bindings` | Settings that take their value from a [graph parameter](Parameters-and-Overrides.md#bindings) |
| `debug_enabled` | Draw the data in the viewport (`D`) |
| `debug_mode`, `debug_scale` | Size debug cubes by the point, or give them all one fixed size |
| `debug_color`, `debug_modulate_by` | Colour of the cubes, and the attribute that tints them |
| `debug_bulk`, `debug_output` | Which data entry and which output port to draw |
| `inspect_enabled` | Show the node in the Data Inspector (`A`) |
| `trace` | Print timings and inputs to the console (`T`) |

## The Data Inspector

![The Data Inspector listing a node's points](../docs/images/data_inspector.webp)

Press `A` on a node to see what it outputs: one row per point and one column per attribute. Type to filter the rows,
click a column title to sort, and click a row to highlight that point in the viewport. Splines, surfaces and volumes
have no points yet, so they show one summary row per shape.

## Debug drawing

![Splines, volumes, surfaces and composites drawn in the viewport](../docs/images/debug_draw_shapes.png)

Press `D` on a node to draw its output. Points are cubes tinted by density, from black at 0 to white at 1. Splines are
curves, volumes are wireframes and surfaces are draped grids.

## Keeping a large graph readable

- Put a comment frame (`C`) around each step. Right-click a frame to add or remove the selected nodes.
- Select nodes, right-click and choose **Collapse Selected to Subgraph**. Double-click a Subgraph node to open it. See
  [Subgraphs and loops](Subgraphs-and-Loops.md).
- Use Set Variable and Get Variable to carry data across the graph without a long wire.

A node with an error shows the message on the node. A node whose script is missing shows as "Missing: name"; it does
not run, and its settings and wires are kept until the script is back.
