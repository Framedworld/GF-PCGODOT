@tool
extends LoomNodeBase
## Splits the input into one output per distinct value of an attribute. Each
## group keeps the original point order and is emitted as its own bulk, in the
## order its value first appears.

func _init():
	meta_node = {
		"title" : "Partition",
		"settings" : LoomPartitionNodeSettings,
		"ins" : [{ "label": "In" }],
		"outs" : [{ "label" : "Out" }],
		"aliases" : ["Attribute Partition"],
		"category" : "Metadata",
		"tooltip" : "Splits the points into groups, one for each distinct value of an attribute."
	}

func getTitle() -> String:
	return "Partition %s" % [settings.attribute_name]

func execute(ctx : LoomData.EvaluationContext):
	var source = require_input(0, ctx)
	if source == null:
		return
	var attribute : String = settings.attribute_name
	# "@last" stands for the stream added most recently; work with its real
	# name so the per-data attribute is stamped under it too.
	if attribute == "@last":
		attribute = source.last_added_stream_name
	var stream = source.findStream(attribute) if attribute != "" else null
	if stream == null:
		setError("Attribute %s not found in input" % settings.attribute_name)
		return
	var values = stream.container
	var value_type : int = stream.data_type

	var tracing : bool = settings.trace
	if tracing:
		print("Partitioning by attribute %s (%d values)" % [attribute, values.size()])
	var groups := _group_indices(values, value_type)
	if tracing:
		print(groups)

	var group_number : int = 0
	for members : PackedInt32Array in groups.values():
		var part : LoomData.Data = source.filter(members)
		if settings.out_partition_attribute:
			var numbers := PackedInt32Array()
			numbers.resize(part.size())
			numbers.fill(group_number)
			part.registerStream(settings.out_partition_attribute, numbers)

		# All points of a group share one value of the attribute, so it is
		# also stored once on the data itself, where "@data.<attribute>" finds
		# it downstream.
		var shared = LoomData.Data.newContainerOfType(value_type)
		if shared != null:
			shared.resize(1)
			LoomData.Data.writeValue(shared, 0, values[members[0]], value_type)
			part.registerStream(LoomData.DataAttrPrefix + attribute, shared, value_type)

		set_output(0, part)
		group_number += 1

## Maps each distinct value to the indices of the points holding it. Both the
## groups and the indices inside a group are in first-seen order.
func _group_indices(values, value_type : int) -> Dictionary:
	var groups := {}
	# Whole numbers, bools and strings print one way only, so the value itself
	# is as good a key as its text and much cheaper. Everything else is
	# grouped by its text form.
	var raw_keys : bool = not (values is Array) and value_type in [
		LoomData.DataType.Int, LoomData.DataType.Int64, LoomData.DataType.Bool, LoomData.DataType.String]
	for i : int in values.size():
		var key = values[i] if raw_keys else "%s" % values[i]
		var members = groups.get(key)
		if members == null:
			members = PackedInt32Array()
			groups[key] = members
		members.push_back(i)
	return groups
