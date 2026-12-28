# Parameters and overrides

One graph can serve many places if its values can come from outside. A setting's value comes from the first of these
that applies:

1. **A wire** into the setting's parameter port.
2. **An override** on the `LoomGraphNode3D`.
3. **A binding** to a parameter by name.
4. **The value saved** in the graph.

| Use | When |
|---|---|
| Graph parameter | The graph has an official input, such as "tree density", that users of the graph should see |
| Binding | A script or a loop passes a value by name, or one value feeds many settings |
| Override | One instance in one scene needs a tweak and the graph should not change |

## Graph parameters

A graph parameter is a named input with a type and a default.

1. Click **Inputs** in the toolbar and choose **Add Parameter**. Give it a name, a type and a default.
2. Add its Input node from the add-node menu, and wire it where you need it.

To make a parameter from an existing setting, open the node's parameter ports, right-click the port and choose
**Promote To Parameter**.

On the `LoomGraphNode3D`, press **Refresh Inputs** in the Inspector. The parameters appear in `args`, where you set
their values for this instance. When the graph is used as a [subgraph](Subgraphs-and-Loops.md), its parameters become
the ports of the Subgraph node.

From a script:

```gdscript
$Forest.args = { "tree_density": 0.4 }
$Forest.regenerate()

# or for one generation only
$Forest.regenerate({ "tree_density": 0.4 })
```

Output nodes work the same way in the other direction: each one is a named result that a script or a parent graph reads.

## Parameter ports

Open the toggle at the bottom edge of a node to show a port for each setting that can be wired. The node reads the
**first** value of what you connect, once per run. For a value that differs per point, use an attribute instead: most
nodes have a setting that takes an attribute name.

## Bindings

A binding gives a setting the value of a parameter, by name. Set it in the node's `bindings`:

```gdscript
{ "x": "rows", "z": "rows" }
```

The name is looked up in the graph's inputs, then in the runtime parameters, then in graph variables. If nothing has
that name, the saved value is used, so the graph still runs in the editor. A leading `$` is allowed (`"$rows"`).

Runtime parameters are the second argument of `generate()` and `regenerate()`, or the node's `params`:

```gdscript
$Forest.regenerate({}, { "rows": 12 })
```

## Overrides

`overrides` changes settings for one `LoomGraphNode3D` and leaves the graph resource alone:

```gdscript
$Forest.overrides = {
	"scatter/points_per_square_meter": 0.2,  # any node named "scatter", in subgraphs too
	"clearing:scatter/looseness": 0.0,       # only inside clearing.tres
	"wall_expr/args/theme": 2,               # one entry of a Dictionary setting
}
$Forest.regenerate()
```

The part before the slash is the node's **name in the graph**, not its title. A key that matches nothing prints a
warning once per run.

[Tutorial 6](../docs/TUTORIALS.md#6-subgraphs-and-parameters) shows bindings and subgraph parameters in a scene, and
[tutorial 8](../docs/TUTORIALS.md#8-runtime-generation) shows runtime parameters.
