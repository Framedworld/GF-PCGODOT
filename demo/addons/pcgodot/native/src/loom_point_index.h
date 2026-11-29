// PCGODOT native acceleration: nearest-point lookup.
// Copyright 2026 Framedworld. Licensed under the Apache License, Version 2.0.
#pragma once

#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/packed_int32_array.hpp>
#include <godot_cpp/variant/packed_vector3_array.hpp>
#include <godot_cpp/variant/vector3.hpp>

#include <cstdint>
#include <vector>

namespace godot {

/// A static k-d tree over a point set. Answers "which stored point is closest
/// to this position". When several stored points are equally close, the one
/// with the lowest index wins, so results do not depend on the tree layout.
class LoomPointIndex : public RefCounted {
	GDCLASS(LoomPointIndex, RefCounted)

public:
	void build(const PackedVector3Array &p_points);
	int size() const;
	int nearest(const Vector3 &p_position) const;
	PackedInt32Array nearest_many(const PackedVector3Array &p_positions) const;

protected:
	static void _bind_methods();

private:
	struct Branch {
		real_t split = 0;
		int32_t first = 0; // leaf: range [first, last) into slots
		int32_t last = 0;
		int32_t low = -1; // child holding coordinates <= split, -1 on a leaf
		int32_t high = -1; // child holding coordinates >= split
		uint8_t axis = 0;
	};

	struct Best {
		real_t distance_sq;
		int32_t index;
	};

	static const int LEAF_CAPACITY = 12;

	std::vector<Vector3> points;
	std::vector<int32_t> slots;
	std::vector<Branch> branches;

	int32_t grow(int32_t p_first, int32_t p_last);
	void descend(int32_t p_branch, const Vector3 &p_query, Best &r_best) const;
};

} // namespace godot
