@tool
extends "res://addons/pcgodot/nodes/sample_mesh.gd"

## Second palette entry for Sample Mesh. It only carries its own title and is
## kept out of auto registration; all the sampling lives in the parent script.

func _init():
	meta_node = {
		"title" : "Mesh Sampler",
		"settings" : LoomSampleMeshNodeSettings,
		"ins" : [{ "label": "Meshes", "data_type": LoomData.DataType.NodeMesh }],
		"outs" : [{ "label" : "Out" }],
		"auto_register" : false,
		"aliases" : ["Mesh Sampler"],
		"category" : "Sampler",
		"tooltip" : "Scatters points over the surface of the input meshes. Same node as Sample Mesh under another name.",
	}
